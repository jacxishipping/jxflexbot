//
//  ContentView.swift
//  Flexbot
//

import SwiftUI

struct ContentView: View {
    @Environment(FlexbotModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .hunter
    @State private var showSettings = false

    private var captchaAlertBinding: Binding<Bool> {
        Binding(
            get: { model.captchaAlertMessage != nil },
            set: { newValue in
                if !newValue {
                    model.dismissCaptchaAlert()
                }
            }
        )
    }

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                Tab("Hunter", systemImage: "dot.radiowaves.left.and.right", value: AppTab.hunter) {
                    HunterView(onOpenFilters: {
                        selectedTab = .filters
                    })
                }

                Tab("Activity", systemImage: "clock.arrow.circlepath", value: AppTab.activity) {
                    ActivityView()
                }

                Tab("Schedule", systemImage: "calendar", value: AppTab.schedule) {
                    ScheduleView()
                }

                Tab("Filters", systemImage: "slider.horizontal.3", value: AppTab.filters) {
                    FiltersView()
                }
            }
            .tint(FlexbotTheme.amber)

            if let block = model.securedBlock {
                BlockSecuredOverlay(block: block) {
                    model.dismissSecuredBlock()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                .zIndex(10)
            }
        }
        .background(FlexbotTheme.canvas.ignoresSafeArea())
        .animation(.spring(duration: 0.42, bounce: 0.16), value: model.securedBlock?.id)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: model.securedBlock?.id) { _, newValue in
            newValue != nil
        }
        .sheet(isPresented: $showSettings) {
            AccountView()
        }
        .onAppear {
            model.setAppActive(scenePhase == .active)
        }
        .onChange(of: scenePhase) { _, newPhase in
            model.setAppActive(newPhase == .active)
        }
        .alert("CAPTCHA needs attention", isPresented: captchaAlertBinding) {
            Button("Open Settings") {
                model.dismissCaptchaAlert()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    showSettings = true
                }
            }
            Button("Not now", role: .cancel) {
                model.dismissCaptchaAlert()
            }
        } message: {
            Text(model.captchaAlertMessage ?? "Flexbot paused because Amazon asked for verification.")
        }
    }
}

private enum AppTab: Hashable {
    case hunter
    case activity
    case schedule
    case filters
}

#Preview {
    ContentView()
        .environment(FlexbotModel.preview())
}
