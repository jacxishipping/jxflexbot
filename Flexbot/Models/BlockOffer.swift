//
//  BlockOffer.swift
//  Flexbot
//

import Foundation

enum OfferSource: String, Codable, Hashable {
    case demo
    case live

    var label: String {
        switch self {
        case .demo: "Demo Mode"
        case .live: "Amazon Flex"
        }
    }
}

struct Warehouse: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let isSample: Bool

    static let demoWarehouses: [Warehouse] = [
        Warehouse(id: "demo-vnv2", name: "VNV2 · Same-Day Station", isSample: true),
        Warehouse(id: "demo-dlv2", name: "DLV2 · North Valley Station", isSample: true),
        Warehouse(id: "demo-dlv4", name: "DLV4 · Riverside Station", isSample: true),
        Warehouse(id: "demo-c116", name: "C116 · Whole Foods", isSample: true)
    ]
}

/// A delivery block offered in Amazon Flex, normalised for filtering and display.
struct BlockOffer: Codable, Identifiable, Hashable {
    let offerId: String
    let warehouseId: String
    let warehouseName: String
    let locationDetail: String?
    let pay: Double
    let currencyCode: String
    let startTime: Date
    let endTime: Date
    let isSurge: Bool
    let receivedAt: Date
    let source: OfferSource

    var id: String { offerId }

    var durationMinutes: Int {
        max(1, Int((endTime.timeIntervalSince(startTime) / 60).rounded()))
    }

    var durationHours: Double {
        Double(durationMinutes) / 60
    }

    var hourlyRate: Double {
        guard durationHours > 0 else { return pay }
        return pay / durationHours
    }

    var payText: String {
        FlexFormatters.money(pay, currencyCode: currencyCode)
    }

    var hourlyRateText: String {
        "\(FlexFormatters.money(hourlyRate, currencyCode: currencyCode))/hr"
    }

    var locationText: String {
        guard let detail = locationDetail?.trimmingCharacters(in: .whitespacesAndNewlines),
              !detail.isEmpty else {
            return warehouseName
        }
        return "\(warehouseName) · \(detail)"
    }

    var dateText: String {
        "\(FlexFormatters.dayLabel(for: startTime)) · \(FlexFormatters.timeRange(start: startTime, end: endTime))"
    }

    var fullDateText: String {
        "\(FlexFormatters.weekdayDate(startTime)) · \(FlexFormatters.timeRange(start: startTime, end: endTime))"
    }
}

struct RawFlexOffer: Decodable {
    let offerId: String
    let serviceAreaId: String
    let startTime: Double
    let endTime: Double
    let hidden: Bool?
    let rateInfo: RawRateInfo?
    let startingLocation: RawStartingLocation?

    enum CodingKeys: String, CodingKey {
        case offerId
        case serviceAreaId
        case startTime
        case endTime
        case hidden
        case rateInfo
        case startingLocation
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        offerId = try container.decode(String.self, forKey: .offerId)
        serviceAreaId = try container.decode(String.self, forKey: .serviceAreaId)
        startTime = try container.decodeFlexDouble(forKey: .startTime)
        endTime = try container.decodeFlexDouble(forKey: .endTime)
        hidden = try? container.decodeIfPresent(Bool.self, forKey: .hidden)
        rateInfo = try? container.decodeIfPresent(RawRateInfo.self, forKey: .rateInfo)
        startingLocation = try? container.decodeIfPresent(RawStartingLocation.self, forKey: .startingLocation)
    }
}

struct RawRateInfo: Decodable {
    let priceAmount: Double?
    let currency: String?
    let isSurge: Bool?
    let surgeMultiplier: String?

    enum CodingKeys: String, CodingKey {
        case priceAmount
        case currency
        case isSurge
        case surgeMultiplier
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        priceAmount = try? container.decodeFlexDoubleIfPresent(forKey: .priceAmount)
        currency = try? container.decodeIfPresent(String.self, forKey: .currency)
        isSurge = try? container.decodeIfPresent(Bool.self, forKey: .isSurge)
        surgeMultiplier = try? container.decodeIfPresent(String.self, forKey: .surgeMultiplier)
    }
}

struct RawStartingLocation: Decodable {
    let startingLocationName: String?
    let address: RawAddress?

    enum CodingKeys: String, CodingKey {
        case startingLocationName
        case address
    }

    var detailText: String? {
        if let name = startingLocationName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        guard let address else { return nil }
        let parts = [address.address1, address.city, address.state]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

struct RawAddress: Decodable {
    let address1: String?
    let city: String?
    let state: String?
}

struct FlexOffersEnvelope: Decodable {
    let offerList: [RawFlexOffer]
}

struct EligibleServiceAreasResponse: Decodable {
    let serviceAreaIds: [String]
}

struct ServiceAreaPoolResponse: Decodable {
    let serviceAreaPoolList: [ServiceAreaPoolItem]
}

struct ServiceAreaPoolItem: Decodable {
    let serviceAreaId: String
    let serviceAreaName: String
}

extension KeyedDecodingContainer {
    func decodeFlexDouble(forKey key: Key) throws -> Double {
        if let value = try? decode(Double.self, forKey: key) {
            return value
        }
        if let value = try? decode(Int.self, forKey: key) {
            return Double(value)
        }
        if let text = try? decode(String.self, forKey: key), let value = Double(text) {
            return value
        }
        throw DecodingError.typeMismatch(
            Double.self,
            DecodingError.Context(codingPath: codingPath + [key], debugDescription: "Expected a number or numeric string")
        )
    }

    func decodeFlexDoubleIfPresent(forKey key: Key) throws -> Double? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        return try decodeFlexDouble(forKey: key)
    }
}
