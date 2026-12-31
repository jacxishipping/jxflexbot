//
//  WorkerModels.swift
//  Flexbot
//

import Foundation
import Security

enum CloudWorkerKind: String, Equatable {
    case idle
    case hunting
    case paused
    case secured
    case reconnecting
    case error
    case sessionExpired = "session_expired"
    case verificationRequired = "verification_required"
    case scheduledPause = "scheduled_pause"
    case snoozed
}

struct CloudWorkerTelegramConfig: Codable, Equatable {
    let botToken: String
    let chatID: String
}

struct CloudWorkerAcceptedBlock: Codable, Equatable {
    let offer: BlockOffer
    let acceptedAt: Date
}

struct CloudWorkerStatus: Codable, Equatable {
    var paired: Bool
    var state: String
    var message: String?
    var isPaused: Bool
    var isScanning: Bool
    var isAccepting: Bool
    var heartbeatAt: Date?
    var lastScanAt: Date?
    var nextScanAt: Date?
    var scansToday: Int
    var offersSeenToday: Int
    var matchesToday: Int
    var securedToday: Int
    var lastAccepted: CloudWorkerAcceptedBlock?
    var dailyStats: [String: ActivityDayStats]?
    var activityRevision: Int?
    var snoozeUntil: Date?
    var lastWeeklySummaryWeekKey: String?
    var intervalSeconds: Int?
    var hasSession: Bool?

    var kind: CloudWorkerKind {
        CloudWorkerKind(rawValue: state) ?? .error
    }

    var stateTitle: String {
        if isPaused && kind == .secured {
            return "Block secured"
        }
        switch kind {
        case .idle: return "Cloud worker idle"
        case .hunting: return "Cloud worker hunting"
        case .paused: return "Cloud worker paused"
        case .secured: return "Block secured"
        case .reconnecting: return "Cloud worker reconnecting"
        case .error: return "Cloud worker error"
        case .sessionExpired: return "Amazon session expired"
        case .verificationRequired: return "Verification required"
        case .scheduledPause: return "Outside scan window"
        case .snoozed: return "Cloud worker snoozed"
        }
    }
}

struct CloudWorkerSnoozeRequest: Encodable {
    let minutes: Int
}

struct CloudWorkerPairRequest: Encodable {
    let token: String
    let session: AccountSession
    let filters: BlockFilters
    let warehouses: [Warehouse]
    let telegram: CloudWorkerTelegramConfig?
    let schedule: ScheduleSettings
    let weeklyGoal: Double?
    let weekStartWeekday: Int
    let lastWeeklySummaryWeekKey: String?
    let telegramOffset: Int
    let timezoneOffsetMinutes: Int
    let intervalSeconds: Int
}

struct CloudWorkerConfigUpdate: Encodable {
    let filters: BlockFilters?
    let warehouses: [Warehouse]?
    let session: AccountSession?
    let telegram: CloudWorkerTelegramConfig?
    let timezoneOffsetMinutes: Int?
    let intervalSeconds: Int?
    let schedule: ScheduleSettings?
    let weeklyGoal: Double?
    let weekStartWeekday: Int?
    let lastWeeklySummaryWeekKey: String?

    enum CodingKeys: String, CodingKey {
        case filters
        case warehouses
        case session
        case telegram
        case timezoneOffsetMinutes
        case intervalSeconds
        case schedule
        case weeklyGoal
        case weekStartWeekday
        case lastWeeklySummaryWeekKey
    }

    init(
        filters: BlockFilters?,
        warehouses: [Warehouse]?,
        session: AccountSession?,
        telegram: CloudWorkerTelegramConfig?,
        timezoneOffsetMinutes: Int?,
        intervalSeconds: Int?,
        schedule: ScheduleSettings? = nil,
        weeklyGoal: Double? = nil,
        weekStartWeekday: Int? = nil,
        lastWeeklySummaryWeekKey: String? = nil
    ) {
        self.filters = filters
        self.warehouses = warehouses
        self.session = session
        self.telegram = telegram
        self.timezoneOffsetMinutes = timezoneOffsetMinutes
        self.intervalSeconds = intervalSeconds
        self.schedule = schedule
        self.weeklyGoal = weeklyGoal
        self.weekStartWeekday = weekStartWeekday
        self.lastWeeklySummaryWeekKey = lastWeeklySummaryWeekKey
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(filters, forKey: .filters)
        try container.encodeIfPresent(warehouses, forKey: .warehouses)
        try container.encodeIfPresent(session, forKey: .session)
        if let telegram {
            try container.encode(telegram, forKey: .telegram)
        } else {
            try container.encodeNil(forKey: .telegram)
        }
        try container.encodeIfPresent(timezoneOffsetMinutes, forKey: .timezoneOffsetMinutes)
        try container.encodeIfPresent(intervalSeconds, forKey: .intervalSeconds)
        try container.encodeIfPresent(schedule, forKey: .schedule)
        if let weeklyGoal {
            try container.encode(weeklyGoal, forKey: .weeklyGoal)
        } else {
            try container.encodeNil(forKey: .weeklyGoal)
        }
        try container.encodeIfPresent(weekStartWeekday, forKey: .weekStartWeekday)
        try container.encodeIfPresent(lastWeeklySummaryWeekKey, forKey: .lastWeeklySummaryWeekKey)
    }
}

struct CloudWorkerResponse: Decodable {
    let ok: Bool
    let status: CloudWorkerStatus?
    let error: String?
}

struct CloudWorkerActivityResponse: Decodable {
    let ok: Bool
    let revision: Int?
    let records: [ActivityRecord]?
    let error: String?
}

enum CloudWorkerError: LocalizedError, Equatable {
    case invalidURL
    case missingSession
    case missingWarehouses
    case unauthorized
    case pairingConflict
    case notPaired
    case server(String)
    case network(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Enter the full https:// address of your deployed worker."
        case .missingSession:
            "Connect Amazon Flex before pairing a cloud worker."
        case .missingWarehouses:
            "Load your Amazon Flex warehouses before pairing a cloud worker."
        case .unauthorized:
            "This worker didn't accept the saved pairing. Pair it again."
        case .pairingConflict:
            "This worker is already paired with another Flexbot. Reset its data or use a fresh worker."
        case .notPaired:
            "This worker isn't paired yet. Pair it again from Settings."
        case .server(let message):
            message
        case .network(let message):
            message
        case .invalidResponse:
            "The cloud worker sent an unexpected response."
        }
    }

    static func friendlyMessage(for error: Error) -> String {
        if let workerError = error as? CloudWorkerError {
            return workerError.errorDescription ?? "Cloud worker request failed."
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "No internet connection."
            case .timedOut:
                return "The cloud worker took too long to respond."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "Couldn't reach the cloud worker. Check its URL and status."
            case .secureConnectionFailed, .serverCertificateUntrusted:
                return "Couldn't make a secure connection to the cloud worker."
            default:
                return "Couldn't reach the cloud worker."
            }
        }
        return error.localizedDescription
    }
}

enum CloudWorkerURL {
    static func normalized(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        return components.url
    }

    static func normalizedString(_ raw: String) -> String? {
        normalized(raw)?.absoluteString
    }
}

enum CloudWorkerToken {
    static func generate() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            let fallback = UUID().uuidString + UUID().uuidString
            return fallback.replacingOccurrences(of: "-", with: "").lowercased()
        }
        let data = Data(bytes)
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
