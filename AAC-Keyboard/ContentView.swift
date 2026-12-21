//
//  ContentView.swift
//  AAC-Keyboard
//
//  Created by Alexander Bindas on 12/18/26.
//

import SwiftUI

/// Root of the app. On iPad everything lives in the Word Bank's sidebar, with Customize and
/// Settings pinned under the categories, so there's no tab bar. On every iPhone, including
/// the iPhone Duo folded or unfolded, the screens are tabs along the bottom.
/// The first time the app opens, a setup guide walks through adding the keyboard.
struct ContentView: View {
    @Environment(WordBankStore.self) private var store
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("hasAgreedToPrivacyPolicy") private var hasAgreedToPrivacyPolicy = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        Group {
            if horizontalSizeClass == .regular && UIDevice.current.userInterfaceIdiom == .pad {
                // iPad: one sidebar holds everything, no tab bar.
                WordBankView(showsAppSections: true)
            } else {
                tabs
            }
        }
        // Folding or unfolding the iPhone Duo changes the screen size; re-check whether the
        // app should be held in portrait (see AppDelegate).
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            AppDelegate.refreshSupportedOrientations()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.reloadSettings()
            }
        }
        .task {
            await store.restoreMissingPictograms()
        }
        // On first launch, finds out whether this is a phone with a folding display
        // (iPhone Duo), which starts with extra large buttons.
        .background {
            GeometryReader { proxy in
                Color.clear.onAppear {
                    store.applyFoldableDefaultsIfNeeded(isFoldable: proxy.hasFoldingDisplay)
                }
            }
        }
        // First the privacy agreement (once), then the setup guide.
        .fullScreenCover(isPresented: Binding(
            get: { !hasAgreedToPrivacyPolicy || !hasCompletedOnboarding },
            set: { if !$0 { hasAgreedToPrivacyPolicy = true; hasCompletedOnboarding = true } }
        )) {
            if hasAgreedToPrivacyPolicy {
                OnboardingView { hasCompletedOnboarding = true }
            } else {
                PrivacyAgreementView { hasAgreedToPrivacyPolicy = true }
            }
        }
    }

    /// iPhone (including the iPhone Duo) and narrow iPad windows: tabs along the bottom.
    private var tabs: some View {
        TabView {
            Tab("Word Bank", systemImage: "square.grid.2x2.fill") {
                WordBankView()
            }
            Tab("Customize", systemImage: "keyboard.badge.ellipsis.fill") {
                CustomizeView()
            }
            Tab("Settings", systemImage: "gearshape.fill") {
                SettingsView()
            }
        }
        .tabViewStyle(.tabBarOnly)
    }
}

#Preview {
    ContentView()
        .environment(WordBankStore())
}
