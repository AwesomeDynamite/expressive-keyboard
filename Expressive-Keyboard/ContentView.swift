//
//  ContentView.swift
//  Expressive-Keyboard
//
//  Created by Alexander Bindas on 12/18/26.
//

import SwiftUI

/// Root of the app: Word Bank, Customize, and Settings tabs. iPhone (including the iPhone Duo,
/// folded or unfolded) shows them along the bottom; iPad puts them, along with Favorites,
/// Phrases, and every category, in one sidebar like Music (see WordBankSidebarView).
/// The first time the app opens, a setup guide walks through adding the keyboard.
struct ContentView: View {
    @Environment(WordBankStore.self) private var store
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("hasAgreedToPrivacyPolicy") private var hasAgreedToPrivacyPolicy = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Whether this is a phone with a folding display (iPhone Duo), folded or not. Remembered:
    /// while folded the system doesn't report the fold, so it's learned the first time the
    /// app sees it unfolded.
    @AppStorage("deviceHasFoldingDisplay") private var hasFoldingDisplay = false

    var body: some View {
        tabs
        // Reset Everything starts the screens over too, like a new install.
        .id(store.resetCount)
        .environment(\.hasFoldingDisplay, hasFoldingDisplay)
        // "Added to Favorites", "Moved to Recently Deleted", and the like.
        .modifier(ToastOverlay())
        // Folding or unfolding the iPhone Duo changes the screen size; re-check whether the
        // app should be held in portrait (see AppDelegate).
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            AppDelegate.refreshSupportedOrientations()
        }
        // Watched rather than read once: the fold isn't reported yet when the app first lays
        // out, and isn't reported at all while folded.
        .onGeometryChange(for: Bool.self) { $0.hasFoldingDisplay } action: { isFoldable in
            if isFoldable { hasFoldingDisplay = true }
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

    /// Tabs along the bottom on iPhone. On a full-width iPad, one sidebar holds everything
    /// instead, like Music. Only on iPad: the unfolded iPhone Duo is wide too, but iOS shows
    /// that style there as a bare tab bar with no sidebar, which would hide the categories.
    @ViewBuilder
    private var tabs: some View {
        if horizontalSizeClass == .regular, UIDevice.current.userInterfaceIdiom == .pad {
            WordBankSidebarView()
        } else {
            compactTabs
        }
    }

    private var compactTabs: some View {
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

// MARK: - Toast

/// Shows the store's message in the middle of the screen for a couple of seconds, like the
/// system's own confirmations, with a haptic and a little shake. VoiceOver reads it out.
/// It never blocks touches.
private struct ToastOverlay: ViewModifier {
    @Environment(WordBankStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if let toast = store.toast {
                    ToastView(toast: toast)
                        .id(toast.id)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .scale(scale: 0.85).combined(with: .opacity)
                        )
                        .allowsHitTesting(false)
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.3), value: store.toast?.id)
            .sensoryFeedback(trigger: store.toast?.id) { _, newID in
                guard newID != nil, let toast = store.toast else { return nil }
                return toast.isPositive ? .success : .impact(weight: .medium)
            }
            .task(id: store.toast?.id) {
                guard let toast = store.toast else { return }
                AccessibilityNotification.Announcement(toast.message).post()
                // Long enough to read; VoiceOver users hear it straight away.
                try? await Task.sleep(for: .seconds(2.2))
                guard !Task.isCancelled, store.toast?.id == toast.id else { return }
                store.toast = nil
            }
    }
}

private struct ToastView: View {
    let toast: AppToast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Goes up once the toast appears, to shake it.
    @State private var shakes = 0

    var body: some View {
        // Read here, on the main actor; the animation closure below can't read the environment.
        let shakeAmount = reduceMotion ? 0.0 : 1.0
        return VStack(spacing: 10) {
            Image(systemName: toast.systemImage)
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(iconStyle)
                .symbolEffect(.bounce, value: shakes)
            Text(toast.message)
                .font(.headline)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .frame(minWidth: 180, maxWidth: 280)
        .adaptiveGlass(.regular, in: .rect(cornerRadius: 28))
        // A quick side-to-side shake as it appears, felt along with the haptic.
        .keyframeAnimator(initialValue: 0.0, trigger: shakes) { content, offset in
            // No shake with Reduce Motion.
            content.offset(x: offset * shakeAmount)
        } keyframes: { _ in
            CubicKeyframe(-7.0, duration: 0.06)
            CubicKeyframe(6.0, duration: 0.08)
            CubicKeyframe(-4.0, duration: 0.08)
            CubicKeyframe(2.0, duration: 0.07)
            CubicKeyframe(0.0, duration: 0.07)
        }
        .onAppear { shakes += 1 }
        .padding()
        .accessibilityHidden(true)
    }

    /// Stars are yellow; everything else uses the app's tint.
    private var iconStyle: AnyShapeStyle {
        toast.systemImage.hasPrefix("star") ? AnyShapeStyle(Color.yellow) : AnyShapeStyle(TintShapeStyle())
    }
}

#Preview {
    ContentView()
        .environment(WordBankStore())
}
