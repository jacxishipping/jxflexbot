//
//  TelegramPanel.swift
//  Flexbot
//

import SwiftUI

struct TelegramPanel: View {
    @Environment(FlexbotModel.self) private var model

    @State private var chatIDDraft = ""
    @State private var tokenDraft = ""
    @State private var didLoadDraft = false
    @State private var showDisconnectConfirmation = false

    private var statusLabel: String {
        if model.isTelegramConnected {
            return "Connected"
        }
        if !model.isTelegramTokenConfigured {
            return "Token needed"
        }
        return "Chat ID needed"
    }

    private var statusIcon: String {
        if model.isTelegramConnected {
            return "paperplane.fill"
        }
        return "paperplane"
    }

    private var statusTint: Color {
        model.isTelegramConnected ? FlexbotTheme.mint : FlexbotTheme.amber
    }

    private var canTest: Bool {
        model.isTelegramConnected && !model.telegramIsBusy
    }

    var body: some View {
        FilterPanel {
            header
            setupBlock
            chatIDBlock
            testBlock
            commandsBlock
            feedbackBlock

            if !model.telegramChatID.isEmpty {
                Button("Disconnect Telegram") {
                    showDisconnectConfirmation = true
                }
                .font(.flexBody(13, weight: .bold))
                .foregroundStyle(FlexbotTheme.coral)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
            }
        }
        .onAppear {
            if !didLoadDraft {
                chatIDDraft = model.telegramChatID
                didLoadDraft = true
            }
        }
        .confirmationDialog(
            "Disconnect Telegram?",
            isPresented: $showDisconnectConfirmation,
            titleVisibility: .visible
        ) {
            Button("Disconnect", role: .destructive) {
                model.clearTelegramLink()
                chatIDDraft = ""
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Flexbot stops sending alerts and ignores commands from your Telegram chat until you link it again.")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Telegram bot")
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Text("Control Flexbot and receive block alerts while the app is open.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            StatusPill(
                text: statusLabel,
                systemImage: statusIcon,
                tint: statusTint,
                filled: model.isTelegramConnected
            )
        }
    }

    private var setupBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Guided setup")
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)

            VStack(alignment: .leading, spacing: 6) {
                stepHeader(1, "Create a bot")
                Text("Open @BotFather in Telegram, send /newbot and copy the token it gives you.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
                Link("Open @BotFather", destination: URL(string: "https://t.me/BotFather")!)
                    .font(.flexBody(13, weight: .bold))
                    .foregroundStyle(FlexbotTheme.amber)
                    .accessibilityHint("Opens Telegram's BotFather in the browser.")
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    stepHeader(2, "Store the token securely")
                    StatusPill(
                        text: model.isTelegramTokenConfigured ? "Stored securely" : "Missing",
                        systemImage: "key.fill",
                        tint: model.isTelegramTokenConfigured ? FlexbotTheme.mint : FlexbotTheme.amber
                    )
                }
                SecureField("Paste bot token from @BotFather", text: $tokenDraft)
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
                    .accessibilityLabel("Telegram bot token")

                HStack(spacing: 8) {
                    Button("Save token") {
                        if model.updateTelegramToken(tokenDraft) == nil {
                            tokenDraft = ""
                        }
                    }
                    .buttonStyle(FlexChipButtonStyle())

                    if model.isTelegramTokenConfigured {
                        Button("Remove token") {
                            model.clearTelegramToken()
                            tokenDraft = ""
                        }
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.coral)
                    }
                }

                Text("The token is stored only in this device's Keychain and is not bundled with the app.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.isTelegramTokenConfigured {
                    Text("Save your bot token before detecting or linking a chat.")
                        .font(.flexBody(12, weight: .medium))
                        .foregroundStyle(FlexbotTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                stepHeader(3, "Link your chat")
                Text("Send /start to your bot in Telegram, then tap Detect chat ID below. You can also enter your numeric chat ID by hand.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                stepHeader(4, "Send a test message")
                Text("Confirm Flexbot can reach your chat and that the Pause and Resume buttons work.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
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

    private var chatIDBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Chat ID")
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)

            HStack(spacing: 8) {
                TextField("e.g. 123456789", text: $chatIDDraft)
                    .font(.flexBody(14, weight: .medium))
                    .foregroundStyle(FlexbotTheme.ink)
                    .tint(FlexbotTheme.amber)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.numbersAndPunctuation)
                    .submitLabel(.done)
                    .onSubmit(saveChatDraft)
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
                    .accessibilityLabel("Telegram chat ID")

                Button("Save", action: saveChatDraft)
                    .buttonStyle(FlexChipButtonStyle())
            }

            if !model.telegramChatID.isEmpty {
                HStack(spacing: 8) {
                    Text("Linked chat: \(model.telegramChatID)")
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 6)
                    StatusPill(text: "Linked", systemImage: "link", tint: FlexbotTheme.mint)
                }
            }

            Button {
                Task { await model.detectTelegramChatID() }
            } label: {
                HStack(spacing: 8) {
                    if model.telegramIsBusy {
                        ProgressView()
                            .controlSize(.small)
                            .tint(FlexbotTheme.ink)
                    } else {
                        Image(systemName: "dot.radiowaves.left.and.right")
                    }
                    Text(model.telegramIsBusy ? "Checking Telegram…" : "Detect chat ID")
                }
            }
            .buttonStyle(
                FlexSecondaryButtonStyle(
                    tint: (model.isTelegramTokenConfigured && !model.telegramIsBusy)
                        ? FlexbotTheme.ink
                        : FlexbotTheme.faintInk
                )
            )
            .disabled(!model.isTelegramTokenConfigured || model.telegramIsBusy)
            .accessibilityHint("Finds the newest chat that messaged your bot and links it.")

            Text("Send /start to your bot first. Flexbot links the newest chat it sees.")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var testBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await model.sendTelegramTestMessage() }
            } label: {
                HStack(spacing: 8) {
                    if model.telegramIsBusy {
                        ProgressView()
                            .controlSize(.small)
                            .tint(FlexbotTheme.canvas)
                    } else {
                        Image(systemName: "paperplane.fill")
                    }
                    Text(model.telegramIsBusy ? "Working…" : "Send test message")
                }
            }
            .buttonStyle(FlexPrimaryButtonStyle(tint: canTest ? FlexbotTheme.amber : FlexbotTheme.mutedInk))
            .disabled(!canTest)
            .accessibilityHint("Sends a test message to your linked Telegram chat.")

            if !model.isTelegramConnected {
                Text("Available once your bot token is stored and a chat ID is linked.")
                    .font(.flexBody(11))
                    .foregroundStyle(FlexbotTheme.faintInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var commandsBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Telegram commands")
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)
            Text("/status — current hunting state\n/pause — pause hunting\n/resume — resume hunting\n/filters — show current filters\n/stop — stop hunting")
                .font(.flexBody(13))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            Text("Alerts include inline Pause and Resume buttons when a block is matched, accepted or missed.")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)
            Text("Telegram control and alerts require Flexbot to remain active in the foreground.")
                .font(.flexBody(12, weight: .medium))
                .foregroundStyle(FlexbotTheme.amber)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var feedbackBlock: some View {
        if let error = model.telegramDisplayError, !error.isEmpty {
            Text(error)
                .font(.flexBody(12, weight: .medium))
                .foregroundStyle(FlexbotTheme.coral)
                .fixedSize(horizontal: false, vertical: true)
        }

        if let feedback = model.telegramFeedback, !feedback.isEmpty {
            Text(feedback)
                .font(.flexBody(12, weight: .semibold))
                .foregroundStyle(FlexbotTheme.mint)
                .fixedSize(horizontal: false, vertical: true)
        }

        if let verifiedAt = model.telegramLastVerifiedAt {
            Text("Last test: \(verifiedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.flexBody(11))
                .foregroundStyle(FlexbotTheme.faintInk)
        }
    }

    private func stepHeader(_ number: Int, _ title: String) -> some View {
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

    private func saveChatDraft() {
        if model.updateTelegramChatID(chatIDDraft) == nil {
            chatIDDraft = model.telegramChatID
        }
    }
}
