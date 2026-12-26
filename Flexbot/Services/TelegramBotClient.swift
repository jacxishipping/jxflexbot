//
//  TelegramBotClient.swift
//  Flexbot
//
//  Minimal Telegram Bot API client for alerts and bot commands.
//

import Foundation

enum TelegramError: LocalizedError, Equatable {
    case missingToken
    case unauthorized
    case conflict
    case rateLimited
    case invalidResponse
    case api(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .missingToken:
            "Add your Telegram bot token through Flexbot's secure key entry first."
        case .unauthorized:
            "Telegram rejected the bot token. Copy it again from @BotFather and check for extra spaces."
        case .conflict:
            "Another app is already listening to this bot. Make sure only this Flexbot is polling it."
        case .rateLimited:
            "Telegram is rate limiting requests. Flexbot will try again shortly."
        case .invalidResponse:
            "Telegram sent an unexpected response."
        case .api(let message):
            message
        case .network(let message):
            message
        }
    }

    static func friendlyMessage(for error: Error) -> String {
        if let telegramError = error as? TelegramError {
            return telegramError.errorDescription ?? "Telegram request failed."
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "No internet connection."
            case .timedOut:
                return "Telegram took too long to respond."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "Couldn't reach Telegram. Check your connection."
            case .secureConnectionFailed, .serverCertificateUntrusted:
                return "Couldn't make a secure connection to Telegram."
            default:
                return "Couldn't reach Telegram."
            }
        }
        return error.localizedDescription
    }
}

struct TelegramBotClient {
    static let tokenKey = "TELEGRAM_BOT_TOKEN"

    private let token: String

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 65
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    init(token: String) {
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func friendlyMessage(for error: Error) -> String {
        TelegramError.friendlyMessage(for: error)
    }

    // MARK: - Requests

    func getMe() async throws -> String? {
        let user: TelegramBotUser = try await request(method: "getMe", body: nil, as: TelegramBotUser.self)
        return user.username
    }

    func sendMessage(chatID: String, text: String, includeActions: Bool = false) async throws {
        let body = Self.sendMessagePayload(chatID: chatID, text: text, includeActions: includeActions)
        let _: TelegramRawResult = try await request(method: "sendMessage", body: body, as: TelegramRawResult.self)
    }

    func answerCallbackQuery(id: String, text: String? = nil) async throws {
        var body: [String: Any] = ["callback_query_id": id]
        if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            body["text"] = text
        }
        let _: TelegramRawResult = try await request(
            method: "answerCallbackQuery",
            body: body,
            as: TelegramRawResult.self
        )
    }

    func getUpdates(offset: Int?, timeout: Int) async throws -> [TelegramIncomingUpdate] {
        var body: [String: Any] = [
            "timeout": timeout,
            "allowed_updates": ["message", "callback_query"]
        ]
        if let offset {
            body["offset"] = offset
        }
        let data = try await perform(method: "getUpdates", body: body)
        return try Self.parseUpdates(from: data)
    }

    // MARK: - Payloads and parsing

    static func sendMessagePayload(chatID: String, text: String, includeActions: Bool) -> [String: Any] {
        var payload: [String: Any] = [
            "chat_id": chatID,
            "text": text,
            "disable_web_page_preview": true
        ]
        if includeActions {
            payload["reply_markup"] = [
                "inline_keyboard": [
                    [
                        ["text": "Pause", "callback_data": TelegramInlineAction.pause.callbackData],
                        ["text": "Resume", "callback_data": TelegramInlineAction.resume.callbackData]
                    ],
                    [
                        ["text": "Snooze 15m", "callback_data": TelegramInlineAction.snooze(15).callbackData],
                        ["text": "Snooze 30m", "callback_data": TelegramInlineAction.snooze(30).callbackData],
                        ["text": "Snooze 60m", "callback_data": TelegramInlineAction.snooze(60).callbackData]
                    ]
                ]
            ]
        }
        return payload
    }

    static func parseUpdates(from data: Data) throws -> [TelegramIncomingUpdate] {
        let envelope = try JSONDecoder().decode(TelegramEnvelope<[RawUpdate]>.self, from: data)
        guard envelope.ok else {
            throw Self.error(forCode: envelope.errorCode, description: envelope.description)
        }
        return (envelope.result ?? []).map { update in
            TelegramIncomingUpdate(
                updateId: update.updateId,
                chatID: update.message?.chat?.id ?? update.callbackQuery?.message?.chat?.id,
                messageText: update.message?.text,
                callbackQueryID: update.callbackQuery?.id,
                callbackData: update.callbackQuery?.data
            )
        }
    }

    static func error(forCode code: Int?, description: String?) -> TelegramError {
        switch code {
        case 401, 404:
            return .unauthorized
        case 409:
            return .conflict
        case 429:
            return .rateLimited
        default:
            if let description = description?.trimmingCharacters(in: .whitespacesAndNewlines),
               !description.isEmpty {
                let lowered = description.lowercased()
                if lowered.contains("chat not found") {
                    return .api("Telegram couldn't find that chat. Send /start to your bot and check the chat ID.")
                }
                if lowered.contains("can't initiate conversation") || lowered.contains("bot was blocked") {
                    return .api("Your bot can't message that chat yet. Open your bot in Telegram, send /start, then try again.")
                }
                return .api(description)
            }
            return .invalidResponse
        }
    }

    // MARK: - Transport

    private func request<T: Decodable>(method: String, body: [String: Any]?, as type: T.Type) async throws -> T {
        let data = try await perform(method: method, body: body)
        let envelope: TelegramEnvelope<T>
        do {
            envelope = try JSONDecoder().decode(TelegramEnvelope<T>.self, from: data)
        } catch {
            throw TelegramError.invalidResponse
        }
        guard envelope.ok else {
            throw Self.error(forCode: envelope.errorCode, description: envelope.description)
        }
        guard let result = envelope.result else {
            throw TelegramError.invalidResponse
        }
        return result
    }

    private func perform(method: String, body: [String: Any]?) async throws -> Data {
        guard !token.isEmpty else { throw TelegramError.missingToken }
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/\(method)") else {
            throw TelegramError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body ?? [:])
        } catch {
            throw TelegramError.invalidResponse
        }

        do {
            let (data, response) = try await Self.session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw TelegramError.invalidResponse
            }
            guard (200..<300).contains(http.statusCode) else {
                let envelope = try? JSONDecoder().decode(TelegramEnvelope<TelegramRawResult>.self, from: data)
                throw Self.error(forCode: http.statusCode, description: envelope?.description)
            }
            return data
        } catch let error as TelegramError {
            throw error
        } catch let urlError as URLError {
            if urlError.code == .cancelled {
                throw CancellationError()
            }
            throw TelegramError.network(Self.friendlyMessage(for: urlError))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw TelegramError.network(Self.friendlyMessage(for: error))
        }
    }
}

private struct TelegramEnvelope<T: Decodable>: Decodable {
    let ok: Bool
    let result: T?
    let description: String?
    let errorCode: Int?

    enum CodingKeys: String, CodingKey {
        case ok
        case result
        case description
        case errorCode = "error_code"
    }
}

private struct TelegramRawResult: Decodable {
    init(from decoder: Decoder) throws {}
}

private struct TelegramBotUser: Decodable {
    let username: String?
}

private struct RawUpdate: Decodable {
    let updateId: Int
    let message: RawMessage?
    let callbackQuery: RawCallbackQuery?

    enum CodingKeys: String, CodingKey {
        case updateId = "update_id"
        case message
        case callbackQuery = "callback_query"
    }
}

private struct RawMessage: Decodable {
    let chat: RawChat?
    let text: String?
}

private struct RawChat: Decodable {
    let id: String

    enum CodingKeys: String, CodingKey {
        case id
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let numeric = try? container.decode(Int64.self, forKey: .id) {
            id = String(numeric)
        } else if let text = try? container.decode(String.self, forKey: .id) {
            id = text
        } else {
            throw DecodingError.typeMismatch(
                Int64.self,
                DecodingError.Context(codingPath: decoder.codingPath + [CodingKeys.id], debugDescription: "Expected a chat id")
            )
        }
    }
}

private struct RawCallbackQuery: Decodable {
    let id: String
    let data: String?
    let message: RawMessage?
}
