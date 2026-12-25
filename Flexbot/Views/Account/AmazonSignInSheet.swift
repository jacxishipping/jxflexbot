//
//  AmazonSignInSheet.swift
//  Flexbot
//

import SwiftUI

struct AmazonSignInSheet: View {
    let onComplete: (AmazonSignInResult) async throws -> Void

    @Environment(FlexbotModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var stage: Stage = .signingIn
    @State private var reloadToken = UUID()
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let signInURL = AmazonAuthService().signInURL()

    private enum Stage {
        case signingIn
        case finishing
        case failed
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.white
                    .ignoresSafeArea()

                AmazonSignInWebView(
                    signInURL: signInURL,
                    reloadToken: reloadToken,
                    onResult: handleResult,
                    onFailure: handleFailure,
                    onLoadingChange: { isLoading = $0 },
                    solveCaptcha: { challenge, cookieHeader in
                        await model.solveCaptchaDuringSignIn(challenge, cookieHeader: cookieHeader)
                    },
                    onCaptchaApplyFailed: { message in
                        model.noteCaptchaFailure(message, origin: .signIn)
                    }
                )
                .opacity(stage == .signingIn ? 1 : 0.24)

                if isLoading && stage == .signingIn {
                    VStack(spacing: 0) {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(FlexbotTheme.amber)
                            .accessibilityLabel("Loading Amazon sign-in")
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                }

                if stage == .finishing {
                    finishingOverlay
                }

                if stage == .failed {
                    failureOverlay
                }
            }
            .overlay(alignment: .top) {
                if stage == .signingIn, let notice = captchaNotice {
                    captchaBanner(notice)
                }
            }
            .navigationTitle("Amazon Flex sign-in")
            .toolbarTitleDisplayMode(.inline)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .font(.flexBody(15, weight: .semibold))
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(stage == .finishing)
        .onAppear {
            model.clearSignInCaptchaStatus()
        }
    }

    private var captchaNotice: (text: String, isBusy: Bool)? {
        guard model.captchaPhase.origin == .signIn else { return nil }
        switch model.captchaPhase {
        case .detecting:
            return ("Looking for Amazon's CAPTCHA…", true)
        case .solving(let kind, _, _):
            return ("Solving \(kind.label.lowercased()) automatically…", true)
        case .paused(let message, _, _):
            return (message, false)
        default:
            return nil
        }
    }

    private func captchaBanner(_ notice: (text: String, isBusy: Bool)) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if notice.isBusy {
                ProgressView()
                    .controlSize(.small)
                    .tint(FlexbotTheme.amber)
                    .padding(.top, 1)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.coral)
                    .padding(.top, 1)
            }

            Text(notice.text)
                .font(.flexBody(13, weight: .medium))
                .foregroundStyle(FlexbotTheme.ink)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            FlexbotTheme.surface.opacity(0.97),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    notice.isBusy ? FlexbotTheme.amber.opacity(0.38) : FlexbotTheme.coral.opacity(0.38),
                    lineWidth: 1
                )
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }

    private var finishingOverlay: some View {
        ZStack {
            Color.black.opacity(0.58)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                    .tint(FlexbotTheme.amber)

                Text("Finishing sign-in")
                    .font(.flexDisplay(26))
                    .foregroundStyle(FlexbotTheme.ink)

                Text("Connecting your Amazon Flex session securely. This can take a few moments.")
                    .font(.flexBody(14))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            .frame(maxWidth: 320)
            .flexPanel(cornerRadius: 26, fill: FlexbotTheme.surface, stroke: FlexbotTheme.amber.opacity(0.26))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Finishing sign-in. Connecting your Amazon Flex session securely.")
    }

    private var failureOverlay: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(FlexbotTheme.coral.opacity(0.14))
                        .frame(width: 64, height: 64)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.coral)
                }

                Text("Couldn't connect")
                    .font(.flexDisplay(26))
                    .foregroundStyle(FlexbotTheme.ink)

                Text(errorMessage ?? "Amazon sign-in couldn't be completed. Try again.")
                    .font(.flexBody(14))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Try again") {
                    errorMessage = nil
                    isLoading = true
                    stage = .signingIn
                    reloadToken = UUID()
                }
                .buttonStyle(FlexPrimaryButtonStyle())

                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(FlexSecondaryButtonStyle(tint: FlexbotTheme.ink))
            }
            .padding(24)
            .frame(maxWidth: 340)
            .flexPanel(cornerRadius: 28, fill: FlexbotTheme.surface, stroke: FlexbotTheme.coral.opacity(0.28))
        }
        .accessibilityElement(children: .contain)
    }

    private func handleResult(_ result: AmazonSignInResult) {
        guard stage == .signingIn else { return }
        stage = .finishing
        errorMessage = nil

        Task {
            do {
                try await onComplete(result)
                dismiss()
            } catch {
                errorMessage = FlexAPIError.friendlyMessage(for: error)
                stage = .failed
            }
        }
    }

    private func handleFailure(_ message: String) {
        guard stage == .signingIn else { return }
        errorMessage = message
        stage = .failed
    }
}
