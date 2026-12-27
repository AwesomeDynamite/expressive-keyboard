//
//  Expressive_KeyboardApp.swift
//  Expressive-Keyboard
//
//  Created by Alexander Bindas on 12/18/26.
//

import SwiftUI
import UIKit

@main
struct Expressive_KeyboardApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: WordBankStore

    init() {
        let store = WordBankStore()
        let arguments = ProcessInfo.processInfo.arguments
        // Launch options for the UI tests: start from a fresh install, and optionally skip
        // the first-launch setup guide.
        if arguments.contains("-resetForUITests") {
            store.resetEverything()
            UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding")
            UserDefaults.standard.removeObject(forKey: "hasAgreedToPrivacyPolicy")
        }
        if arguments.contains("-skipOnboarding") {
            UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
            UserDefaults.standard.set(true, forKey: "hasAgreedToPrivacyPolicy")
        }
        _store = State(initialValue: store)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
        }
    }
}

/// Keeps the app in portrait on iPhone-sized screens: every iPhone, and the iPhone Duo's
/// outer screen when it's folded. The unfolded iPhone Duo (and iPad) can rotate freely.
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Screens whose short side is narrower than this are phone screens. Phones are at most
    /// about 440 pt across; the unfolded iPhone Duo and every iPad are well over 600 pt.
    static let phoneScreenShortSide: CGFloat = 500

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        // Before the window exists (at launch), go by the scene being launched.
        let scene = window?.windowScene
            ?? application.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let scene else { return .portrait }
        // Measure the whole display, not the window, so a narrow window in iPad
        // multitasking isn't mistaken for a phone.
        let display = scene.screen.bounds.size
        let isPhoneScreen = scene.traitCollection.userInterfaceIdiom == .phone
            && min(display.width, display.height) < Self.phoneScreenShortSide
        return isPhoneScreen ? .portrait : .all
    }

    /// Asks every window to check its allowed orientations again, e.g. after the
    /// iPhone Duo is folded or unfolded and the app moves to the other screen.
    static func refreshSupportedOrientations() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }
}
