//
//  AccountView.swift
//  Flexbot
//

import SwiftUI

struct AccountView: View {
    @Environment(FlexbotModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showSignIn = false
    @State private var showDisconnectConfirmation = false

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        scanningSourcePanel
                        amazonAccountPanel
                        CloudWorkerPanel()
                        CaptchaSolverPanel()
                        TelegramPanel()
                        disclaimer
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, FlexbotTheme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Settings")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.flexBody(15, weight: .semibold))
                }
            }
            .sheet(isPresented: $showSignIn) {
                AmazonSignInSheet { result in
                    try await model.completeAmazonSignIn(result)
                }
            }
            .confirmationDialog(
                "Disconnect Amazon Flex?",
                isPresented: $showDisconnectConfirmation,
                titleVisibility: .visible
            ) {
                Button("Disconnect", role: .destructive) {
                    withAnimation(.snappy(duration: 0.25)) {
                        model.disconnectAmazon()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Flexbot will clear the Amazon session stored on this device and switch back to Demo Mode.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Verification & account")
                .font(.flexDisplay(32))
                .foregroundStyle(FlexbotTheme.ink)

            Text("Choose how Flexbot hunts, connect Amazon Flex and manage the cloud worker, CAPTCHA solving and Telegram alerts.")
                .font(.flexBody(14))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scanningSourcePanel: some View {
        FilterPanel {
            HStack(alignment: .firstTextBaseline) {
                Text("Scanning source")
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)

                Spacer(minLength: 8)

                StatusPill(
                    text: model.demoMode ? "Demo" : "Live",
                    systemImage: model.demoMode ? "sparkles" : "antenna.radiowaves.left.and.right",
                    tint: model.demoMode ? FlexbotTheme.amber : FlexbotTheme.mint
                )
            }

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.amber)
                    .frame(width: 24)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Demo Mode")
                        .font(.flexBody(15, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("Use simulated blocks to try filters, scanning and auto-accept without connecting an account.")
                        .font(.flexBody(13))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle(
                    "Demo Mode",
                    isOn: Binding(
                        get: { model.demoMode },
                        set: { model.setDemoMode($0) }
                    )
                )
                .labelsHidden()
                .tint(FlexbotTheme.amber)
                .disabled(!model.isConnected && model.demoMode)
                .accessibilityLabel("Demo Mode")
            }

            if !model.isConnected {
                Text(model.demoMode ? "Connect Amazon Flex below to switch to live blocks." : "Connect Amazon Flex below to hunt live blocks.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.faintInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var amazonAccountPanel: some View {
        FilterPanel {
            HStack(alignment: .firstTextBaseline) {
                Text("Amazon Flex")
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)

                Spacer(minLength: 8)

                StatusPill(
                    text: model.isConnected ? "Connected" : "Not connected",
                    systemImage: model.isConnected ? "checkmark.circle.fill" : "link",
                    tint: model.isConnected ? FlexbotTheme.mint : FlexbotTheme.mutedInk
                )
            }

            if model.isConnected {
                Text("Your session is stored securely in this device's Keychain. Flexbot never sees your Amazon password.")
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)

                if let connectedAt = model.accountSession?.connectedAt {
                    Text("Connected \(connectedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.faintInk)
                }

                Button {
                    Task { await model.refreshWarehouses() }
                } label: {
                    Label(
                        model.isRefreshingWarehouses ? "Refreshing warehouses…" : "Refresh warehouses",
                        systemImage: "arrow.clockwise"
                    )
                }
                .buttonStyle(FlexSecondaryButtonStyle())
                .disabled(model.isRefreshingWarehouses)

                if let error = model.warehouseLoadError {
                    Text(error)
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.coral)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button("Disconnect Amazon Flex") {
                    showDisconnectConfirmation = true
                }
                .font(.flexBody(13, weight: .bold))
                .foregroundStyle(FlexbotTheme.coral)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
            } else {
                Text("Sign in on Amazon's own page. Flexbot never sees your password; it only keeps the Flex session on this device.")
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Live hunting uses Amazon Flex device endpoints that may change without notice. If they stop working, reconnecting in Settings may be required.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.faintInk)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    showSignIn = true
                } label: {
                    Label("Connect Amazon Flex", systemImage: "person.badge.key.fill")
                }
                .buttonStyle(FlexPrimaryButtonStyle())

                Text("A secure Amazon sign-in sheet opens inside Flexbot. Flexbot tries to solve CAPTCHAs automatically, and you can still finish any prompt yourself.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.faintInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var disclaimer: some View {
        Text("Flexbot is an independent tool and is not affiliated with Amazon. Use your own Flex account.")
            .font(.flexBody(12))
            .foregroundStyle(FlexbotTheme.faintInk)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 2)
    }
}
