//
//  FeedItem.swift
//  Flexbot
//

import Foundation

enum OfferOutcome: String, Codable, Hashable, CaseIterable {
    case matched
    case accepted
    case skipped
    case failed

    var label: String {
        switch self {
        case .matched: "Matched"
        case .accepted: "Secured"
        case .skipped: "Skipped"
        case .failed: "Accept failed"
        }
    }

    var systemImage: String {
        switch self {
        case .matched: "bolt.fill"
        case .accepted: "checkmark.seal.fill"
        case .skipped: "minus.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }
}

struct FeedItem: Identifiable, Codable, Equatable {
    let id: UUID
    var offer: BlockOffer
    var outcome: OfferOutcome
    var reason: String
    var timestamp: Date

    init(id: UUID = UUID(), offer: BlockOffer, outcome: OfferOutcome, reason: String, timestamp: Date = Date()) {
        self.id = id
        self.offer = offer
        self.outcome = outcome
        self.reason = reason
        self.timestamp = timestamp
    }

    var accessibilityLabel: String {
        "\(offer.payText) block, \(offer.dateText), \(offer.locationText). \(outcome.label): \(reason)."
    }
}

struct AcceptedBlock: Identifiable, Codable, Equatable {
    let id: UUID
    let offer: BlockOffer
    let acceptedAt: Date

    init(id: UUID = UUID(), offer: BlockOffer, acceptedAt: Date = Date()) {
        self.id = id
        self.offer = offer
        self.acceptedAt = acceptedAt
    }

    var acceptedAtText: String {
        "Accepted \(acceptedAt.formatted(date: .abbreviated, time: .shortened))"
    }
}
