//
//  FiltersView.swift
//  Flexbot
//

import SwiftUI

struct FiltersView: View {
    @Environment(FlexbotModel.self) private var model
    @State private var showAccount = false

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header

                        PayFilterPanel()
                        DurationFilterPanel()
                        TimeFilterPanel()
                        WarehouseFilterPanel(onOpenAccount: { showAccount = true })

                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                model.resetFilters()
                            }
                        } label: {
                            Label("Reset filters to defaults", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(FlexSecondaryButtonStyle(tint: FlexbotTheme.mutedInk))
                        .accessibilityHint("Restores the default pay, block length, time window and all warehouses.")

                        Text("Filters save automatically as you change them.")
                            .font(.flexBody(12))
                            .foregroundStyle(FlexbotTheme.faintInk)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, FlexbotTheme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Filters")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAccount = true
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .accessibilityLabel("Account")
                }
            }
            .sheet(isPresented: $showAccount) {
                AccountView()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Shape your hunt")
                .font(.flexDisplay(32))
                .foregroundStyle(FlexbotTheme.ink)

            Text("Flexbot only accepts a block when every rule below is met. Changes save automatically.")
                .font(.flexBody(14))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
