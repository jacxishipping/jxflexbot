//
//  CloudWorkerClient.swift
//  Flexbot
//
//  Talks to the paired always-on cloud worker.
//

import Foundation

struct CloudWorkerClient {
    let baseURL: URL
    let token: String?

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 25
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let internetFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = fractionalFormatter.date(from: string) ?? internetFormatter.date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected an ISO-8601 date."
            )
        }
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    // MARK: - Endpoints

    func pair(_ payload: CloudWorkerPairRequest) async throws -> CloudWorkerStatus {
        try await request(method: "POST", path: "v1/pair", body: payload)
    }

    func fetchStatus() async throws -> CloudWorkerStatus {
        try await request(method: "GET", path: "v1/status", body: Optional<CloudWorkerConfigUpdate>.none)
    }

    func updateConfig(_ update: CloudWorkerConfigUpdate) async throws -> CloudWorkerStatus {
        try await request(method: "PUT", path: "v1/config", body: update)
    }

    func setPaused(_ paused: Bool) async throws -> CloudWorkerStatus {
        try await request(
            method: "POST",
            path: paused ? "v1/pause" : "v1/resume",
            body: Optional<CloudWorkerConfigUpdate>.none
        )
    }

    func snooze(minutes: Int) async throws -> CloudWorkerStatus {
        try await request(
            method: "POST",
            path: "v1/snooze",
            body: CloudWorkerSnoozeRequest(minutes: minutes)
        )
    }

    func unpair() async throws -> CloudWorkerStatus {
        try await request(method: "DELETE", path: "v1/pair", body: Optional<CloudWorkerConfigUpdate>.none)
    }

    func fetchActivity() async throws -> CloudWorkerActivityResponse {
        let data = try await perform(method: "GET", path: "v1/activity", body: Optional<CloudWorkerConfigUpdate>.none)
        let response: CloudWorkerActivityResponse
        do {
            response = try Self.makeDecoder().decode(CloudWorkerActivityResponse.self, from: data)
        } catch {
            throw CloudWorkerError.invalidResponse
        }
        guard response.ok else {
            throw CloudWorkerError.server(response.error ?? "Cloud worker activity request failed.")
        }
        return response
    }

    func clearActivity() async throws -> CloudWorkerStatus {
        try await request(method: "DELETE", path: "v1/activity", body: Optional<CloudWorkerConfigUpdate>.none)
    }

    // MARK: - Transport

    private func request<Body: Encodable>(
        method: String,
        path: String,
        body: Body?
    ) async throws -> CloudWorkerStatus {
        let data = try await perform(method: method, path: path, body: body)
        let decoded: CloudWorkerResponse
        do {
            decoded = try Self.makeDecoder().decode(CloudWorkerResponse.self, from: data)
        } catch {
            throw CloudWorkerError.invalidResponse
        }
        guard decoded.ok else {
            throw CloudWorkerError.server(decoded.error ?? "Cloud worker request failed.")
        }
        guard let status = decoded.status else {
            throw CloudWorkerError.invalidResponse
        }
        return status
    }

    private func perform<Body: Encodable>(
        method: String,
        path: String,
        body: Body?
    ) async throws -> Data {
        let url = baseURL.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            do {
                request.httpBody = try Self.makeEncoder().encode(body)
            } catch {
                throw CloudWorkerError.invalidResponse
            }
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: request)
        } catch let urlError as URLError {
            if urlError.code == .cancelled {
                throw CancellationError()
            }
            throw CloudWorkerError.network(CloudWorkerError.friendlyMessage(for: urlError))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw CloudWorkerError.network(CloudWorkerError.friendlyMessage(for: error))
        }

        guard let http = response as? HTTPURLResponse else {
            throw CloudWorkerError.invalidResponse
        }

        let decoded: CloudWorkerResponse
        do {
            decoded = try Self.makeDecoder().decode(CloudWorkerResponse.self, from: data)
        } catch {
            if http.statusCode == 401 {
                throw CloudWorkerError.unauthorized
            }
            if http.statusCode == 404 {
                throw CloudWorkerError.server("The cloud worker URL didn't answer like a Flexbot worker.")
            }
            throw CloudWorkerError.invalidResponse
        }

        if http.statusCode == 401 {
            if let message = decoded.error?.lowercased(), message.contains("not paired") {
                throw CloudWorkerError.notPaired
            }
            throw CloudWorkerError.unauthorized
        }
        if http.statusCode == 409 {
            throw CloudWorkerError.pairingConflict
        }
        guard (200..<300).contains(http.statusCode), decoded.ok else {
            throw CloudWorkerError.server(decoded.error ?? "Cloud worker request failed (HTTP \(http.statusCode)).")
        }
        return data
    }
}
