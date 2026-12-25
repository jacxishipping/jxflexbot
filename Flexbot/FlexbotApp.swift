//
//  FlexbotApp.swift
//  Flexbot
//

import SwiftUI

@main
struct FlexbotApp: App {
    @State private var model = FlexbotModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
        }
    }
}
