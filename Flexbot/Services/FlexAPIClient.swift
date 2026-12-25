//
//  FlexAPIClient.swift
//  Flexbot
//
//  Talks to the Amazon Flex capacity endpoints used by the Flex app.
//

import Foundation

enum FlexAPIError: LocalizedError {
    case unauthorized
    case verificationRequired
    case captchaRequired(FlexCaptchaChallenge)
    case captchaValidationFailed(String)
    case rateLimited
    case offerUnavailable
    case invalidResponse
    case server(String)
    case decoding(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            "Your Amazon session expired. Reconnect in Settings."
        case .verificationRequired:
            "Amazon asked for a verification challenge. Reconnect in Settings, then hunt again."
        case .captchaRequired:
            "Amazon asked for a CAPTCHA verification."
        case .captchaValidationFailed(let message):
            message
        case .rateLimited:
            "Amazon is rate limiting scans. Cooling down."
        case .offerUnavailable:
            "That block was no longer available."
        case .invalidResponse:
            "Amazon sent an unexpected response."
        case .server(let message), .decoding(let message), .network(let message):
            message
        }
    }

    static func friendlyMessage(for error: Error) -> String {
        if let apiError = error as? FlexAPIError {
            return apiError.errorDescription ?? "Amazon request failed."
        }
        if let authError = error as? AmazonAuthError {
            return authError.errorDescription ?? "Amazon sign-in failed."
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "No internet connection."
            case .timedOut:
                return "Amazon took too long to respond."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "Couldn't reach Amazon. Check your connection."
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate:
                return "Couldn't make a secure connection to Amazon."
            case .cancelled:
                return "Request cancelled."
            default:
                return "Couldn't reach Amazon."
            }
        }
        return error.localizedDescription
    }
}

/// Stops URLSession from silently following Flex's 307 CAPTCHA redirect.
private final class FlexRedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

struct FlexAPIClient {
    private static let baseURL = URL(string: "https://flex-capacity-na.amazon.com")!
    private static let redirectBlocker = FlexRedirectBlocker()
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: redirectBlocker, delegateQueue: nil)
    }()

    private enum RequestKind {
        case offers
        case accept
        case metadata
        case validation
    }

    // MARK: - Warehouses

    func fetchWarehouses(session: AccountSession) async throws -> [Warehouse] {
        let eligibleData = try await send(
            makeRequest(path: "eligibleServiceAreas", method: "GET", session: session),
            kind: .metadata
        )
        let eligible = try decode(EligibleServiceAreasResponse.self, from: eligibleData).serviceAreaIds

        let pool: [ServiceAreaPoolItem]
        do {
            let poolData = try await send(
                makeRequest(path: "getOfferFiltersOptions", method: "GET", session: session),
                kind: .metadata
            )
            pool = try decode(ServiceAreaPoolResponse.self, from: poolData).serviceAreaPoolList
        } catch FlexAPIError.unauthorized {
            throw FlexAPIError.unauthorized
        } catch {
            pool = []
        }

        return Self.mapWarehouses(eligible: eligible, pool: pool)
    }

    static func mapWarehouses(eligible: [String], pool: [ServiceAreaPoolItem]) -> [Warehouse] {
        let names = Dictionary(uniqueKeysWithValues: pool.map { ($0.serviceAreaId, $0.serviceAreaName) })
        var seen = Set<String>()
        return eligible.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            let name = names[id].flatMap { $0.isEmpty ? nil : $0 } ?? "Warehouse \(id.prefix(6))"
            return Warehouse(id: id, name: name, isSample: false)
        }
    }

    // MARK: - Offers

    func fetchOffers(
        session: AccountSession,
        warehouses: [Warehouse],
        filters: BlockFilters
    ) async throws -> [BlockOffer] {
        // Fetch broadly from Amazon and apply the driver's time window locally. This also makes
        // overnight windows behave consistently instead of depending on the API's time filter.
        let requestBody = OffersRequest(
            filters: OffersRequest.Filters(
                serviceAreaFilter: Array(filters.warehouseIDs).sorted(),
                timeFilter: OffersRequest.TimeFilter(startTime: "00:00", endTime: "23:59")
            ),
            serviceAreaIds: warehouses.map(\.id)
        )

        let body = try JSONEncoder().encode(requestBody)
        var request = makeRequest(path: "GetOffersForProviderPost", method: "POST", session: session)
        request.httpBody = body

        let data = try await send(request, kind: .offers)
        let envelope = try decode(FlexOffersEnvelope.self, from: data)
        let names = Dictionary(uniqueKeysWithValues: warehouses.map { ($0.id, $0.name) })
        return Self.mapOffers(rawOffers: envelope.offerList, warehouseNames: names, source: .live)
    }

    static func mapOffers(
        rawOffers: [RawFlexOffer],
        warehouseNames: [String: String],
        source: OfferSource,
        now: Date = Date()
    ) -> [BlockOffer] {
        rawOffers.compactMap { raw in
            let start = Date(timeIntervalSince1970: epochSeconds(raw.startTime))
            let end = Date(timeIntervalSince1970: epochSeconds(raw.endTime))
            let pay = raw.rateInfo?.priceAmount ?? 0
            guard pay > 0, end > start else { return nil }

            let warehouseName = warehouseNames[raw.serviceAreaId]
                ?? "Warehouse \(raw.serviceAreaId.prefix(6))"
            let detail = raw.startingLocation?.detailText

            return BlockOffer(
                offerId: raw.offerId,
                warehouseId: raw.serviceAreaId,
                warehouseName: warehouseName,
                locationDetail: detail,
                pay: pay,
                currencyCode: raw.rateInfo?.currency ?? "USD",
                startTime: start,
                endTime: end,
                isSurge: raw.rateInfo?.isSurge ?? false,
                receivedAt: now,
                source: source
            )
        }
    }

    private static func epochSeconds(_ value: Double) -> Double {
        value > 10_000_000_000 ? value / 1000 : value
    }

    // MARK: - Accept

    func acceptOffer(session: AccountSession, offerId: String) async throws {
        let body = try JSONEncoder().encode(AcceptOfferRequest(offerId: offerId))
        var request = makeRequest(path: "AcceptOffer", method: "POST", session: session)
        request.httpBody = body
        _ = try await send(request, kind: .accept)
    }

    // MARK: - CAPTCHA validation

    /// Tells Amazon that Flexbot completed its verification challenge so the blocked request can be retried.
    func validateChallenge(session: AccountSession, uniqueValidationId: String) async throws {
        let challengeTokenData: Data
        do {
            challengeTokenData = try JSONSerialization.data(
                withJSONObject: ["uniqueValidationId": uniqueValidationId]
            )
        } catch {
            throw FlexAPIError.captchaValidationFailed("Couldn't prepare the CAPTCHA result for Amazon.")
        }
        guard let challengeToken = String(data: challengeTokenData, encoding: .utf8) else {
            throw FlexAPIError.captchaValidationFailed("Couldn't prepare the CAPTCHA result for Amazon.")
        }

        let body = try JSONEncoder().encode(ValidateChallengeRequest(challengeToken: challengeToken))
        var request = makeRequest(path: "ValidateChallenge", method: "POST", session: session)
        request.httpBody = body
        _ = try await send(request, kind: .validation)
    }

    // MARK: - Transport

    private func makeRequest(path: String, method: String, session: AccountSession) -> URLRequest {
        var request = URLRequest(url: Self.baseURL.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(session.accessToken, forHTTPHeaderField: "x-amz-access-token")
        request.setValue(
            "RABBIT3-HMAC-SHA256 SignedHeaders=x-amz-access-token;x-amz-date, Signature=b778357e794133e55c5c4d02a424dceeda48c20c88b607f1135c3a7e24c5b57d",
            forHTTPHeaderField: "Authorization"
        )
        request.setValue(Self.amzDate(), forHTTPHeaderField: "X-Amz-Date")
        request.setValue(session.instanceId, forHTTPHeaderField: "x-flex-instance-id")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        request.setValue("iOS/16.1 (iPhone Darwin) Model/iPhone Platform/iPhone14,2 RabbitiOS/2.120.1", forHTTPHeaderField: "User-Agent")
        if !session.cookieHeader.isEmpty {
            request.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
        }
        return request
    }

    private func send(_ request: URLRequest, kind: RequestKind) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: request)
        } catch {
            throw FlexAPIError.network(FlexAPIError.friendlyMessage(for: error))
        }

        guard let http = response as? HTTPURLResponse else {
            throw FlexAPIError.invalidResponse
        }

        switch http.statusCode {
        case 200...299:
            return data
        case 300...399:
            if let location = http.value(forHTTPHeaderField: "Location"),
               let url = URL(string: location, relativeTo: http.url ?? request.url)?.absoluteURL {
                throw FlexAPIError.captchaRequired(
                    FlexCaptchaChallenge(redirectURL: url, statusCode: http.statusCode)
                )
            }
            throw FlexAPIError.verificationRequired
        case 401, 403:
            throw FlexAPIError.unauthorized
        case 429:
            throw FlexAPIError.rateLimited
        case 498:
            throw FlexAPIError.captchaValidationFailed("Amazon didn't accept the CAPTCHA solution. Tap Retry to try a fresh challenge.")
        case 400:
            switch kind {
            case .offers:
                throw FlexAPIError.rateLimited
            case .accept:
                throw FlexAPIError.offerUnavailable
            case .metadata:
                throw FlexAPIError.server("Amazon Flex couldn't load your warehouses right now (HTTP \(http.statusCode)).")
            case .validation:
                throw FlexAPIError.captchaValidationFailed("Amazon didn't accept the CAPTCHA solution. Tap Retry to try a fresh challenge.")
            }
        case 500...599:
            throw FlexAPIError.server("Amazon Flex is having trouble right now (HTTP \(http.statusCode)).")
        default:
            throw FlexAPIError.server(
                Self.serverMessage(from: data) ?? "Amazon Flex request failed (HTTP \(http.statusCode))."
            )
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw FlexAPIError.decoding("Amazon sent a response Flexbot couldn't read.")
        }
    }

    private static func serverMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let message = json["message"] as? String, !message.isEmpty {
            return message
        }
        if let message = json["error"] as? String, !message.isEmpty {
            return message
        }
        return nil
    }

    private static func amzDate() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        return String(
            format: "%04d%02d%02dT%02d%02d%02dZ",
            parts.year ?? 1970,
            parts.month ?? 1,
            parts.day ?? 1,
            parts.hour ?? 0,
            parts.minute ?? 0,
            parts.second ?? 0
        )
    }
}

private struct OffersRequest: Encodable {
    struct Filters: Encodable {
        let serviceAreaFilter: [String]
        let timeFilter: TimeFilter
    }

    struct TimeFilter: Encodable {
        let startTime: String
        let endTime: String
    }

    let apiVersion = "V2"
    let filters: Filters
    let serviceAreaIds: [String]
}

private struct AcceptOfferRequest: Encodable {
    let offerId: String
}

private struct ValidateChallengeRequest: Encodable {
    let challengeToken: String
}
