//
//  PrivacyAgreementView.swift
//  Expressive-Keyboard
//
//  Shown the first time the app opens, before the setup guide: a short summary of how
//  Expressive Keyboard handles privacy, a link to the full policy, and an Agree button.
//

import SwiftUI

struct PrivacyAgreementView: View {
    /// Called when the person taps Agree.
    var onAgree: () -> Void

    /// The hand symbol's size, growing with the person's text size.
    @ScaledMetric(relativeTo: .largeTitle) private var headerSymbolSize: CGFloat = 56
    /// Whether the iPhone Duo is open right now, so "Stays on your device" shows it open
    /// or closed. Updates as it's folded or unfolded.
    @State private var isUnfolded = false

    var body: some View {
        // The Agree button sits below the scrolling summary rather than over it, like the
        // setup guide's Continue button, so nothing ever slides underneath it.
        VStack(spacing: 0) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 28) {
                        VStack(spacing: 12) {
                            Image(systemName: "hand.raised.fill")
                                .font(.system(size: headerSymbolSize))
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            Text("Your Privacy")
                                .font(.largeTitle.bold())
                                .multilineTextAlignment(.center)
                                .accessibilityAddTraits(.isHeader)
                            Text("Expressive Keyboard is built so that what you say stays with you.")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 24)

                        VStack(alignment: .leading, spacing: 20) {
                            FeatureRow(
                                symbol: KeyboardGuidePlatform.current.symbolName(isUnfolded: isUnfolded),
                                title: "Stays on your device",
                                text: "Your words, pictures, photos, and settings are saved only on this device."
                            )
                            FeatureRow(
                                symbol: "text.word.spacing",
                                title: "Private predictions",
                                text: "The keyboard learns the words and sentences you use to predict what's next. What it learns stays on this device and is never uploaded."
                            )
                            FeatureRow(
                                symbol: "eye.slash",
                                title: "No tracking",
                                text: "No accounts, ads, or analytics. Nothing you type is collected or sent anywhere."
                            )
                            FeatureRow(
                                symbol: "magnifyingglass",
                                title: "Internet only when you ask",
                                text: "Searching for or downloading pictograms sends only the search word to ARASAAC."
                            )
                        }

                        Link(destination: SettingsView.privacyPolicyURL) {
                            Label("Read the Privacy Policy", systemImage: "arrow.up.right.square")
                                .font(.body.weight(.semibold))
                        }
                        .accessibilityIdentifier("agreementPrivacyPolicyLink")
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom)
                    .frame(maxWidth: 600)
                    .frame(maxWidth: .infinity)
                }
                .navigationBarTitleDisplayMode(.inline)
            }
            agreeButton
                .background(Color(.systemBackground))
        }
        .interactiveDismissDisabled()
        // Open, the iPhone Duo shows the big inner screen (600 pt or more on its short side,
        // like the keyboard checks; the outer one is 466 pt), or the fold runs through it.
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.crossesDisplayDivision || min(proxy.size.width, proxy.size.height) >= 600
        } action: { isUnfolded = $0 }
    }

    private var agreeButton: some View {
        VStack(spacing: 8) {
            Text("By tapping Agree, you agree to the Privacy Policy.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: onAgree) {
                Text("Agree")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .adaptiveGlassButtonStyle(prominent: true)
            .controlSize(.large)
            .accessibilityIdentifier("privacyAgree")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    PrivacyAgreementView {}
}
