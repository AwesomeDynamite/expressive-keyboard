//
//  PrivacyAgreementView.swift
//  AAC-Keyboard
//
//  Shown the first time the app opens, before the setup guide: a short summary of how
//  Expressive Keyboard handles privacy, a link to the full policy, and an Agree button.
//

import SwiftUI

struct PrivacyAgreementView: View {
    /// Called when the person taps Agree.
    var onAgree: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 12) {
                        PrivacyIcon(size: 72)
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
                            symbol: "iphone",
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
        .adaptiveSafeAreaBar(edge: .bottom) { agreeButton }
        .interactiveDismissDisabled()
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

/// Apple's privacy icon: a white raised hand on a blue rounded square, like Privacy &
/// Security in the Settings app.
struct PrivacyIcon: View {
    @ScaledMetric private var scaledSize: CGFloat

    init(size: CGFloat = 29) {
        _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        Image(systemName: "hand.raised.fill")
            .font(.system(size: scaledSize * 0.56, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: scaledSize, height: scaledSize)
            .background(Color.blue.gradient, in: .rect(cornerRadius: scaledSize * 0.225, style: .continuous))
            .accessibilityHidden(true)
    }
}

#Preview {
    PrivacyAgreementView {}
}
