//
//  CaptchaModels.swift
//  Flexbot
//

import Foundation

enum CaptchaChallengeKind: String, Codable, Equatable {
    case imageText
    case arkose
    case recaptchaV2
    case unsupported

    var label: String {
        switch self {
        case .imageText: "Image CAPTCHA"
        case .arkose: "Arkose challenge"
        case .recaptchaV2: "reCAPTCHA"
        case .unsupported: "Unsupported CAPTCHA"
        }
    }
}

struct CaptchaChallenge: Equatable {
    let id: UUID
    var kind: CaptchaChallengeKind
    var pageURL: URL
    var siteKey: String?
    var subdomain: String?
    var dataBlob: String?
    var imageURLString: String?
    var imageBase64: String?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        kind: CaptchaChallengeKind,
        pageURL: URL,
        siteKey: String? = nil,
        subdomain: String? = nil,
        dataBlob: String? = nil,
        imageURLString: String? = nil,
        imageBase64: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.pageURL = pageURL
        self.siteKey = siteKey
        self.subdomain = subdomain
        self.dataBlob = dataBlob
        self.imageURLString = imageURLString
        self.imageBase64 = imageBase64
        self.createdAt = createdAt
    }

    func withImageBase64(_ base64: String) -> CaptchaChallenge {
        var copy = self
        copy.imageBase64 = base64
        return copy
    }

    func withKind(_ kind: CaptchaChallengeKind) -> CaptchaChallenge {
        var copy = self
        copy.kind = kind
        return copy
    }

    /// Parses the dictionary posted by the in-page detector.
    init?(message: [String: Any], fallbackPageURL: URL) {
        guard let rawKind = message["kind"] as? String,
              let kind = CaptchaChallengeKind(rawValue: rawKind) else {
            return nil
        }

        let pageString = (message["pageURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let pageURL = pageString.flatMap(URL.init(string:)) ?? fallbackPageURL

        self.init(
            kind: kind,
            pageURL: pageURL,
            siteKey: (message["siteKey"] as? String)?.nilIfEmpty,
            subdomain: (message["subdomain"] as? String)?.nilIfEmpty,
            dataBlob: (message["dataBlob"] as? String)?.nilIfEmpty,
            imageURLString: (message["imageURL"] as? String)?.nilIfEmpty
        )
    }
}

enum CaptchaSolution: Equatable {
    case text(String)
    case token(String)

    var value: String {
        switch self {
        case .text(let value), .token(let value): value
        }
    }
}

struct DetectedCaptcha: Equatable {
    let challenge: CaptchaChallenge
    let signature: String
}

struct FlexCaptchaChallenge: Equatable {
    let redirectURL: URL
    let statusCode: Int
}

enum CaptchaOrigin: String, Equatable {
    case offerRefresh
    case acceptOffer
    case signIn

    var label: String {
        switch self {
        case .offerRefresh: "Offer refresh"
        case .acceptOffer: "Block accept"
        case .signIn: "Sign-in"
        }
    }
}

struct PendingCaptcha: Equatable {
    let pageURL: URL
    let origin: CaptchaOrigin
    let createdAt: Date
}

enum CaptchaPhase: Equatable {
    case idle
    case detecting(origin: CaptchaOrigin, startedAt: Date)
    case solving(kind: CaptchaChallengeKind, origin: CaptchaOrigin, startedAt: Date)
    case succeeded(kind: CaptchaChallengeKind, origin: CaptchaOrigin, at: Date, duration: TimeInterval)
    case paused(message: String, origin: CaptchaOrigin?, at: Date)

    var isBusy: Bool {
        switch self {
        case .detecting, .solving: true
        default: false
        }
    }

    var isPaused: Bool {
        if case .paused = self { return true }
        return false
    }

    var origin: CaptchaOrigin? {
        switch self {
        case .detecting(let origin, _), .solving(_, let origin, _), .succeeded(_, let origin, _, _):
            return origin
        case .paused(_, let origin, _):
            return origin
        case .idle:
            return nil
        }
    }

    var title: String {
        switch self {
        case .idle:
            "Idle"
        case .detecting:
            "Checking verification"
        case .solving(let kind, _, _):
            "Solving \(kind.label.lowercased())"
        case .succeeded:
            "Solved"
        case .paused:
            "Needs attention"
        }
    }

    var detail: String {
        switch self {
        case .idle:
            "No CAPTCHA is being solved right now."
        case .detecting(let origin, _):
            "Opening Amazon's verification page for \(origin.label.lowercased())."
        case .solving(_, let origin, _):
            "\(origin.label) · Sending this challenge to your solver service."
        case .succeeded(let kind, _, _, let duration):
            "\(kind.label) solved in \(String(format: "%.1f", duration))s."
        case .paused(let message, _, _):
            message
        }
    }
}

struct CaptchaSolverStats: Codable, Equatable {
    var attempts: Int = 0
    var successes: Int = 0
    var failures: Int = 0
    var lastAttemptAt: Date?
    var lastSuccessAt: Date?
    var lastFailureAt: Date?
    var lastFailureMessage: String?
    var lastSolveDuration: TimeInterval?
}

enum CaptchaResolutionError: LocalizedError, Equatable {
    case failed(String)
    case rechallenged
    case paused(message: String, pageURL: URL, origin: CaptchaOrigin)

    var errorDescription: String? {
        switch self {
        case .failed(let message), .paused(let message, _, _):
            return message
        case .rechallenged:
            return "Amazon asked for another CAPTCHA right after Flexbot solved it. Tap Retry in Settings."
        }
    }
}

enum FlexCaptchaTokenParser {
    /// Pulls `uniqueValidationId` from the `sessionToken` query parameter Amazon adds after verification.
    static func uniqueValidationId(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let value = components.queryItems?
                .first(where: { $0.name == "sessionToken" })?
                .value else {
            return nil
        }
        return uniqueValidationId(fromSessionToken: value)
    }

    static func uniqueValidationId(fromSessionToken raw: String, depth: Int = 0) -> String? {
        guard depth < 3 else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) {
            if let dictionary = object as? [String: Any] {
                if let id = dictionary["uniqueValidationId"] as? String, !id.isEmpty {
                    return id
                }
                for value in dictionary.values {
                    if let nested = value as? [String: Any],
                       let id = nested["uniqueValidationId"] as? String,
                       !id.isEmpty {
                        return id
                    }
                }
            } else if let string = object as? String, !string.isEmpty {
                return uniqueValidationId(fromSessionToken: string, depth: depth + 1)
            }
        }

        if let decoded = trimmed.removingPercentEncoding, decoded != trimmed {
            return uniqueValidationId(fromSessionToken: decoded, depth: depth + 1)
        }

        return trimmed
    }
}

private extension String {
    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
