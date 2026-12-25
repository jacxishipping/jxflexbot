//
//  WarehouseFilterPanel.swift
//  Flexbot
//

import SwiftUI

struct WarehouseFilterPanel: View {
    @Environment(FlexbotModel.self) private var model
    let onOpenSettings: () -> Void

    var body: some View {
        FilterPanel {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Warehouses")
                        .font(.flexTitle(16, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text(summary)
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                }

                Spacer(minLength: 8)

                if !model.warehouses.isEmpty && selectedCount < model.warehouses.count {
                    Button("Select all") {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.selectAllWarehouses()
                        }
                    }
                    .font(.flexBody(13, weight: .bold))
                    .foregroundStyle(FlexbotTheme.amber)
                    .buttonStyle(.plain)
                }
            }

            Text(sourceCaption)
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)

            if model.isRefreshingWarehouses && !model.demoMode {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(FlexbotTheme.amber)
                    Text("Refreshing warehouses…")
                        .font(.flexBody(13))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                }
            }

            if let error = model.warehouseLoadError, !model.demoMode {
                warehouseError(error)
            }

            if model.warehouses.isEmpty {
                emptyState
            } else {
                warehouseList
            }
        }
    }

    private var selectedCount: Int {
        model.activeWarehouses.count
    }

    private var summary: String {
        let total = model.warehouses.count
        if total == 0 {
            return "None loaded"
        }
        if selectedCount >= total {
            return "All \(total) eligible"
        }
        return "\(selectedCount) of \(total) selected"
    }

    private var sourceCaption: String {
        if model.demoMode {
            return "Sample warehouses used in Demo Mode."
        }
        if model.isConnected {
            return "Your eligible locations from Amazon Flex."
        }
        return "Connect Amazon Flex to load your eligible locations."
    }

    @ViewBuilder
    private var warehouseList: some View {
        VStack(spacing: 0) {
            ForEach(model.warehouses) { warehouse in
                let isSelected = model.filters.warehouseIDs.contains(warehouse.id)

                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.toggleWarehouse(warehouse.id)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(isSelected ? FlexbotTheme.amber : FlexbotTheme.faintInk)

                        Text(warehouse.name)
                            .font(.flexBody(15, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? FlexbotTheme.ink : FlexbotTheme.mutedInk)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 8)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(warehouse.name)
                .accessibilityValue(isSelected ? "Selected" : "Not selected")
                .accessibilityHint(
                    isSelected && selectedCount == 1
                        ? "At least one warehouse stays selected."
                        : "Double tap to toggle this warehouse."
                )

                if warehouse.id != model.warehouses.last?.id {
                    Divider()
                        .overlay(FlexbotTheme.hairline)
                }
            }
        }

        if !model.warehouses.isEmpty {
            Text("At least one warehouse is always selected.")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.demoMode && !model.isConnected {
                Text("Connect Amazon Flex to load your eligible warehouses.")
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Open Settings", action: onOpenSettings)
                    .buttonStyle(FlexChipButtonStyle())
            } else if !model.demoMode && model.isConnected && !model.isRefreshingWarehouses && model.warehouseLoadError == nil {
                Text("No eligible warehouses were returned for this account.")
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Refresh warehouses") {
                    Task { await model.refreshWarehouses() }
                }
                .buttonStyle(FlexChipButtonStyle())
            }
        }
    }

    private func warehouseError(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(message)
                .font(.flexBody(13))
                .foregroundStyle(FlexbotTheme.coral)
                .fixedSize(horizontal: false, vertical: true)

            Button("Try again") {
                Task { await model.refreshWarehouses() }
            }
            .buttonStyle(FlexChipButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(FlexbotTheme.coral.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(FlexbotTheme.coral.opacity(0.22), lineWidth: 1)
        }
    }
}
