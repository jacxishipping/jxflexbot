//
//  WeeklyGoalEditorView.swift
//  Flexbot
//

import SwiftUI

struct WeeklyGoalEditorView: View {
    @Environment(FlexbotModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var amountText = ""
    @State private var didLoadDraft = false
    @State private var errorMessage: String?

    private var isEditing: Bool {
        model.weeklyEarningsGoal != nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Set a target for estimated earnings this week. Flexbot tracks accepted blocks and shows how close you are in the This week summary.")
                            .font(.flexBody(14))
                            .foregroundStyle(FlexbotTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)

                        FilterPanel {
                            Text("Weekly goal")
                                .font(.flexTitle(16, weight: .semibold))
                                .foregroundStyle(FlexbotTheme.ink)

                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("$")
                                    .font(.flexDisplay(28, weight: .bold))
                                    .foregroundStyle(FlexbotTheme.amber)

                                TextField("500", text: $amountText)
                                    .font(.flexDisplay(28, weight: .bold))
                                    .foregroundStyle(FlexbotTheme.ink)
                                    .tint(FlexbotTheme.amber)
                                    .keyboardType(.decimalPad)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .accessibilityLabel("Weekly earnings goal amount")
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(
                                FlexbotTheme.surfaceRaised,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
                            }

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.flexBody(12, weight: .medium))
                                    .foregroundStyle(FlexbotTheme.coral)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Text("Flexbot compares this goal with the estimated earnings from blocks accepted this week, on this phone and on the cloud worker.")
                                .font(.flexBody(12))
                                .foregroundStyle(FlexbotTheme.faintInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if isEditing {
                            Button(role: .destructive) {
                                model.clearWeeklyEarningsGoal()
                                dismiss()
                            } label: {
                                Label("Clear weekly goal", systemImage: "trash")
                            }
                            .buttonStyle(FlexSecondaryButtonStyle(tint: FlexbotTheme.coral))
                            .accessibilityHint("Removes the weekly earnings goal from the Activity summary.")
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
            .navigationTitle(isEditing ? "Edit weekly goal" : "Set weekly goal")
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
        .onAppear {
            if !didLoadDraft {
                amountText = initialAmountText
                didLoadDraft = true
            }
        }
    }

    private var initialAmountText: String {
        guard let goal = model.weeklyEarningsGoal else { return "" }
        if goal.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", goal)
        }
        return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), goal)
    }

    private func save() {
        guard let amount = parseAmount(amountText) else {
            errorMessage = "Enter an amount above $0."
            return
        }
        errorMessage = nil
        model.setWeeklyEarningsGoal(amount)
        dismiss()
    }

    private func parseAmount(_ raw: String) -> Double? {
        let cleaned = raw
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .filter { !$0.isWhitespace }
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite, value > 0 else {
            return nil
        }
        return value
    }
}
