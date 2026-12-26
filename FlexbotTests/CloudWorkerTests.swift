//
//  CloudWorkerTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

@Suite("Cloud worker")
struct CloudWorkerTests {
    @Test func normalizesWorkerURLs() {
        #expect(CloudWorkerURL.normalizedString("worker.example.com") == "https://worker.example.com")
        #expect(CloudWorkerURL.normalizedString("https://worker.example.com/") == "https://worker.example.com")
        #expect(CloudWorkerURL.normalizedString("  https://worker.example.com/api/// ") == "https://worker.example.com/api")
        #expect(CloudWorkerURL.normalizedString("http://localhost:8080") == "http://localhost:8080")
        #expect(CloudWorkerURL.normalizedString("") == nil)
        #expect(CloudWorkerURL.normalizedString("not a url") == nil)
    }

    @Test func generatesUniqueURLSafeTokens() {
        let first = CloudWorkerToken.generate()
        let second = CloudWorkerToken.generate()
        #expect(first.count >= 40)
        #expect(second.count >= 40)
        #expect(first != second)
        #expect(!first.contains("+"))
        #expect(!first.contains("/"))
        #expect(!first.contains("="))
    }

    @Test func decodesWorkerStatusWithDatesAndAcceptedBlock() throws {
        let json = """
        {
          "ok": true,
          "status": {
            "paired": true,
            "state": "hunting",
            "message": null,
            "isPaused": false,
            "isScanning": true,
            "isAccepting": false,
            "heartbeatAt": "2026-06-15T08:00:00.123Z",
            "lastScanAt": "2026-06-15T07:59:58.000Z",
            "nextScanAt": "2026-06-15T08:00:01.000Z",
            "scansToday": 42,
            "offersSeenToday": 12,
            "matchesToday": 3,
            "securedToday": 1,
            "lastAccepted": {
              "offer": {
                "offerId": "offer-1",
                "warehouseId": "dlv2",
                "warehouseName": "DLV2 · North Valley Station",
                "locationDetail": null,
                "pay": 92,
                "currencyCode": "USD",
                "startTime": "2026-06-15T09:00:00.000Z",
                "endTime": "2026-06-15T13:00:00.000Z",
                "isSurge": false,
                "receivedAt": "2026-06-15T08:00:00.000Z",
                "source": "live"
              },
              "acceptedAt": "2026-06-15T08:00:00.500Z"
            },
            "intervalSeconds": 2,
            "hasSession": true
          }
        }
        """
        let response = try CloudWorkerClient.makeDecoder().decode(CloudWorkerResponse.self, from: Data(json.utf8))
        #expect(response.ok)
        let status = try #require(response.status)
        #expect(status.paired)
        #expect(status.kind == .hunting)
        #expect(status.isScanning)
        #expect(status.scansToday == 42)
        #expect(status.offersSeenToday == 12)
        #expect(status.matchesToday == 3)
        #expect(status.securedToday == 1)
        #expect(status.heartbeatAt != nil)
        #expect(status.lastAccepted?.offer.pay == 92)
        #expect(status.lastAccepted?.offer.warehouseName == "DLV2 · North Valley Station")
        #expect(status.lastAccepted?.acceptedAt != nil)
    }

    @Test func decodesUnknownWorkerStateAsError() throws {
        let json = """
        {
          "ok": true,
          "status": {
            "paired": true,
            "state": "something_new",
            "message": "Unexpected state",
            "isPaused": false,
            "isScanning": false,
            "isAccepting": false,
            "heartbeatAt": "2026-06-15T08:00:00.000Z",
            "scansToday": 0,
            "offersSeenToday": 0,
            "matchesToday": 0,
            "securedToday": 0
          }
        }
        """
        let response = try CloudWorkerClient.makeDecoder().decode(CloudWorkerResponse.self, from: Data(json.utf8))
        let status = try #require(response.status)
        #expect(status.kind == .error)
        #expect(status.lastAccepted == nil)
    }

    @Test func configUpdateEncodesPartialPatchAndClearsTelegram() throws {
        var filters = BlockFilters.default
        filters.minPay = 90
        let update = CloudWorkerConfigUpdate(
            filters: filters,
            warehouses: [Warehouse(id: "dlv2", name: "DLV2", isSample: false)],
            session: nil,
            telegram: nil,
            timezoneOffsetMinutes: -420,
            intervalSeconds: 2
        )
        let data = try CloudWorkerClient.makeEncoder().encode(update)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["filters"] != nil)
        #expect(object["warehouses"] != nil)
        #expect(object["session"] == nil)
        #expect(object.keys.contains("telegram"))
        #expect(object["telegram"] is NSNull)
        #expect(object["timezoneOffsetMinutes"] as? Int == -420)
        #expect(object["intervalSeconds"] as? Int == 2)

        let telegramOnly = CloudWorkerConfigUpdate(
            filters: nil,
            warehouses: nil,
            session: nil,
            telegram: CloudWorkerTelegramConfig(botToken: "token", chatID: "123"),
            timezoneOffsetMinutes: nil,
            intervalSeconds: nil
        )
        let telegramData = try CloudWorkerClient.makeEncoder().encode(telegramOnly)
        let telegramObject = try #require(try JSONSerialization.jsonObject(with: telegramData) as? [String: Any])
        #expect(telegramObject["filters"] == nil)
        #expect(telegramObject["warehouses"] == nil)
        #expect((telegramObject["telegram"] as? [String: String])?["chatID"] == "123")
    }

    @Test func sessionStorePersistsWorkerURLAndToken() {
        let suite = "FlexbotTests.CloudWorker.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.workerTests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
            store.clearCloudWorkerToken()
        }

        #expect(store.loadCloudWorkerURL() == nil)
        #expect(store.loadCloudWorkerToken() == nil)

        store.saveCloudWorkerURL("https://worker.example.com")
        #expect(store.saveCloudWorkerToken("pairing-token-123456"))
        #expect(store.loadCloudWorkerURL() == "https://worker.example.com")
        #expect(store.loadCloudWorkerToken() == "pairing-token-123456")

        store.saveCloudWorkerURL(nil)
        store.clearCloudWorkerToken()
        #expect(store.loadCloudWorkerURL() == nil)
        #expect(store.loadCloudWorkerToken() == nil)
    }
}
