//
//  ActivityCSVExporter.swift
//  Flexbot
//

import Foundation

enum ActivityCSVExporter {
    static let header = "timestamp,outcome,pay,duration,warehouse,source,reason"

    static func csv(records: [ActivityRecord]) -> String {
        var lines: [String] = [header]
        for record in records {
            let fields: [String] = [
                record.timestamp.ISO8601Format(),
                record.outcome.activityLabel,
                String(
                    format: "%.2f",
                    locale: Locale(identifier: "en_US_POSIX"),
                    record.offer.pay
                ),
                FlexFormatters.duration(minutes: record.offer.durationMinutes),
                record.offer.warehouseName,
                record.offer.source.label,
                record.reason
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func write(records: [ActivityRecord]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlexbotExports", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let url = directory.appendingPathComponent("flexbot-activity-\(stamp).csv")
        let data = Data(csv(records: records).utf8)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func escape(_ value: String) -> String {
        let needsQuotes = value.contains(",")
            || value.contains("\"")
            || value.contains("\n")
            || value.contains("\r")
        guard needsQuotes else { return value }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}
