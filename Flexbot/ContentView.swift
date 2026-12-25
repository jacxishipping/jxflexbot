//
//  ContentView.swift
//  Flexbot
//

import SwiftUI

struct ContentView: View {
    @Environment(FlexbotModel.self) private var model
    @State private var selectedTab: AppTab = .hunter

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                Tab("Hunter", systemImage: "dot.radiowaves.left.and.right", value: AppTab.hunter) {
                    HunterView(onOpenFilters: {
                        selectedTab = .filters
                    })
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
    }
}

private enum AppTab: Hashable {
    case hunter
    case filters
}

#Preview {
    ContentView()
        .environment(FlexbotModel.preview())
}
