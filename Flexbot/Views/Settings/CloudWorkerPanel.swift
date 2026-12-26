//
//  CloudWorkerPanel.swift
//  Flexbot
//

import SwiftUI

struct CloudWorkerPanel: View {
    @Environment(FlexbotModel.self) private var model

    @State private var urlDraft = ""
    @State private var didLoadDraft = false
    @State private var showDisconnectConfirmation = false

    private var statusLabel: String {
        if !model.isCloudWorkerPaired {
            return "Not paired"
        }
        if model.isCloudWorkerOffline {
            return "Offline"
        }
        guard let status = model.cloudWorkerStatus else {
            return "Connecting"
        }
        if status.isPaused {
            return status.kind == .secured ? "Secured" : "Paused"
        }
        switch status.kind {
        case .hunting: return "Hunting"
        case .reconnecting: return "Reconnecting"
        case .sessionExpired, .verificationRequired, .error: return "Attention"
        case .idle: return "Idle"
        case .paused, .secured: return "Paused"
        case .scheduledPause: return "Scheduled"
        case .snoozed: return "Snoozed"
        }
    }

    private var statusIcon: String {
        if !model.isCloudWorkerPaired { return "cloud" }
        if model.isCloudWorkerOffline { return "wifi.slash" }
        guard let status = model.cloudWorkerStatus else { return "hourglass" }
        if status.isPaused {
            return status.kind == .secured ? "checkmark.seal.fill" : "pause.fill"
        }
        switch status.kind {
        case .hunting: return "cloud.fill"
        case .reconnecting: return "arrow.triangle.2.circlepath"
        case .sessionExpired, .verificationRequired, .error: return "exclamationmark.triangle.fill"
        case .scheduledPause: return "calendar.badge.clock"
        case .snoozed: return "moon.zzz.fill"
        default: return "cloud"
        }
    }

    private var statusTint: Color {
        if !model.isCloudWorkerPaired { return FlexbotTheme.mutedInk }
        if model.isCloudWorkerOffline { return FlexbotTheme.coral }
        guard let status = model.cloudWorkerStatus else { return FlexbotTheme.amber }
        if status.kind == .secured { return FlexbotTheme.mint }
        if status.isPaused || status.kind == .reconnecting
            || status.kind == .scheduledPause || status.kind == .snoozed {
            return FlexbotTheme.amber
        }
        switch status.kind {
        case .hunting: return FlexbotTheme.mint
        case .sessionExpired, .verificationRequired, .error: return FlexbotTheme.coral
        case .idle: return FlexbotTheme.mutedInk
        default: return FlexbotTheme.amber
        }
    }

    private var activeBinding: Binding<Bool> {
        Binding(
            get: {
                guard let status = model.cloudWorkerStatus else { return false }
                return !status.isPaused
            },
            set: { isActive in
                Task { await model.setCloudWorkerPaused(!isActive) }
            }
        )
    }

    private var switchDisabled: Bool {
        model.cloudWorkerStatus == nil || model.cloudWorkerIsBusy || model.isCloudWorkerOffline
    }

    var body: some View {
        FilterPanel {
            header

            if model.isCloudWorkerPaired {
                pairedContent
            } else {
                setupContent
            }

            feedbackBlock
        }
        .onAppear {
            if !didLoadDraft {
                urlDraft = model.cloudWorkerURL
                didLoadDraft = true
            }
        }
        .confirmationDialog(
            "Disconnect cloud worker?",
            isPresented: $showDisconnectConfirmation,
            titleVisibility: .visible
        ) {
            Button("Disconnect", role: .destructive) {
                Task { await model.disconnectCloudWorker() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Flexbot stops using the worker and asks it to clear the stored session and stop scanning.")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Cloud worker")
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Text("Keep scanning in the cloud while this phone is locked or Flexbot is closed.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            StatusPill(
                text: statusLabel,
                systemImage: statusIcon,
                tint: statusTint,
                filled: model.isCloudWorkerPaired && !model.isCloudWorkerOffline && model.cloudWorkerStatus?.isScanning == true
            )
        }
    }

    private var setupContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                setupStepHeader(1, "Deploy the worker")
                Text("Run the worker folder from the Flexbot repository on any always-on Node.js host with a persistent disk and an HTTPS URL.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
                Link("Worker setup guide", destination: URL(string: "https://github.com/jacxishipping/jxflexbot/tree/main/worker")!)
                    .font(.flexBody(13, weight: .bold))
                    .foregroundStyle(FlexbotTheme.amber)
                    .accessibilityHint("Opens the cloud worker deployment instructions.")
            }

            VStack(alignment: .leading, spacing: 8) {
                setupStepHeader(2, "Paste the worker URL")
                TextField("https://your-worker.example.com", text: $urlDraft)
                    .font(.flexBody(14, weight: .medium))
                    .foregroundStyle(FlexbotTheme.ink)
                    .tint(FlexbotTheme.amber)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onSubmit(connect)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(
                        FlexbotTheme.surfaceRaised,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
                    }
                    .accessibilityLabel("Cloud worker URL")

                Button(action: connect) {
                    HStack(spacing: 8) {
                        if model.cloudWorkerIsBusy {
                            ProgressView()
                                .controlSize(.small)
                                .tint(FlexbotTheme.canvas)
                        } else {
                            Image(systemName: "cloud.fill")
                        }
                        Text(model.cloudWorkerIsBusy ? "Pairing worker…" : "Connect worker")
                    }
                }
                .buttonStyle(
                    FlexPrimaryButtonStyle(
                        tint: model.isConnected && !model.cloudWorkerIsBusy
                            ? FlexbotTheme.amber
                            : FlexbotTheme.mutedInk
                    )
                )
                .disabled(!model.isConnected || model.cloudWorkerIsBusy)
                .accessibilityHint("Pairs Flexbot with your cloud worker and sends the connected Amazon session and filters.")

                if !model.isConnected {
                    Text("Connect Amazon Flex first so Flexbot can hand the worker your live session and filters.")
                        .font(.flexBody(12, weight: .medium))
                        .foregroundStyle(FlexbotTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("Your Amazon session, filters and warehouse selection are sent over HTTPS and stored encrypted on the worker. Pairing creates a random token that stays in this phone's Keychain.")
                .font(.flexBody(11))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            FlexbotTheme.surfaceSoft,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
        }
    }

    private var pairedContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusSummary

            if model.isCloudWorkerOffline {
                offlineBanner
            } else if let attention = attentionMessage {
                attentionBanner(attention)
            }

            VStack(alignment: .leading, spacing: 10) {
                infoRow(
                    icon: "waveform.path.ecg",
                    label: "Heartbeat",
                    value: model.cloudWorkerHeartbeatText,
                    tint: model.isCloudWorkerOffline ? FlexbotTheme.coral : FlexbotTheme.mint
                )
                Divider().overlay(FlexbotTheme.hairline)
                infoRow(
                    icon: "clock",
                    label: "Last scan",
                    value: model.cloudWorkerLastScanText,
                    tint: FlexbotTheme.amber
                )
                Divider().overlay(FlexbotTheme.hairline)
                infoRow(
                    icon: "dot.radiowaves.left.and.right",
                    label: "Scans today",
                    value: "\(model.cloudWorkerStatus?.scansToday ?? 0)",
                    tint: FlexbotTheme.ink
                )
            }
            .padding(14)
            .background(
                FlexbotTheme.surfaceSoft,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
            }

            if let status = model.cloudWorkerStatus {
                HStack(spacing: 0) {
                    WorkerStatCell(value: status.offersSeenToday, label: "Offers seen")
                    workerStatDivider
                    WorkerStatCell(value: status.matchesToday, label: "Matched")
                    workerStatDivider
                    WorkerStatCell(value: status.securedToday, label: "Secured")
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .contain)
            }

            switchRow

            VStack(alignment: .leading, spacing: 6) {
                Text("Worker URL")
                    .font(.flexBody(13, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Text(model.cloudWorkerURL)
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("Disconnect cloud worker") {
                showDisconnectConfirmation = true
            }
            .font(.flexBody(13, weight: .bold))
            .foregroundStyle(FlexbotTheme.coral)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .center)
            .disabled(model.cloudWorkerIsBusy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusSummary: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(model.workerStateTitle)
                .font(.flexBody(15, weight: .semibold))
                .foregroundStyle(model.isCloudWorkerOffline ? FlexbotTheme.coral : FlexbotTheme.ink)
            Text(statusDetail)
                .font(.flexBody(13))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusDetail: String {
        if model.isCloudWorkerOffline {
            return model.cloudWorkerOfflineMessage
        }
        if let status = model.cloudWorkerStatus {
            if let message = status.message, !message.isEmpty {
                return message
            }
            switch status.kind {
            case .hunting:
                return "The worker is polling Amazon Flex and will accept the first matching block even when this phone is offline."
            case .paused:
                return "The worker is paused. Turn the switch on to keep hunting."
            case .secured:
                return "Your latest block is locked in. Turn the switch on to hunt again."
            case .reconnecting:
                return "The worker lost its connection to Amazon and keeps retrying automatically."
            case .sessionExpired, .verificationRequired:
                return status.message ?? "Reconnect Amazon Flex above so the worker can keep hunting."
            case .error:
                return status.message ?? "The worker needs attention."
            case .idle:
                return "Waiting for the connected account and filters."
            case .scheduledPause:
                return status.message ?? "Outside your scanning window. The worker resumes automatically at the next window."
            case .snoozed:
                return status.message ?? "Snoozed. The worker resumes automatically."
            }
        }
        return "Contacting the cloud worker…"
    }

    private var attentionMessage: String? {
        guard let status = model.cloudWorkerStatus else { return nil }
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.coral)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Cloud worker offline")
                        .font(.flexBody(14, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.coral)
                    Text(model.cloudWorkerOfflineMessage)
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button {
                Task { await model.refreshCloudWorkerNow() }
            } label: {
                HStack(spacing: 7) {
                    if model.cloudWorkerIsBusy {
                        ProgressView().controlSize(.small).tint(FlexbotTheme.ink)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text("Retry connection")
                }
            }
            .buttonStyle(FlexSecondaryButtonStyle())
            .disabled(model.cloudWorkerIsBusy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

            Text(message)
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(FlexbotTheme.amber.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(FlexbotTheme.amber.opacity(0.25), lineWidth: 1)
        }
    }

    private var switchRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.cloudWorkerStatus?.isPaused == true ? "Cloud worker paused" : "Cloud worker hunting")
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Text("Pause or resume the cloud worker immediately.")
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
        .padding(14)
        .background(FlexbotTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
        }
    }

    private func infoRow(icon: String, label: String, value: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22)
            Text(label)
                .font(.flexBody(13, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)
            Spacer(minLength: 8)
            Text(value)
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }

    private var workerStatDivider: some View {
        Rectangle()
            .fill(FlexbotTheme.hairline)
            .frame(width: 1, height: 30)
            .padding(.horizontal, 6)
    }

    @ViewBuilder
    private var feedbackBlock: some View {
        if !model.isCloudWorkerPaired, let error = model.cloudWorkerError, !error.isEmpty {
            Text(error)
                .font(.flexBody(12, weight: .medium))
                .foregroundStyle(FlexbotTheme.coral)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let feedback = model.cloudWorkerFeedback, !feedback.isEmpty {
            Text(feedback)
                .font(.flexBody(12, weight: .semibold))
                .foregroundStyle(FlexbotTheme.mint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func setupStepHeader(_ number: Int, _ title: String) -> some View {
        HStack(spacing: 9) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(FlexbotTheme.canvas)
                .frame(width: 22, height: 22)
                .background(FlexbotTheme.amber, in: Circle())
            Text(title)
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)
            Spacer(minLength: 8)
        }
    }

    private func connect() {
        Task { await model.connectCloudWorker(urlDraft) }
    }
}

private struct WorkerStatCell: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(spacing: 3) {
            Text("\(value)")
                .font(.flexDisplay(24, weight: .bold))
                .foregroundStyle(FlexbotTheme.ink)
                .monospacedDigit()
            Text(label)
                .font(.flexBody(11, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}
