//
//  CaptchaSolverClient.swift
//  Flexbot
//
//  A small 2Captcha API v2-compatible client used for image and site-key CAPTCHAs.
//

import Foundation

enum CaptchaSolverError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidServiceURL
    case unsupportedChallenge
    case imageUnavailable
    case provider(String)
    case network(String)
    case timedOut
    case invalidResponse
    case cancelled

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "Add your CAPTCHA solver API key in Flexbot, then try again."
        case .invalidServiceURL:
            "Enter a valid https:// address for the CAPTCHA solver service."
        case .unsupportedChallenge:
            "Flexbot doesn't recognise this CAPTCHA type."
        case .imageUnavailable:
            "Couldn't read the CAPTCHA image. Tap Retry to try a fresh one."
        case .provider(let message), .network(let message):
            message
        case .timedOut:
            "The CAPTCHA solver took too long to answer. Try again."
        case .invalidResponse:
            "The CAPTCHA solver sent an unexpected response."
        case .cancelled:
            "CAPTCHA solving was cancelled."
        }
    }
}

struct CaptchaSolverClient {
    static let apiKeyName = "CAPTCHA_SOLVER_API_KEY"
    static let defaultBaseURLString = "https://api.2captcha.com"
    static let defaultPollInterval: TimeInterval = 4
    static let defaultTimeout: TimeInterval = 120

    let baseURL: URL
    let apiKey: String
    let pollInterval: TimeInterval
    let timeout: TimeInterval

    private static let httpSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 35
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    init(
        baseURL: URL,
        apiKey: String,
        pollInterval: TimeInterval = CaptchaSolverClient.defaultPollInterval,
        timeout: TimeInterval = CaptchaSolverClient.defaultTimeout
    ) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.pollInterval = pollInterval
        self.timeout = timeout
    }

    // MARK: - Configuration helpers

    /// Accepts a base URL such as https://api.2captcha.com, with or without a trailing slash or endpoint path.
    static func normalizedBaseURLString(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        for suffix in ["/createTask", "/getTaskResult"] where path.hasSuffix(suffix) {
            path.removeLast(suffix.count)
            break
        }
        while path.hasSuffix("/") {
            path.removeLast()
        }

        components.path = path
        components.query = nil
        components.fragment = nil

        guard let url = components.url else { return nil }
        let result = url.absoluteString
        return result.hasSuffix("/") ? String(result.dropLast()) : result
    }

    static func normalizedBaseURL(_ raw: String) -> URL? {
        guard let string = normalizedBaseURLString(raw) else { return nil }
        return URL(string: string)
    }

    // MARK: - Solving

    func solve(_ challenge: CaptchaChallenge) async throws -> CaptchaSolution {
        let body = try Self.createTaskBody(for: challenge, apiKey: apiKey)
        let createData = try await post(path: "createTask", body: body)
        let createResult = try Self.parseCreateTaskResponse(createData)

        switch createResult {
        case .solution(let solution):
            return solution

        case .task(let taskId):
            let deadline = Date().addingTimeInterval(timeout)
            var isFirstPoll = true
            while true {
                if Task.isCancelled {
                    throw CaptchaSolverError.cancelled
                }
                if Date() >= deadline {
                    throw CaptchaSolverError.timedOut
                }

                let delay = isFirstPoll ? min(pollInterval, 1.5) : pollInterval
                isFirstPoll = false
                do {
                    try await Task.sleep(for: .milliseconds(Int(delay * 1000)))
                } catch {
                    throw CaptchaSolverError.cancelled
                }

                let resultData = try await post(
                    path: "getTaskResult",
                    body: ["clientKey": apiKey, "taskId": taskId]
                )
                if let solution = try Self.parseTaskResultResponse(resultData) {
                    return solution
                }
            }
        }
    }

    // MARK: - Requests

    static func createTaskBody(for challenge: CaptchaChallenge, apiKey: String) throws -> [String: Any] {
        var task: [String: Any]

        switch challenge.kind {
        case .imageText:
            guard let body = challenge.imageBase64, !body.isEmpty else {
                throw CaptchaSolverError.imageUnavailable
            }
            task = [
                "type": "ImageToTextTask",
                "body": body,
                "phrase": false,
                "case": true,
                "numeric": 0,
                "math": false,
                "minLength": 1,
                "maxLength": 100
            ]

        case .arkose:
            guard let siteKey = challenge.siteKey, !siteKey.isEmpty else {
                throw CaptchaSolverError.unsupportedChallenge
            }
            task = [
                "type": "FunCaptchaTaskProxyless",
                "websiteURL": challenge.pageURL.absoluteString,
                "websitePublicKey": siteKey
            ]
            if let subdomain = challenge.subdomain, !subdomain.isEmpty {
                task["funcaptchaApiJSSubdomain"] = subdomain
            }
            if let blob = challenge.dataBlob, !blob.isEmpty {
                let payload: [String: String] = ["blob": blob]
                if let data = try? JSONSerialization.data(withJSONObject: payload),
                   let string = String(data: data, encoding: .utf8) {
                    task["data"] = string
                }
            }

        case .recaptchaV2:
            guard let siteKey = challenge.siteKey, !siteKey.isEmpty else {
                throw CaptchaSolverError.unsupportedChallenge
            }
            task = [
                "type": "RecaptchaV2TaskProxyless",
                "websiteURL": challenge.pageURL.absoluteString,
                "websiteKey": siteKey
            ]

        case .unsupported:
            throw CaptchaSolverError.unsupportedChallenge
        }

        return [
            "clientKey": apiKey,
            "task": task
        ]
    }

    private func post(path: String, body: [String: Any]) async throws -> Data {
        let url = baseURL.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        do {
            let (data, response) = try await Self.httpSession.data(for: request)
            if Task.isCancelled {
                throw CaptchaSolverError.cancelled
            }
            guard let http = response as? HTTPURLResponse else {
                throw CaptchaSolverError.invalidResponse
            }
            guard (200...299).contains(http.statusCode) else {
                throw CaptchaSolverError.network("The CAPTCHA solver service returned HTTP \(http.statusCode).")
            }
            return data
        } catch let error as CaptchaSolverError {
            throw error
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled {
                throw CaptchaSolverError.cancelled
            }
            throw CaptchaSolverError.network(Self.networkMessage(for: error))
        } catch {
            if Task.isCancelled {
                throw CaptchaSolverError.cancelled
            }
            throw CaptchaSolverError.network("Couldn't reach the CAPTCHA solver service.")
        }
    }

    // MARK: - Response parsing

    enum CreateTaskResult: Equatable {
        case task(String)
        case solution(CaptchaSolution)
    }

    static func parseCreateTaskResponse(_ data: Data) throws -> CreateTaskResult {
        let json = try jsonObject(from: data)

        if let error = providerError(in: json) {
            throw CaptchaSolverError.provider(error)
        }

        if let solution = parseSolution(in: json) {
            return .solution(solution)
        }

        if let taskId = json["taskId"] as? String, !taskId.isEmpty {
            return .task(taskId)
        }
        if let taskNumber = json["taskId"] as? NSNumber {
            return .task(taskNumber.stringValue)
        }

        throw CaptchaSolverError.invalidResponse
    }

    /// Returns `nil` while the solver is still working; throws when the service reports an error.
    static func parseTaskResultResponse(_ data: Data) throws -> CaptchaSolution? {
        let json = try jsonObject(from: data)

        if let error = providerError(in: json) {
            throw CaptchaSolverError.provider(error)
        }

        if let status = json["status"] as? String {
            switch status.lowercased() {
            case "ready":
                guard let solution = parseSolution(in: json) else {
                    throw CaptchaSolverError.invalidResponse
                }
                return solution
            case "processing":
                return nil
            case "error":
                throw CaptchaSolverError.provider("The CAPTCHA solver couldn't solve this challenge.")
            default:
                break
            }
        }

        if let solution = parseSolution(in: json) {
            return solution
        }
        return nil
    }

    private static func jsonObject(from data: Data) throws -> [String: Any] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CaptchaSolverError.invalidResponse
        }
        return json
    }

    private static func providerError(in json: [String: Any]) -> String? {
        let errorId = (json["errorId"] as? NSNumber)?.intValue ?? 0
        let code = (json["errorCode"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = (json["errorDescription"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        if errorId != 0 || (code?.isEmpty == false) {
            if let code, !code.isEmpty {
                return message(forProviderCode: code, description: description)
            }
            if let description, !description.isEmpty {
                return description
            }
            return "The CAPTCHA solver service returned an error."
        }
        return nil
    }

    private static func parseSolution(in json: [String: Any]) -> CaptchaSolution? {
        guard let solution = json["solution"] else { return nil }

        if let text = solution as? String, !text.isEmpty {
            return .token(text)
        }

        guard let dictionary = solution as? [String: Any] else { return nil }

        if let text = dictionary["text"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return .text(trimmed)
            }
        }
        for key in ["token", "gRecaptchaResponse", "captcha_voucher", "existing_token"] {
            if let token = dictionary[key] as? String, !token.isEmpty {
                return .token(token)
            }
        }
        return nil
    }

    static func message(forProviderCode code: String, description: String? = nil) -> String {
        switch code.uppercased() {
        case "ERROR_WRONG_USER_KEY", "ERROR_KEY_DOES_NOT_EXIST":
            return "The CAPTCHA solver API key was rejected. Check that it matches your solver service."
        case "ERROR_ZERO_BALANCE":
            return "Your CAPTCHA solver account has no balance."
        case "ERROR_NO_SLOT_AVAILABLE":
            return "The CAPTCHA solver is busy right now. Try again in a moment."
        case "ERROR_CAPTCHA_UNSOLVABLE":
            return "The solver couldn't solve this CAPTCHA. Tap Retry to try a fresh one."
        case "ERROR_IP_NOT_ALLOWED":
            return "The CAPTCHA solver rejected this device's IP address. Check the solver service settings."
        case "ERROR_TOO_BIG_CAPTCHA_FILESIZE", "ERROR_ZERO_CAPTCHA_FILESIZE", "ERROR_IMAGE_TYPE_NOT_SUPPORTED", "ERROR_WRONG_FILE_EXTENSION":
            return "The CAPTCHA image wasn't in a format the solver accepts."
        case "ERROR_PAGEURL", "ERROR_BAD_TOKEN_OR_PAGEURL":
            return "The solver needs a different verification page. Tap Retry to fetch a fresh challenge."
        case "ERROR_WRONG_CAPTCHA_ID", "ERROR_EMPTY_ACTION":
            return "The solver lost track of this challenge. Tap Retry."
        default:
            if let description, !description.isEmpty {
                return "\(description) (\(code))"
            }
            return "CAPTCHA solver error: \(code)"
        }
    }

    private static func networkMessage(for error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "No internet connection while contacting the CAPTCHA solver."
        case .timedOut:
            return "The CAPTCHA solver took too long to respond."
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "Couldn't reach the CAPTCHA solver service. Check the service URL."
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate:
            return "Couldn't make a secure connection to the CAPTCHA solver service."
        default:
            return "Couldn't reach the CAPTCHA solver service."
        }
    }
}

private final class CaptchaImageRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(
            request.url.map(CaptchaImageLoader.isAllowedAmazonURL) == true ? request : nil
        )
    }
}

enum CaptchaImageLoader {
    private static let redirectPolicy = CaptchaImageRedirectPolicy()
    private static let imageSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: redirectPolicy, delegateQueue: nil)
    }()

    static func isAllowedAmazonURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "amazon.com" || host.hasSuffix(".amazon.com")
    }

    /// Ensures an image CAPTCHA has base64 image data ready for the solver.
    static func prepare(_ challenge: CaptchaChallenge, cookieHeader: String?) async throws -> CaptchaChallenge {
        guard challenge.kind == .imageText, challenge.imageBase64 == nil else {
            return challenge
        }
        guard let source = challenge.imageURLString, !source.isEmpty else {
            throw CaptchaSolverError.imageUnavailable
        }

        if source.lowercased().hasPrefix("data:") {
            guard let comma = source.firstIndex(of: ",") else {
                throw CaptchaSolverError.imageUnavailable
            }
            let base64 = String(source[source.index(after: comma)...])
            guard !base64.isEmpty else {
                throw CaptchaSolverError.imageUnavailable
            }
            return challenge.withImageBase64(base64)
        }

        guard let url = URL(string: source, relativeTo: challenge.pageURL)?.absoluteURL,
              Self.isAllowedAmazonURL(url) else {
            throw CaptchaSolverError.imageUnavailable
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("image/avif,image/webp,image/png,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue(challenge.pageURL.absoluteString, forHTTPHeaderField: "Referer")
        if let cookieHeader, !cookieHeader.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        do {
            let (data, response) = try await imageSession.data(for: request)
            if Task.isCancelled {
                throw CancellationError()
            }
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  data.count <= 10_000_000 else {
                throw CaptchaSolverError.invalidResponse
            }
            return challenge.withImageBase64(data.base64EncodedString())
        } catch let error as CaptchaSolverError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            throw CaptchaSolverError.network("Couldn't download the CAPTCHA image from Amazon.")
        }
    }
}
