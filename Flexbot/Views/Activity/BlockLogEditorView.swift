//
//  BlockLogEditorView.swift
//  Flexbot
//

import SwiftUI

struct BlockLogEditorView: View {
    @Environment(FlexbotModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let offer: BlockOffer

    @State private var milesText = ""
    @State private var expensesText = ""
    @State private var errorMessage: String?
    @State private var didLoadDraft = false

    private var existingEntry: BlockLogEntry? {
        model.blockLogEntry(for: offer.offerId)
    }

    private var previewNetEarnings: Double {
        let expenses = parseAmount(expensesText) ?? 0
        return LogbookCalculator.netEarnings(
            for: offer,
            entry: BlockLogEntry(offerId: offer.offerId, miles: 0, expenses: expenses)
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(offer.warehouseName)
                                .font(.flexTitle(17, weight: .semibold))
                                .foregroundStyle(FlexbotTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(offer.payText) · \(FlexFormatters.duration(minutes: offer.durationMinutes)) · \(offer.fullDateText)")
                                .font(.flexBody(12))
                                .foregroundStyle(FlexbotTheme.mutedInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        FilterPanel {
                            fieldBlock(
                                label: "Miles driven",
                                prefix: nil,
                                suffix: "mi",
                                placeholder: "0",
                                text: $milesText,
                                accessibilityLabel: "Miles driven"
                            )

                            Divider()
                                .overlay(FlexbotTheme.hairline)

                            fieldBlock(
                                label: "Expenses",
                                prefix: "$",
                                suffix: nil,
                                placeholder: "0",
                                text: $expensesText,
                                accessibilityLabel: "Expenses"
                            )

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.flexBody(12, weight: .medium))
                                    .foregroundStyle(FlexbotTheme.coral)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text("Estimated net earnings")
                                    .font(.flexBody(11, weight: .semibold))
                                    .foregroundStyle(FlexbotTheme.mutedInk)
                                Text(FlexFormatters.money(previewNetEarnings))
                                    .font(.flexDisplay(26, weight: .bold))
                                    .foregroundStyle(
                                        previewNetEarnings >= 0 ? FlexbotTheme.mint : FlexbotTheme.coral
                                    )
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Text("Block pay \(offer.payText) minus logged expenses. Mileage is tracked for your records.")
                                    .font(.flexBody(11))
                                    .foregroundStyle(FlexbotTheme.faintInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(
                                FlexbotTheme.surfaceSoft,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
                            }
                        }

                        if existingEntry != nil {
                            Button(role: .destructive) {
                                model.clearBlockLogEntry(offerId: offer.offerId)
                                dismiss()
                            } label: {
                                Label("Clear entry", systemImage: "trash")
                            }
                            .buttonStyle(FlexSecondaryButtonStyle(tint: FlexbotTheme.coral))
                            .accessibilityHint("Removes the mileage and expenses logged for this block.")
                        }
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, FlexbotTheme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Mileage & expenses")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .font(.flexBody(15, weight: .semibold))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        save()
                    }
                    .font(.flexBody(15, weight: .bold))
                    .foregroundStyle(FlexbotTheme.amber)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            guard !didLoadDraft else { return }
            didLoadDraft = true
            if let entry = existingEntry {
                milesText = inputText(entry.miles)
                expensesText = inputText(entry.expenses)
            }
        }
    }

    private func fieldBlock(
        label: String,
        prefix: String?,
        suffix: String?,
        placeholder: String,
        text: Binding<String>,
        accessibilityLabel: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.flexBody(12, weight: .semibold))
                .foregroundStyle(FlexbotTheme.mutedInk)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let prefix {
                    Text(prefix)
                        .font(.flexDisplay(22, weight: .bold))
                        .foregroundStyle(FlexbotTheme.amber)
                }

                TextField(placeholder, text: text)
                    .font(.flexDisplay(22, weight: .bold))
                    .foregroundStyle(FlexbotTheme.ink)
                    .tint(FlexbotTheme.amber)
                    .keyboardType(.decimalPad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(accessibilityLabel)

                if let suffix {
                    Text(suffix)
                        .font(.flexBody(13, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                FlexbotTheme.surfaceRaised,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
            }
        }
    }

    private func save() {
        guard let miles = parseAmount(milesText) else {
            errorMessage = "Enter miles as a number 0 or more."
            return
        }
        guard let expenses = parseAmount(expensesText) else {
            errorMessage = "Enter expenses as a number 0 or more."
            return
        }
        errorMessage = nil
        model.saveBlockLogEntry(offerId: offer.offerId, miles: miles, expenses: expenses)
        dismiss()
    }

    private func parseAmount(_ raw: String) -> Double? {
        let cleaned = raw
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .filter { !$0.isWhitespace }
        guard !cleaned.isEmpty else { return 0 }
        guard let value = Double(cleaned), value.isFinite, value >= 0 else {
            return nil
        }
        return value
    }

    private func inputText(_ value: Double) -> String {
        guard value > 0 else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
