//
//  CaptchaSolverPanel.swift
//  Flexbot
//

import SwiftUI

struct CaptchaSolverPanel: View {
    @Environment(FlexbotModel.self) private var model

    @State private var urlDraft = ""
    @State private var apiKeyDraft = ""
    @State private var didLoadDraft = false

    private var isConfigured: Bool {
        model.isCaptchaAPIKeyConfigured
    }

    private var statusTint: Color {
        switch model.captchaPhase {
        case .idle: FlexbotTheme.mutedInk
        case .detecting, .solving: FlexbotTheme.amber
        case .succeeded: FlexbotTheme.mint
        case .paused: FlexbotTheme.coral
        }
    }

    private var statusIcon: String {
        switch model.captchaPhase {
        case .idle: "minus.circle.fill"
        case .detecting, .solving: "checkmark.shield.fill"
        case .succeeded: "checkmark.seal.fill"
        case .paused: "exclamationmark.triangle.fill"
        }
    }

    private var statusPillText: String {
        switch model.captchaPhase {
        case .idle: "Idle"
        case .detecting, .solving: "Solving"
        case .succeeded: "Solved"
        case .paused: "Needs attention"
        }
    }

    var body: some View {
        FilterPanel {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CAPTCHA solver")
                        .font(.flexTitle(16, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("Automatic verification for sign-in and offer refreshes.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                StatusPill(
                    text: statusPillText,
                    systemImage: statusIcon,
                    tint: statusTint,
                    filled: model.isCaptchaSolving
                )
            }

            statusBlock
            statsRow
            apiKeyBlock
            serviceURLBlock
            retryBlock
        }
        .onAppear {
            if !didLoadDraft {
                urlDraft = model.captchaSolverBaseURL
                didLoadDraft = true
            }
        }
    }

    private var statusBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(model.captchaPhase.title)
                .font(.flexBody(15, weight: .semibold))
                .foregroundStyle(model.captchaPhase.isPaused ? FlexbotTheme.coral : FlexbotTheme.ink)
            Text(model.captchaPhase.detail)
                .font(.flexBody(13))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            CaptchaStatCell(value: model.captchaStats.attempts, label: "Attempts")
            statDivider
            CaptchaStatCell(value: model.captchaStats.failures, label: "Failures")
            statDivider
            CaptchaStatCell(value: model.captchaStats.successes, label: "Solved")
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(FlexbotTheme.hairline)
            .frame(width: 1, height: 32)
            .padding(.horizontal, 6)
    }

    private var apiKeyBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("API key")
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Spacer(minLength: 8)
                StatusPill(
                    text: isConfigured ? "Stored securely" : "Missing",
                    systemImage: "key.fill",
                    tint: isConfigured ? FlexbotTheme.mint : FlexbotTheme.amber
                )
            }

            SecureField("Paste solver API key", text: $apiKeyDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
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
                    .accessibilityLabel("CAPTCHA solver API key")

            HStack(spacing: 8) {
                    Button("Save key") {
                        if model.updateCaptchaSolverAPIKey(apiKeyDraft) == nil {
                            apiKeyDraft = ""
                        }
                    }
                    .buttonStyle(FlexChipButtonStyle())

                    if isConfigured {
                        Button("Remove key") {
                            model.clearCaptchaSolverAPIKey()
                        }
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.coral)
                    }
            }

            Text("The key is stored only in this device's Keychain and is never bundled with the app.")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)

            if !isConfigured {
                    Text("Add a key before enabling automatic CAPTCHA solving.")
                    .font(.flexBody(12, weight: .medium))
                    .foregroundStyle(FlexbotTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let feedback = model.captchaConfigFeedback {
                    Text(feedback)
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mint)
            }

            Link("Get a 2Captcha key", destination: URL(string: "https://2captcha.com/enterpage")!)
                .font(.flexBody(13, weight: .bold))
                .foregroundStyle(FlexbotTheme.amber)
                .accessibilityHint("Opens 2Captcha in the browser.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var serviceURLBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Solver service URL")
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)

            HStack(spacing: 8) {
                TextField("https://api.2captcha.com", text: $urlDraft)
                    .font(.flexBody(14, weight: .medium))
                    .foregroundStyle(FlexbotTheme.ink)
                    .tint(FlexbotTheme.amber)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onSubmit(saveURLDraft)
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
                    .accessibilityLabel("Solver service URL")

                Button("Save", action: saveURLDraft)
                    .buttonStyle(FlexChipButtonStyle())
            }

            Text("Works with 2Captcha API v2-compatible services. Default: \(CaptchaSolverClient.defaultBaseURLString).")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)

            if let error = model.captchaConfigError {
                Text(error)
                    .font(.flexBody(12, weight: .medium))
                    .foregroundStyle(FlexbotTheme.coral)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button("Reset to 2Captcha") {
                model.resetCaptchaSolverBaseURL()
                urlDraft = model.captchaSolverBaseURL
            }
            .font(.flexBody(12, weight: .semibold))
            .foregroundStyle(FlexbotTheme.amber)
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var retryBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await model.retryCaptchaSolving() }
            } label: {
                HStack(spacing: 8) {
                    if model.isCaptchaSolving {
                        ProgressView()
                            .controlSize(.small)
                            .tint(FlexbotTheme.ink)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(model.isCaptchaSolving ? "Solving…" : "Retry challenge")
                }
            }
            .buttonStyle(
                FlexSecondaryButtonStyle(
                    tint: (model.canRetryCaptcha || model.isCaptchaSolving)
                        ? FlexbotTheme.ink
                        : FlexbotTheme.faintInk
                )
            )
            .disabled(!model.canRetryCaptcha)
            .accessibilityHint("Retries the paused CAPTCHA, or resumes hunting when there is no saved challenge.")

            if !model.canRetryCaptcha && !model.isCaptchaSolving {
                Text("Available when a CAPTCHA pauses Flexbot or verification fails.")
                    .font(.flexBody(11))
                    .foregroundStyle(FlexbotTheme.faintInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let lastFailure = model.captchaStats.lastFailureMessage, !lastFailure.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Last failure")
                        .font(.flexBody(11, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                    Text(lastFailure)
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.coral.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                    if let date = model.captchaStats.lastFailureAt {
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                            .font(.flexBody(11))
                            .foregroundStyle(FlexbotTheme.faintInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(11)
                .background(
                    FlexbotTheme.coral.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(FlexbotTheme.coral.opacity(0.2), lineWidth: 1)
                }
            }
        }
    }

    private func saveURLDraft() {
        if model.updateCaptchaSolverBaseURL(urlDraft) == nil {
            urlDraft = model.captchaSolverBaseURL
        }
    }
}

private struct CaptchaStatCell: View {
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
