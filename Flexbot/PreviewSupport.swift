//
//  PreviewSupport.swift
//  Flexbot
//

import Foundation

extension FlexbotModel {
    /// Self-contained sample state for SwiftUI previews.
    static func preview() -> FlexbotModel {
        let suiteName = "FlexbotPreview"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)

        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.preview"
        )
        store.clearSession()

        let model = FlexbotModel(store: store)
        let now = Date()
        let start = now.addingTimeInterval(2 * 60 * 60)

        let weakOffer = BlockOffer(
            offerId: "preview-weak",
            warehouseId: "demo-vnv2",
            warehouseName: "VNV2 · Same-Day Station",
            locationDetail: nil,
            pay: 58,
            currencyCode: "USD",
            startTime: start,
            endTime: start.addingTimeInterval(3 * 60 * 60),
            isSurge: false,
            receivedAt: now.addingTimeInterval(-3),
            source: .demo
        )

        let matchingOffer = BlockOffer(
            offerId: "preview-match",
            warehouseId: "demo-dlv2",
            warehouseName: "DLV2 · North Valley Station",
            locationDetail: nil,
            pay: 92,
            currencyCode: "USD",
            startTime: start,
            endTime: start.addingTimeInterval(4 * 60 * 60),
            isSurge: true,
            receivedAt: now,
            source: .demo
        )

        model.feed = [
            FeedItem(offer: matchingOffer, outcome: .matched, reason: "Meets every filter", timestamp: now),
            FeedItem(offer: weakOffer, outcome: .skipped, reason: "Below $70 minimum", timestamp: now.addingTimeInterval(-3))
        ]
        return model
    }
}
