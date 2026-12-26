//
//  ScannerConsoleView.swift
//  Flexbot
//

import SwiftUI

struct ScannerConsoleView: View {
    @Environment(FlexbotModel.self) private var model
    let onOpenSettings: () -> Void
    let onOpenFilters: () -> Void

    private var hasSecured: Bool {
        model.hasSecuredCurrentHunt
    }

    private var needsSettingsAction: Bool {
        if model.captchaPhase.isPaused && !model.demoMode {
            return true
        }
        guard let scanError = model.scanError else { return false }
        return !model.demoMode && (
            !model.isConnected
            || scanError.localizedCaseInsensitiveContains("settings")
            || scanError.localizedCaseInsensitiveContains("session")
            || scanError.localizedCaseInsensitiveContains("verification")
            || scanError.localizedCaseInsensitiveContains("captcha")
        )
    }

    private var statusTitle: String {
        model.workerStateTitle
    }

    private var statusSubtitle: String {
        if model.isCaptchaSolving {
            return "\(model.captchaPhase.detail) Flexbot will pick the hunt back up when verification finishes."
        }
        if model.isAccepting {
            return model.demoMode
                ? "Sending the simulated accept now."
                : "Sending the accept to Amazon Flex now."
        }
        if model.isScanning {
            if let detail = model.localSchedulePauseDetail {
                return detail
            }
            return "\(model.modeTitle) · Checking every \(Int(model.scanInterval)) seconds."
        }
        if model.isHuntingPaused {
            return "Flexbot is paused. Resume whenever you're ready."
        }
        if hasSecured {
            return "Your latest block is locked in. Start a fresh hunt whenever you're ready."
        }
        if model.captchaPhase.isPaused {
            if model.scanError == nil {
                return model.captchaPhase.detail
            }
            return "Verification needs attention. Open Settings to retry."
        }
        if !model.demoMode && !model.isConnected {
            return "Connect Amazon Flex to hunt live blocks, or switch on Demo Mode in Settings."
        }
        return "Flexbot watches for blocks that fit your filters — and accepts the first match for you."
    }

    private var actionTitle: String {
        if !model.demoMode && !model.isConnected {
            return "Connect Amazon Flex"
        }
        if model.isCaptchaSolving {
            return model.isScanning ? "Stop hunting" : "Solving…"
        }
        if model.isAccepting {
            return "Securing block…"
        }
        if model.isScanning {
            return "Stop hunting"
        }
        if model.isHuntingPaused {
            return "Resume hunting"
        }
        if hasSecured {
            return "Hunt again"
        }
        if model.captchaPhase.isPaused {
            return "Retry hunting"
        }
        return "Start hunting"
    }

    private var actionSystemImage: String {
        if !model.demoMode && !model.isConnected {
            return "person.badge.key.fill"
        }
        if model.isAccepting && !model.isCaptchaSolving {
            return "lock.fill"
        }
        if model.isCaptchaSolving {
            return model.isScanning ? "stop.fill" : "hourglass"
        }
        if model.isScanning {
            return "stop.fill"
        }
        if model.isHuntingPaused {
            return "play.fill"
        }
        if hasSecured || model.captchaPhase.isPaused {
            return "arrow.clockwise"
        }
        return "play.fill"
    }

    private var scannerStatusText: String {
        model.workerStateLabel
    }

    private var scannerStatusIcon: String {
        if model.isCaptchaSolving { return "checkmark.shield.fill" }
        if model.isAccepting { return "lock.fill" }
        if model.isScanning {
            if model.localSchedulePauseLabel == "Snoozed" { return "moon.zzz.fill" }
            if model.localSchedulePauseTitle != nil { return "calendar.badge.clock" }
            return "dot.radiowaves.left.and.right"
        }
        if model.isHuntingPaused { return "pause.fill" }
        if hasSecured { return "checkmark.seal.fill" }
        if model.captchaPhase.isPaused { return "exclamationmark.triangle.fill" }
        return "pause.fill"
    }

    private var scannerStatusTint: Color {
        if hasSecured { return FlexbotTheme.mint }
        if model.isCaptchaSolving { return FlexbotTheme.amber }
        if model.captchaPhase.isPaused { return FlexbotTheme.coral }
        if model.isScanning || model.isAccepting || model.isHuntingPaused { return FlexbotTheme.amber }
        return FlexbotTheme.mutedInk
    }

    private var modeTint: Color {
        if model.demoMode { return FlexbotTheme.amber }
        return model.isConnected ? FlexbotTheme.mint : FlexbotTheme.coral
    }

    private var warehouseSummary: String {
        model.warehouseSelectionSummary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                StatusPill(text: model.modeTitle, systemImage: model.modeSystemImage, tint: modeTint)
                Spacer(minLength: 8)
                StatusPill(
                    text: scannerStatusText,
                    systemImage: scannerStatusIcon,
                    tint: scannerStatusTint,
                    filled: model.isScanning || model.isCaptchaSolving
                )
            }

            VStack(alignment: .leading, spacing: 7) {
                Text(statusTitle)
                    .font(.flexDisplay(30))
                    .foregroundStyle(FlexbotTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(statusSubtitle)
                    .font(.flexBody(14))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            RadarScopeView(
                isScanning: model.isScanning && model.localSchedulePauseTitle == nil,
                isAccepting: model.isAccepting,
                hasSecured: hasSecured,
                lastScanAt: model.lastScanAt,
                nextScanAt: model.nextScanAt,
                accent: FlexbotTheme.amber
            )
            .frame(maxWidth: .infinity)

            Button(action: primaryAction) {
                HStack(spacing: 9) {
                    if model.isAccepting && !model.isCaptchaSolving {
                        ProgressView()
                            .controlSize(.small)
                            .tint(FlexbotTheme.ink)
                    } else {
                        Image(systemName: actionSystemImage)
                    }
                    Text(actionTitle)
                }
            }
            .buttonStyle(ScannerActionButtonStyle(isScanning: model.isScanning, isSecured: hasSecured))
            .disabled(
                (model.isAccepting && !model.isCaptchaSolving)
                || (model.isCaptchaSolving && !model.isScanning)
            )
            .accessibilityHint(model.isScanning ? "Stops watching for blocks." : "Starts watching for blocks that match your filters.")

            HStack(spacing: 10) {
                SnoozeMenuButton()
                Spacer(minLength: 8)
                if let snoozeText = model.snoozeUntilText {
                    Text("Snoozed until \(snoozeText)")
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                        .monospacedDigit()
                }
            }

            if let scanError = model.scanError {
                errorBanner(scanError)
            }

            metricsRow

            Divider()
                .overlay(FlexbotTheme.hairline)

            Button(action: onOpenFilters) {
                HStack(spacing: 12) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hunting \(model.filters.minPayText)+ · \(model.filters.durationText)+ blocks")
                            .font(.flexBody(13, weight: .semibold))
                            .foregroundStyle(FlexbotTheme.ink)
                        Text("\(model.filters.timeWindowText) · \(warehouseSummary)")
                            .font(.flexBody(12))
                            .foregroundStyle(FlexbotTheme.mutedInk)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Text("Edit")
                        .font(.flexBody(13, weight: .bold))
                        .foregroundStyle(FlexbotTheme.amber)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(FlexbotTheme.amber)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit filters. \(model.filters.minPayText) minimum pay, \(model.filters.durationText) minimum length, \(model.filters.timeWindowText), \(warehouseSummary).")
        }
        .padding(20)
        .flexPanel()
    }

    private func primaryAction() {
        if !model.demoMode && !model.isConnected {
            onOpenSettings()
        } else if model.isHuntingPaused {
            model.resumeScanning()
        } else {
            model.toggleScanning()
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FlexbotTheme.coral)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)

                if needsSettingsAction {
                    Button("Open Settings", action: onOpenSettings)
                        .font(.flexBody(13, weight: .bold))
                        .foregroundStyle(FlexbotTheme.coral)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(FlexbotTheme.coral.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(FlexbotTheme.coral.opacity(0.25), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private var metricsRow: some View {
        HStack(spacing: 0) {
            MetricCell(value: model.scansCompleted, label: "Scans")
            metricDivider
            MetricCell(value: model.offersSeen, label: "Offers seen")
            metricDivider
            MetricCell(value: model.blocksSecured, label: "Secured")
        }
        .accessibilityElement(children: .contain)
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(FlexbotTheme.hairline)
            .frame(width: 1, height: 34)
            .padding(.horizontal, 6)
    }
}

private struct MetricCell: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(.flexDisplay(26, weight: .bold))
                .foregroundStyle(FlexbotTheme.ink)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.flexBody(11, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

private struct ScannerActionButtonStyle: ButtonStyle {
    let isScanning: Bool
    let isSecured: Bool

    func makeBody(configuration: Configuration) -> some View {
        let fill = scannerFill
        let foreground = scannerForeground

        configuration.label
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
            .foregroundStyle(foreground)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                if !isScanning && !isSecured {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(FlexbotTheme.amber.opacity(0.3), lineWidth: 1)
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(FlexbotTheme.hairlineStrong, lineWidth: 1)
                }
            }
            .opacity(configuration.isPressed ? 0.84 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }

    private var scannerFill: Color {
        if isScanning { return FlexbotTheme.surfaceRaised }
        if isSecured { return FlexbotTheme.mint }
        return FlexbotTheme.amber
    }

    private var scannerForeground: Color {
        if isScanning { return FlexbotTheme.ink }
        return FlexbotTheme.canvas
    }
}
