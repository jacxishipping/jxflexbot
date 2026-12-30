//
//  WarehouseMapView.swift
//  Flexbot
//

import SwiftUI
import MapKit
import CoreLocation

struct WarehouseMapView: View {
    @Environment(FlexbotModel.self) private var model

    let period: InsightsPeriod

    @State private var mode: MapMode = .warehouses
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var warehousePins: [MapWarehousePin] = []
    @State private var blockPins: [MapBlockPin] = []
    @State private var isLoadingLocations = true
    @State private var selectedWarehouseID: String?
    @State private var isWarehouseSheetExpanded = false
    @State private var selectedRecord: ActivityRecord?

    private enum MapMode: String, CaseIterable, Identifiable {
        case warehouses
        case blocks

        var id: String { rawValue }
        var title: String {
            switch self {
            case .warehouses: "Warehouses"
            case .blocks: "Accepted blocks"
            }
        }
        var systemImage: String {
            switch self {
            case .warehouses: "building.2.fill"
            case .blocks: "checkmark.seal.fill"
            }
        }
    }

    private var selectedWarehouse: MapWarehousePin? {
        guard let selectedWarehouseID else { return nil }
        return warehousePins.first(where: { $0.id == selectedWarehouseID })
    }

    private var pinItems: [MapPinItem] {
        switch mode {
        case .warehouses:
            return warehousePins.map { MapPinItem.warehouse($0) }
        case .blocks:
            return blockPins.map { MapPinItem.block($0) }
        }
    }

    private var maxWarehouseEarnings: Double {
        max(warehousePins.map(\.estimatedEarnings).max() ?? 0, 1)
    }

    var body: some View {
        ZStack {
            if isLoadingLocations {
                FlexbotBackground()
                loadingState
            } else if warehousePins.isEmpty && blockPins.isEmpty {
                FlexbotBackground()
                emptyState
            } else {
                mapContent
            }
        }
        .navigationTitle("Warehouse map")
        .toolbarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
        .task {
            await loadMapLocations()
        }
        .sheet(item: $selectedRecord) { record in
            ActivityDetailView(record: record)
        }
    }

    private var mapContent: some View {
        ZStack(alignment: .bottom) {
            Map(position: $cameraPosition) {
                ForEach(pinItems) { item in
                    Annotation(item.title, coordinate: item.coordinate, anchor: .center) {
                        pinView(for: item)
                    }
                }
            }
            .mapStyle(
                .standard(
                    elevation: .flat,
                    emphasis: .muted,
                    pointsOfInterest: .excludingAll
                )
            )
            .ignoresSafeArea(edges: .bottom)

            VStack(spacing: 10) {
                mapModeToggle
                    .padding(.top, 10)

                if mode == .blocks && blockPins.isEmpty {
                    Text("No accepted block locations in this period.")
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            FlexbotTheme.surface.opacity(0.94),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule().strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
                        }
                }

                Spacer(minLength: 0)

                if let selectedWarehouse {
                    warehouseBottomSheet(selectedWarehouse)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .animation(.snappy(duration: 0.25), value: selectedWarehouseID)
        .animation(.snappy(duration: 0.25), value: mode)
    }

    @ViewBuilder
    private func pinView(for item: MapPinItem) -> some View {
        switch item {
        case .warehouse(let pin):
            let ratio = min(max(pin.estimatedEarnings / maxWarehouseEarnings, 0), 1)
            let isSelected = pin.id == selectedWarehouseID
            let baseSize: CGFloat = 30 + CGFloat(ratio) * 18
            let size = isSelected ? baseSize + 6 : baseSize
            Button {
                selectWarehouse(pin)
            } label: {
                ZStack {
                    Circle()
                        .fill(FlexbotTheme.amber)
                        .frame(width: size, height: size)
                        .shadow(
                            color: FlexbotTheme.amber.opacity(isSelected ? 0.65 : 0.38),
                            radius: isSelected ? 8 : 4
                        )
                    Image(systemName: "building.2.fill")
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(FlexbotTheme.canvas)
                }
                .overlay {
                    Circle()
                        .strokeBorder(
                            isSelected ? FlexbotTheme.ink : FlexbotTheme.canvas.opacity(0.2),
                            lineWidth: isSelected ? 2.5 : 1
                        )
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                "\(pin.name), \(FlexFormatters.money(pin.estimatedEarnings)) estimated earnings"
            )
            .accessibilityHint("Opens warehouse details on the map.")

        case .block(let pin):
            Button {
                selectedRecord = pin.record
            } label: {
                ZStack {
                    Circle()
                        .fill(FlexbotTheme.mint)
                        .frame(width: 26, height: 26)
                        .shadow(color: FlexbotTheme.mint.opacity(0.5), radius: 5)
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(FlexbotTheme.canvas)
                }
                .overlay {
                    Circle()
                        .strokeBorder(FlexbotTheme.canvas.opacity(0.24), lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                "\(pin.record.offer.payText) accepted block at \(pin.record.offer.warehouseName)"
            )
            .accessibilityHint("Opens block details.")
        }
    }

    private var mapModeToggle: some View {
        HStack(spacing: 4) {
            ForEach(MapMode.allCases) { option in
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        mode = option
                        selectedWarehouseID = nil
                        isWarehouseSheetExpanded = false
                    }
                } label: {
                    Label(option.title, systemImage: option.systemImage)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(
                            mode == option ? FlexbotTheme.canvas : FlexbotTheme.ink
                        )
                        .background(
                            mode == option
                                ? (option == .warehouses ? FlexbotTheme.amber : FlexbotTheme.mint)
                                : Color.clear,
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mode == option ? .isSelected : [])
            }
        }
        .padding(4)
        .background(
            FlexbotTheme.surface.opacity(0.94),
            in: Capsule()
        )
        .overlay {
            Capsule().strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
    }

    private func warehouseBottomSheet(_ pin: MapWarehousePin) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    isWarehouseSheetExpanded.toggle()
                }
            } label: {
                Capsule()
                    .fill(FlexbotTheme.faintInk.opacity(0.45))
                    .frame(width: 40, height: 5)
                    .padding(.top, 9)
                    .padding(.bottom, 11)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isWarehouseSheetExpanded ? "Collapse warehouse details" : "Expand warehouse details")
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onEnded { value in
                        withAnimation(.snappy(duration: 0.25)) {
                            if value.translation.height < -18 {
                                isWarehouseSheetExpanded = true
                            } else if value.translation.height > 18 {
                                isWarehouseSheetExpanded = false
                            }
                        }
                    }
            )

            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(FlexbotTheme.amber.opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: "building.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(pin.name)
                        .font(.flexTitle(16, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Warehouse performance · \(period.title)")
                        .font(.flexBody(11, weight: .medium))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                }

                Spacer(minLength: 6)

                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        selectedWarehouseID = nil
                        isWarehouseSheetExpanded = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .frame(width: 28, height: 28)
                        .background(FlexbotTheme.surfaceRaised, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close warehouse details")
            }
            .padding(.horizontal, 16)

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(FlexFormatters.money(pin.estimatedEarnings))
                        .font(.flexDisplay(25, weight: .bold))
                        .foregroundStyle(
                            pin.estimatedEarnings > 0 ? FlexbotTheme.mint : FlexbotTheme.ink
                        )
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("Estimated earnings")
                        .font(.flexBody(10, weight: .medium))
                        .foregroundStyle(FlexbotTheme.faintInk)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(
                        pin.averageHourlyRate > 0
                            ? "\(FlexFormatters.money(pin.averageHourlyRate))/hr"
                            : "—"
                    )
                    .font(.flexDisplay(20, weight: .bold))
                    .foregroundStyle(FlexbotTheme.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Text("Avg hourly rate")
                        .font(.flexBody(10, weight: .medium))
                        .foregroundStyle(FlexbotTheme.faintInk)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    isWarehouseSheetExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text("Recent blocks")
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("\(pin.recentBlocks.count)")
                        .font(.flexBody(11, weight: .bold))
                        .foregroundStyle(FlexbotTheme.amber)
                    Spacer(minLength: 8)
                    Text(isWarehouseSheetExpanded ? "Hide" : "Show")
                        .font(.flexBody(11, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                    Image(systemName: isWarehouseSheetExpanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(FlexbotTheme.amber)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isWarehouseSheetExpanded {
                Divider()
                    .overlay(FlexbotTheme.hairline)
                    .padding(.horizontal, 16)

                if pin.recentBlocks.isEmpty {
                    Text("No recent blocks for this warehouse in this period.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(pin.recentBlocks) { record in
                                Button {
                                    selectedRecord = record
                                } label: {
                                    WarehouseMapBlockRow(record: record)
                                }
                                .buttonStyle(.plain)

                                if record.id != pin.recentBlocks.last?.id {
                                    Divider()
                                        .overlay(FlexbotTheme.hairline)
                                        .padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 260)
                    .padding(.bottom, 8)
                }
            } else {
                Spacer(minLength: 6)
            }
        }
        .padding(.bottom, 6)
        .background(
            FlexbotTheme.surface.opacity(0.98),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(FlexbotTheme.hairlineStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(FlexbotTheme.amber)
            Text("Finding warehouse locations…")
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)
            Text("Flexbot is matching your warehouses and accepted blocks to the map.")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 280)
        }
        .padding(.horizontal, 28)
        .accessibilityElement(children: .combine)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(FlexbotTheme.amber.opacity(0.12))
                    .frame(width: 74, height: 74)
                Image(systemName: "map")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.amber)
            }

            Text("No map locations yet")
                .font(.flexDisplay(25))
                .foregroundStyle(FlexbotTheme.ink)
                .multilineTextAlignment(.center)

            Text("Flexbot couldn't find map locations for your warehouses or accepted blocks. Load warehouses while connected to Amazon Flex, then try again.")
                .font(.flexBody(14))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 320)

            Button {
                Task { await loadMapLocations() }
            } label: {
                Label("Try again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(FlexSecondaryButtonStyle(tint: FlexbotTheme.ink))
            .frame(maxWidth: 220)
            .accessibilityHint("Retries finding map locations.")
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func selectWarehouse(_ pin: MapWarehousePin) {
        withAnimation(.snappy(duration: 0.25)) {
            selectedWarehouseID = pin.id
            isWarehouseSheetExpanded = false
        }
    }

    private func loadMapLocations() async {
        isLoadingLocations = true
        selectedWarehouseID = nil
        isWarehouseSheetExpanded = false

        let insights = WarehouseInsightsCalculator.insights(
            records: model.activityRecords,
            period: period
        )
        let insightByID = Dictionary(uniqueKeysWithValues: insights.map { ($0.warehouseId, $0) })

        var candidates: [(id: String, name: String)] = []
        var seenWarehouseIDs = Set<String>()
        for warehouse in model.warehouses {
            if seenWarehouseIDs.insert(warehouse.id).inserted {
                candidates.append((warehouse.id, warehouse.name))
            }
        }
        for insight in insights {
            if seenWarehouseIDs.insert(insight.warehouseId).inserted {
                candidates.append((insight.warehouseId, insight.warehouseName))
            }
        }

        let resolver = MapLocationResolver()
        var resolvedWarehouses: [MapWarehousePin] = []
        var coordinateByWarehouse: [String: CLLocationCoordinate2D] = [:]

        for candidate in candidates {
            let recentBlocks = WarehouseInsightsCalculator.recentBlocks(
                warehouseId: candidate.id,
                records: model.activityRecords,
                period: period
            )
            let locationDetail = model.activityRecords
                .first(where: { record in
                    record.offer.warehouseId == candidate.id
                        && !((record.offer.locationDetail ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                })?
                .offer.locationDetail?
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let queries = [locationDetail, candidate.name].compactMap { value -> String? in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            var coordinate: CLLocationCoordinate2D?
            for query in queries {
                if let resolved = await resolver.coordinate(for: query) {
                    coordinate = resolved
                    break
                }
            }

            guard let coordinate else { continue }
            coordinateByWarehouse[candidate.id] = coordinate
            let insight = insightByID[candidate.id]
            resolvedWarehouses.append(
                MapWarehousePin(
                    id: candidate.id,
                    name: candidate.name,
                    coordinate: coordinate,
                    estimatedEarnings: insight?.estimatedEarnings ?? 0,
                    averageHourlyRate: insight?.averageHourlyRate ?? 0,
                    recentBlocks: recentBlocks
                )
            )
        }

        let interval = period.interval()
        let acceptedRecords = LogbookCalculator.acceptedBlocks(
            activityRecords: model.activityRecords,
            acceptedBlocks: model.acceptedBlocks
        )
        .filter { block in
            block.acceptedAt >= interval.start && block.acceptedAt < interval.end
        }

        var resolvedBlocks: [MapBlockPin] = []
        for block in acceptedRecords {
            let detail = block.offer.locationDetail?.trimmingCharacters(in: .whitespacesAndNewlines)
            var coordinate: CLLocationCoordinate2D?
            if let detail, !detail.isEmpty {
                coordinate = await resolver.coordinate(for: detail)
            }
            if coordinate == nil {
                coordinate = coordinateByWarehouse[block.offer.warehouseId]
            }
            if coordinate == nil {
                coordinate = await resolver.coordinate(for: block.offer.warehouseName)
            }
            guard let coordinate else { continue }

            let record = model.activityRecords.first(where: { record in
                record.outcome == .accepted && record.offer.offerId == block.offer.offerId
            }) ?? ActivityRecord(
                id: ActivityRecord.deviceID(offerId: block.offer.offerId),
                offer: block.offer,
                outcome: .accepted,
                reason: "Accepted automatically",
                timestamp: block.acceptedAt
            )
            resolvedBlocks.append(
                MapBlockPin(
                    id: block.offer.offerId,
                    coordinate: coordinate,
                    record: record
                )
            )
        }

        warehousePins = resolvedWarehouses
        blockPins = resolvedBlocks
        if warehousePins.isEmpty && !blockPins.isEmpty {
            mode = .blocks
        } else if mode == .blocks && resolvedBlocks.isEmpty && !resolvedWarehouses.isEmpty {
            mode = .warehouses
        }

        let coordinates = resolvedWarehouses.map(\.coordinate) + resolvedBlocks.map(\.coordinate)
        cameraPosition = .region(Self.mapRegion(for: coordinates))
        isLoadingLocations = false
    }

    private static func mapRegion(for coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 39.8, longitude: -98.5),
                span: MKCoordinateSpan(latitudeDelta: 40, longitudeDelta: 40)
            )
        }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for coordinate in coordinates {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let latDelta = max((maxLat - minLat) * 1.45, 0.05)
        let lonDelta = max((maxLon - minLon) * 1.45, 0.05)
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }
}

private struct MapWarehousePin: Identifiable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    let estimatedEarnings: Double
    let averageHourlyRate: Double
    let recentBlocks: [ActivityRecord]
}

private struct MapBlockPin: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let record: ActivityRecord
}

private enum MapPinItem: Identifiable {
    case warehouse(MapWarehousePin)
    case block(MapBlockPin)

    var id: String {
        switch self {
        case .warehouse(let pin): "warehouse-\(pin.id)"
        case .block(let pin): "block-\(pin.id)"
        }
    }

    var coordinate: CLLocationCoordinate2D {
        switch self {
        case .warehouse(let pin): pin.coordinate
        case .block(let pin): pin.coordinate
        }
    }

    var title: String {
        switch self {
        case .warehouse(let pin): pin.name
        case .block(let pin): pin.record.offer.warehouseName
        }
    }
}

@MainActor
private final class MapLocationResolver {
    private var cache: [String: CLLocationCoordinate2D] = [:]
    private var failedQueries = Set<String>()

    func coordinate(for rawQuery: String) async -> CLLocationCoordinate2D? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        let key = query.lowercased()
        if let cached = cache[key] { return cached }
        if failedQueries.contains(key) { return nil }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let search = MKLocalSearch(request: request)
        let coordinate: CLLocationCoordinate2D? = await withCheckedContinuation { continuation in
            search.start { response, _ in
                continuation.resume(returning: response?.mapItems.first?.placemark.coordinate)
            }
        }
        if let coordinate {
            cache[key] = coordinate
        } else {
            failedQueries.insert(key)
        }
        return coordinate
    }
}

private struct WarehouseMapBlockRow: View {
    let record: ActivityRecord

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FlexbotTheme.mint)
                .frame(width: 20)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(record.offer.payText)
                        .font(.flexBody(14, weight: .bold))
                        .foregroundStyle(FlexbotTheme.ink)
                        .monospacedDigit()
                    Text(FlexFormatters.duration(minutes: record.offer.durationMinutes))
                        .font(.flexBody(11, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                    Spacer(minLength: 6)
                    Text(record.timestamp.formatted(date: .abbreviated, time: .shortened))
                        .font(.flexBody(10))
                        .foregroundStyle(FlexbotTheme.faintInk)
                }

                Text(record.offer.warehouseName)
                    .font(.flexBody(11))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .lineLimit(1)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(FlexbotTheme.faintInk)
                .padding(.top, 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(record.offer.payText) accepted block at \(record.offer.warehouseName), \(record.timestamp.formatted(date: .abbreviated, time: .shortened))."
        )
        .accessibilityHint("Opens block details.")
    }
}

#Preview {
    NavigationStack {
        WarehouseMapView(period: .thisWeek)
            .environment(FlexbotModel.preview())
    }
}
