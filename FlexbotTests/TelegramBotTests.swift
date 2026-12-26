//
//  TelegramBotTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

@Suite("Telegram bot")
struct TelegramBotTests {
    @Test func parsesSupportedCommands() {
        #expect(TelegramCommand.parse("/status") == .status)
        #expect(TelegramCommand.parse("  /pause  ") == .pause)
        #expect(TelegramCommand.parse("/resume@FlexbotBot") == .resume)
        #expect(TelegramCommand.parse("/filters") == .filters)
        #expect(TelegramCommand.parse("/stop") == .stop)
        #expect(TelegramCommand.parse("/start") == .start)
        #expect(TelegramCommand.parse("/unknown") == .unknown("unknown"))
        #expect(TelegramCommand.parse("hello") == nil)
        #expect(TelegramCommand.parse("") == nil)
    }

    @Test func parsesInlineActionsIncludingSnooze() {
        #expect(TelegramInlineAction.parse("pause") == .pause)
        #expect(TelegramInlineAction.parse("resume") == .resume)
        #expect(TelegramInlineAction.parse("snooze:15") == .snooze(15))
        #expect(TelegramInlineAction.parse("snooze:30") == .snooze(30))
        #expect(TelegramInlineAction.parse("snooze:60") == .snooze(60))
        #expect(TelegramInlineAction.parse("snooze:45") == nil)
        #expect(TelegramInlineAction.parse("other") == nil)
    }

    @Test func normalizesChatIDs() {
        #expect(TelegramChatID.normalized(" 123456789 ") == "123456789")
        #expect(TelegramChatID.normalized("-1001234567890") == "-1001234567890")
        #expect(TelegramChatID.normalized("@channel") == nil)
        #expect(TelegramChatID.normalized("abc") == nil)
        #expect(TelegramChatID.normalized("-") == nil)
        #expect(TelegramChatID.normalized("") == nil)
    }

    @Test func alertTextIncludesBlockDetailsAndReason() {
        let start = Date(timeIntervalSince1970: 1_781_000_000)
        let offer = BlockOffer(
            offerId: "offer-1",
            warehouseId: "dlv2",
            warehouseName: "DLV2 · North Valley Station",
            locationDetail: nil,
            pay: 92,
            currencyCode: "USD",
            startTime: start,
            endTime: start.addingTimeInterval(4 * 60 * 60),
            isSurge: false,
            receivedAt: start,
            source: .demo
        )

        let matched = TelegramMessageFormatter.alertText(kind: .matched, offer: offer)
        #expect(matched.contains("Matching block found"))
        #expect(matched.contains("$92"))
        #expect(matched.contains("Duration: 4h"))
        #expect(matched.contains("Warehouse: DLV2 · North Valley Station"))

        let missed = TelegramMessageFormatter.alertText(
            kind: .missed,
            offer: offer,
            reason: "That block was no longer available."
        )
        #expect(missed.contains("Matching block missed"))
        #expect(missed.contains("Reason: That block was no longer available."))

        let accepted = TelegramMessageFormatter.alertText(kind: .accepted, offer: offer)
        #expect(accepted.contains("Block secured"))
        #expect(accepted.contains("$92"))
    }

    @Test func alertPayloadIncludesPauseAndResumeInlineButtons() throws {
        let payload = TelegramBotClient.sendMessagePayload(
            chatID: "123",
            text: "Hello",
            includeActions: true
        )
        let data = try JSONSerialization.data(withJSONObject: payload)
        let decoded = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let markup = try #require(decoded["reply_markup"] as? [String: Any])
        let rows = try #require(markup["inline_keyboard"] as? [[[String: String]]])
        #expect(rows.count == 2)
        #expect(rows[0].count == 2)
        #expect(rows[0][0]["text"] == "Pause")
        #expect(rows[0][0]["callback_data"] == "pause")
        #expect(rows[0][1]["text"] == "Resume")
        #expect(rows[0][1]["callback_data"] == "resume")
        #expect(rows[1].count == 3)
        #expect(rows[1][0]["callback_data"] == "snooze:15")
        #expect(rows[1][1]["callback_data"] == "snooze:30")
        #expect(rows[1][2]["callback_data"] == "snooze:60")

        let plain = TelegramBotClient.sendMessagePayload(chatID: "123", text: "Status", includeActions: false)
        #expect(plain["reply_markup"] == nil)
    }

    @Test func parsesMessageAndCallbackUpdates() throws {
        let json = """
        {
          "ok": true,
          "result": [
            {
              "update_id": 100,
              "message": {
                "chat": { "id": 987654321 },
                "text": "/pause"
              }
            },
            {
              "update_id": 101,
              "callback_query": {
                "id": "callback-1",
                "data": "resume",
                "message": {
                  "chat": { "id": 987654321 },
                  "text": "Matching block found"
                }
              }
            },
            {
              "update_id": 102,
              "message": {
                "chat": { "id": -100555 },
                "text": "hello"
              }
            }
          ]
        }
        """
        let updates = try TelegramBotClient.parseUpdates(from: Data(json.utf8))

        #expect(updates.count == 3)
        #expect(updates[0].updateId == 100)
        #expect(updates[0].chatID == "987654321")
        #expect(updates[0].messageText == "/pause")
        #expect(updates[0].callbackQueryID == nil)

        #expect(updates[1].updateId == 101)
        #expect(updates[1].chatID == "987654321")
        #expect(updates[1].callbackQueryID == "callback-1")
        #expect(updates[1].callbackData == "resume")

        #expect(updates[2].chatID == "-100555")
        #expect(updates[2].messageText == "hello")
    }

    @Test func parseUpdatesMapsAPIErrors() {
        let json = """
        { "ok": false, "error_code": 401, "description": "Unauthorized" }
        """
        #expect(throws: TelegramError.unauthorized) {
            _ = try TelegramBotClient.parseUpdates(from: Data(json.utf8))
        }
    }

    @Test func statusAndFiltersReflectWorkerState() {
        var filters = BlockFilters.default
        filters.minPay = 85
        filters.minDurationMinutes = 240
        filters.startMinutes = 6 * 60
        filters.endMinutes = 22 * 60

        let snapshot = TelegramWorkerSnapshot(
            stateTitle: "Hunting blocks",
            modeTitle: "Demo Mode",
            isConnected: false,
            scans: 12,
            offersSeen: 7,
            matches: 2,
            secured: 1,
            lastScanAt: Date(timeIntervalSince1970: 1_781_000_000),
            filters: filters,
            warehouseSummary: "All 4 warehouses"
        )

        let status = TelegramMessageFormatter.statusText(snapshot)
        #expect(status.contains("State: Hunting blocks"))
        #expect(status.contains("Mode: Demo Mode"))
        #expect(status.contains("Scans: 12"))
        #expect(status.contains("Matches: 2"))
        #expect(status.contains("Secured: 1"))
        #expect(status.contains("Last scan:"))
        #expect(status.contains("$85+"))
        #expect(status.contains("All 4 warehouses"))

        let filtersText = TelegramMessageFormatter.filtersText(
            filters: filters,
            warehouseSummary: "2 of 4 warehouses"
        )
        #expect(filtersText.contains("Minimum pay: $85"))
        #expect(filtersText.contains("Minimum length: 4h"))
        #expect(filtersText.contains("Warehouses: 2 of 4 warehouses"))
    }

    @Test func sessionStorePersistsTelegramLinkAndOffset() {
        let suite = "FlexbotTests.Telegram.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.tests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
        }

        #expect(store.loadTelegramChatID() == nil)
        #expect(store.loadTelegramLastUpdateID() == 0)

        store.saveTelegramChatID("123456789")
        store.saveTelegramLastUpdateID(42)
        #expect(store.loadTelegramChatID() == "123456789")
        #expect(store.loadTelegramLastUpdateID() == 42)

        store.saveTelegramChatID(nil)
        #expect(store.loadTelegramChatID() == nil)
    }
}
