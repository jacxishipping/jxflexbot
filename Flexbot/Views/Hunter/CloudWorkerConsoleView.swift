//
//  CloudWorkerConsoleView.swift
//  Flexbot
//

import SwiftUI

struct CloudWorkerConsoleView: View {
    @Environment(FlexbotModel.self) private var model
    let onOpenSettings: () -> Void
    let onOpenFilters: () -> Void

    private var status: CloudWorkerStatus? {
        model.cloudWorkerStatus
    }

    private var isOffline: Bool {
        model.isCloudWorkerOffline
    }

    private var hasSecured: Bool {
        !isOffline && status?.kind == .secured
    }

    private var statusTint: Color {
        if isOffline { return FlexbotTheme.coral }
        guard let status else { return FlexbotTheme.amber }
        if status.kind == .secured { return FlexbotTheme.mint }
        if status.kind == .sessionExpired || status.kind == .verificationRequired || status.kind == .error {
            return FlexbotTheme.coral
        }
        if status.isScanning { return FlexbotTheme.amber }
        if status.isPaused || status.kind == .reconnecting
            || status.kind == .scheduledPause || status.kind == .snoozed {
            return FlexbotTheme.amber
        }
        return FlexbotTheme.mutedInk
    }

    private var statusIcon: String {
        if isOffline { return "wifi.slash" }
        guard let status else { return "hourglass" }
        if status.isPaused {
            return status.kind == .secured ? "checkmark.seal.fill" : "pause.fill"
        }
        if status.isAccepting { return "lock.fill" }
        if status.isScanning { return "dot.radiowaves.left.and.right" }
        if status.kind == .reconnecting { return "arrow.triangle.2.circlepath" }
        if status.kind == .sessionExpired || status.kind == .verificationRequired || status.kind == .error {
            return "exclamationmark.triangle.fill"
        }
        if status.kind == .scheduledPause { return "calendar.badge.clock" }
        if status.kind == .snoozed { return "moon.zzz.fill" }
        return "pause.fill"
    }

    private var subtitle: String {
        if isOffline {
            return model.cloudWorkerOfflineMessage
        }
        guard let status else {
            return "Contacting your cloud worker…"
        }
        if let message = status.message, !message.isEmpty {
            return message
        }
        switch status.kind {
        case .hunting:
            let seconds = status.intervalSeconds ?? Int(model.scanInterval)
            return "Cloud worker · Checking every \(seconds) seconds while this phone is locked or Flexbot is closed."
        case .paused:
            return "Cloud worker is paused. Turn the switch on to keep hunting."
        case .secured:
            return "Your block is locked in. Turn the switch on to hunt again."
        case .reconnecting:
            return "Connection lost. The worker keeps retrying and resumes scanning on its own."
        case .sessionExpired, .verificationRequired:
            return "Reconnect Amazon Flex in Settings and the cloud worker picks the hunt back up."
        case .error:
            return "Check the cloud worker in Settings."
        case .idle:
            return "Waiting for the connected account and filters."
        case .scheduledPause:
            return "Outside your scanning window. The worker resumes automatically at the next window."
        case .snoozed:
            return "Snoozed. The worker resumes automatically."
        }
    }

    private var activeBinding: Binding<Bool> {
        Binding(
            get: {
                guard let status else { return false }
                return !status.isPaused
            },
            set: { isActive in
                Task { await model.setCloudWorkerPaused(!isActive) }
            }
        )
    }

    private var switchDisabled: Bool {
        status == nil || model.cloudWorkerIsBusy || isOffline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                StatusPill(text: "Cloud worker", systemImage: "cloud.fill", tint: FlexbotTheme.mint)
                Spacer(minLength: 8)
                StatusPill(
                    text: model.workerStateLabel,
                    systemImage: statusIcon,
                    tint: statusTint,
                    filled: status?.isScanning == true && !isOffline
                )
            }

            VStack(alignment: .leading, spacing: 7) {
                Text(model.workerStateTitle)
                    .font(.flexDisplay(30))
                    .foregroundStyle(FlexbotTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.flexBody(14))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            RadarScopeView(
                isScanning: (status?.isScanning ?? false) && !isOffline,
                isAccepting: (status?.isAccepting ?? false) && !isOffline,
                hasSecured: hasSecured,
                lastScanAt: status?.lastScanAt,
                nextScanAt: status?.nextScanAt,
                accent: FlexbotTheme.amber
            )
            .frame(maxWidth: .infinity)

            if isOffline {
                offlineBanner
            } else if let warning = attentionMessage {
                attentionBanner(warning)
            }

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    WorkerInfoPill(
                        systemImage: "waveform.path.ecg",
                        label: "Heartbeat",
                        value: model.cloudWorkerHeartbeatText,
                        tint: isOffline ? FlexbotTheme.coral : FlexbotTheme.mint
                    )
                    workerDivider
                    WorkerInfoPill(
                        systemImage: "clock",
                        label: "Last scan",
                        value: model.cloudWorkerLastScanText,
                        tint: FlexbotTheme.amber
                    )
                }
                .padding(.vertical, 12)

                dividerLine

                metricsRow
                    .padding(.vertical, 14)
            }
            .padding(.horizontal, 14)
            .background(
                FlexbotTheme.surfaceSoft,
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(switchTitle)
                        .font(.flexBody(15, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text(switchCaption)
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("Hunting active", isOn: activeBinding)
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                    .disabled(switchDisabled)
                    .accessibilityLabel("Pause or resume cloud worker")
                    .accessibilityHint("Turns cloud scanning off or on immediately.")
            }
            .padding(15)
            .background(FlexbotTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
            }

            Divider()
                .overlay(FlexbotTheme.hairline)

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
                        Text("\(model.filters.timeWindowText) · \(model.warehouseSelectionSummary)")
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
            .accessibilityLabel("Edit filters. \(model.filters.minPayText) minimum pay, \(model.filters.durationText) minimum length, \(model.filters.timeWindowText), \(model.warehouseSelectionSummary).")
        }
        .padding(20)
        .flexPanel()
    }

    private var switchTitle: String {
        guard let status else { return "Cloud worker hunting" }
        if status.isPaused {
            return status.kind == .secured ? "Block secured" : "Cloud worker paused"
        }
        switch status.kind {
        case .snoozed: return "Cloud worker snoozed"
        case .scheduledPause: return "Outside scan window"
        default: return "Cloud worker hunting"
        }
    }

    private var switchCaption: String {
        if isOffline {
            return "Waiting for the worker to come back online."
        }
        if status == nil {
            return "Contacting the cloud worker…"
        }
        if let message = status?.message, !message.isEmpty,
           status?.kind == .snoozed || status?.kind == .scheduledPause {
            return message
        }
        return "Takes effect immediately in the cloud."
    }

    private var attentionMessage: String? {
        guard let status else { return nil }
        switch status.kind {
        case .reconnecting:
            return status.message ?? "The worker is reconnecting to Amazon Flex. It will resume on its own."
        case .sessionExpired, .verificationRequired, .error:
            return status.message ?? "The cloud worker needs attention."
        default:
            return nil
        }
    }

    private var offlineBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.coral)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 7) {
                Text("Cloud worker offline")
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.coral)
                Text(model.cloudWorkerOfflineMessage)
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 14) {
                    Button("Retry") {
                        Task { await model.refreshCloudWorkerNow() }
                    }
                    .font(.flexBody(13, weight: .bold))
                    .foregroundStyle(FlexbotTheme.coral)
                    .disabled(model.cloudWorkerIsBusy)

                    Button("Open Settings", action: onOpenSettings)
                        .font(.flexBody(13, weight: .bold))
                        .foregroundStyle(FlexbotTheme.amber)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(13)
        .background(FlexbotTheme.coral.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(FlexbotTheme.coral.opacity(0.25), lineWidth: 1)
        }
    }

    private func attentionBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FlexbotTheme.amber)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)

                Button("Open Settings", action: onOpenSettings)
                    .font(.flexBody(13, weight: .bold))
                    .foregroundStyle(FlexbotTheme.amber)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(FlexbotTheme.amber.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(FlexbotTheme.amber.opacity(0.25), lineWidth: 1)
        }
    }

    private var metricsRow: some View {
        HStack(spacing: 0) {
            WorkerMetricCell(value: status?.scansToday ?? 0, label: "Scans today")
            workerDivider
            WorkerMetricCell(value: status?.offersSeenToday ?? 0, label: "Offers seen")
            workerDivider
            WorkerMetricCell(value: status?.securedToday ?? 0, label: "Secured")
        }
        .accessibilityElement(children: .contain)
    }

    private var workerDivider: some View {
        Rectangle()
            .fill(FlexbotTheme.hairline)
            .frame(width: 1, height: 34)
            .padding(.horizontal, 6)
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(FlexbotTheme.hairline)
            .frame(height: 1)
    }
}

private struct WorkerInfoPill: View {
    let systemImage: String
    let label: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.flexBody(11, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
            }
            Text(value)
                .font(.flexBody(15, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

private struct WorkerMetricCell: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(.flexDisplay(24, weight: .bold))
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
