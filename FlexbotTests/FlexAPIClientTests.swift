//
//  FlexAPIClientTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

@Suite("Flex API parsing")
struct FlexAPIClientTests {
    @Test func offerListIsMappedIntoSortedBlockData() throws {
        let json = """
        {
          "offerList": [
            {
              "offerId": "offer-1",
              "serviceAreaId": "area-1",
              "startTime": 1800000000,
              "endTime": 1800010800,
              "hidden": false,
              "rateInfo": {
                "priceAmount": 92,
                "currency": "USD",
                "isSurge": true,
                "surgeMultiplier": "22%"
              },
              "startingLocation": {
                "startingLocationName": "VNV2 - Sub Same-Day",
                "address": {
                  "address1": "123 Main St",
                  "city": "Las Vegas",
                  "state": "NV"
                }
              }
            }
          ]
        }
        """

        let envelope = try JSONDecoder().decode(FlexOffersEnvelope.self, from: Data(json.utf8))
        let mapped = FlexAPIClient.mapOffers(
            rawOffers: envelope.offerList,
            warehouseNames: ["area-1": "VNV2 · Same-Day Station"],
            source: .live,
            now: Date(timeIntervalSince1970: 1800000000)
        )

        let offer = try #require(mapped.first)
        #expect(offer.offerId == "offer-1")
        #expect(offer.warehouseId == "area-1")
        #expect(offer.warehouseName == "VNV2 · Same-Day Station")
        #expect(offer.pay == 92)
        #expect(offer.currencyCode == "USD")
        #expect(offer.isSurge)
        #expect(offer.durationMinutes == 180)
        #expect(abs(offer.hourlyRate - (92.0 / 3.0)) < 0.001)
        #expect(offer.locationDetail == "VNV2 - Sub Same-Day")
        #expect(offer.source == .live)
        #expect(offer.startTime == Date(timeIntervalSince1970: 1800000000))
        #expect(offer.endTime == Date(timeIntervalSince1970: 1800010800))
    }

    @Test func numericStringsAndMillisecondEpochsAreAccepted() throws {
        let json = """
        {
          "offerList": [
            {
              "offerId": "offer-2",
              "serviceAreaId": "area-2",
              "startTime": "1800000000000",
              "endTime": "1800003600000",
              "rateInfo": {
                "priceAmount": "66.5",
                "currency": "USD",
                "isSurge": false
              }
            }
          ]
        }
        """

        let envelope = try JSONDecoder().decode(FlexOffersEnvelope.self, from: Data(json.utf8))
        let mapped = FlexAPIClient.mapOffers(
            rawOffers: envelope.offerList,
            warehouseNames: [:],
            source: .live
        )

        let offer = try #require(mapped.first)
        #expect(offer.pay == 66.5)
        #expect(offer.durationMinutes == 60)
        #expect(offer.startTime == Date(timeIntervalSince1970: 1800000000))
        #expect(offer.warehouseName.hasPrefix("Warehouse "))
    }

    @Test func offersWithoutPayOrWithInvalidTimesAreDropped() throws {
        let json = """
        {
          "offerList": [
            {
              "offerId": "no-pay",
              "serviceAreaId": "area-1",
              "startTime": 1800000000,
              "endTime": 1800010800
            },
            {
              "offerId": "backwards",
              "serviceAreaId": "area-1",
              "startTime": 1800010800,
              "endTime": 1800000000,
              "rateInfo": { "priceAmount": 80 }
            },
            {
              "offerId": "good",
              "serviceAreaId": "area-1",
              "startTime": 1800000000,
              "endTime": 1800010800,
              "rateInfo": { "priceAmount": 80 }
            }
          ]
        }
        """

        let envelope = try JSONDecoder().decode(FlexOffersEnvelope.self, from: Data(json.utf8))
        let mapped = FlexAPIClient.mapOffers(
            rawOffers: envelope.offerList,
            warehouseNames: ["area-1": "Station"],
            source: .live
        )

        #expect(mapped.map(\.offerId) == ["good"])
    }

    @Test func warehouseNamesPreferPoolAndFallBackForMissingNames() {
        let pool = [
            ServiceAreaPoolItem(serviceAreaId: "area-1", serviceAreaName: "VNV2 · Same-Day Station"),
            ServiceAreaPoolItem(serviceAreaId: "area-3", serviceAreaName: "")
        ]
        let mapped = FlexAPIClient.mapWarehouses(
            eligible: ["area-1", "area-2", "area-3", "area-1"],
            pool: pool
        )

        #expect(mapped.map(\.id) == ["area-1", "area-2", "area-3"])
        #expect(mapped[0].name == "VNV2 · Same-Day Station")
        #expect(mapped[1].name.hasPrefix("Warehouse "))
        #expect(mapped[2].name.hasPrefix("Warehouse "))
        #expect(mapped.allSatisfy { !$0.isSample })
    }

    @Test func friendlyMessagesCoverCommonNetworkFailures() {
        #expect(FlexAPIError.friendlyMessage(for: URLError(.notConnectedToInternet)) == "No internet connection.")
        #expect(FlexAPIError.friendlyMessage(for: URLError(.timedOut)) == "Amazon took too long to respond.")
        #expect(FlexAPIError.friendlyMessage(for: FlexAPIError.offerUnavailable) == "That block was no longer available.")
    }
}
