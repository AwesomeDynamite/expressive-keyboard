//
//  OnboardingView.swift
//  AAC-Keyboard
//
//  The step-by-step guide shown the first time the app opens: what the app does, how to
//  add the keyboard, why Full Access helps, a field to try it, a diagram of the keyboard,
//  the On-Device AI features (only on devices that support Apple Intelligence), a few
//  tips, and how to get around the app.
//  It can be opened again from Settings › Keyboard Setup Guide.
//

import SwiftUI

struct OnboardingView: View {
    /// Called when the person finishes or skips the guide.
    var onFinish: () -> Void

    private enum Step: Int, CaseIterable, Hashable {
        case welcome, addKeyboard, fullAccess, tryIt, keyboardTour, intelligence, tips, gettingAround
    }

    /// The pages pushed after the welcome page, like any navigation stack, so the person
    /// gets the system Back button and can swipe back.
    @State private var path: [Step] = []
    @State private var testText = ""
    @FocusState private var isTestFieldFocused: Bool
    @Environment(\.openURL) private var openURL
    @Environment(WordBankStore.self) private var store
    /// Checked once, so the steps don't change while the guide is open.
    @State private var aiStatus = PredictionRanker.status
    /// The page symbols' size, growing with the person's text size.
    @ScaledMetric(relativeTo: .largeTitle) private var headerSymbolSize: CGFloat = 56

    private var step: Step { path.last ?? .welcome }
    /// The Apple Intelligence page shows only where Apple Intelligence can work.
    private var steps: [Step] {
        let showsIntelligence = [.available, .turnedOff, .notReady].contains(aiStatus)
        return Step.allCases.filter { $0 != .intelligence || showsIntelligence }
    }
    private var stepIndex: Int { steps.firstIndex(of: step) ?? 0 }
    private var isLastStep: Bool { step == steps.last }

    var body: some View {
        NavigationStack(path: $path) {
            page(.welcome)
                .navigationDestination(for: Step.self) { page($0) }
        }
        // One Continue button for the whole guide, pinned to the bottom like Apple's setup screens.
        .adaptiveSafeAreaBar(edge: .bottom) { controls }
        .interactiveDismissDisabled()
    }

    // MARK: - Pages

    private func page(_ step: Step) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                switch step {
                case .welcome: welcome
                case .addKeyboard: addKeyboard
                case .fullAccess: fullAccess
                case .tryIt: tryIt
                case .keyboardTour: keyboardTour
                case .intelligence: intelligence
                case .tips: tips
                case .gettingAround: gettingAround
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if step != steps.last {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Skip") { onFinish() }
                        .accessibilityIdentifier("onboardingSkip")
                }
            }
        }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            header(
                title: "Welcome to Expressive Keyboard",
                subtitle: "Talk by tapping words and pictures. Each tap types a word, and the keyboard can say it out loud."
            )
            VStack(alignment: .leading, spacing: 20) {
                    FeatureRow(symbol: "photo.on.rectangle", title: "Words with pictures", text: "Nearly 2,000 everyday words with ARASAAC pictograms, sorted into categories.")
                    FeatureRow(symbol: "speaker.wave.2.fill", title: "Speaks out loud", text: "Hear each word as you tap it, or the whole sentence at once.")
                    FeatureRow(symbol: "star.fill", title: "Favorites and phrases", text: "Keep the words and sentences you use most right at the front.")
                    FeatureRow(symbol: "wifi.slash", title: "Works offline", text: "Everything built in works without the internet.")
            }
        }
    }

    private var addKeyboard: some View {
        VStack(spacing: 20) {
            header(
                symbol: "plus.rectangle.on.rectangle",
                title: "Add the Keyboard",
                subtitle: "Expressive Keyboard works in any app once it's added in Settings."
            )
            VStack(alignment: .leading, spacing: 20) {
                    StepCard(number: 1, text: "Tap **Open Settings** below.")
                    StepCard(number: 2, text: "Tap **Keyboards**.")
                    StepCard(number: 3, text: "Turn on **Expressive Keyboard**.")
            }
            openSettingsButton
            Text("You can also go to **Settings › General › Keyboard › Keyboards › Add New Keyboard…** and choose Expressive Keyboard.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var fullAccess: some View {
        VStack(spacing: 20) {
            header(
                symbol: "speaker.wave.2.bubble.fill",
                title: "Turn On Full Access",
                subtitle: "Full Access lets the keyboard speak words out loud and tap gently when you press a key."
            )
            VStack(alignment: .leading, spacing: 20) {
                    StepCard(number: 1, text: "In the same **Keyboards** screen, tap **Expressive Keyboard**.")
                    StepCard(number: 2, text: "Turn on **Allow Full Access**, then tap **Allow**.")
            }
            openSettingsButton
            Label {
                Text("Expressive Keyboard doesn't collect or send anything you type. It works without Full Access too, just without speech and haptics.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.tint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var tryIt: some View {
        VStack(spacing: 20) {
            header(
                symbol: "globe",
                title: "Try It Out",
                subtitle: "Tap the box below, then tap the globe key until Expressive Keyboard appears. You can also touch and hold the globe key and pick it from the list."
            )
            TextField("Type here with Expressive Keyboard", text: $testText, axis: .vertical)
                .lineLimit(3...6)
                .focused($isTestFieldFocused)
                .padding(14)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
                .accessibilityIdentifier("onboardingTestField")
            Text("Don't see it? Go back a step and make sure Expressive Keyboard is turned on in Settings.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var keyboardTour: some View {
        VStack(spacing: 20) {
            header(
                symbol: "keyboard",
                title: "How the Keyboard Works",
                subtitle: "What each part of Expressive Keyboard does."
            )
            KeyboardGuideDiagram(showsIntelligence: [.available, .turnedOff, .notReady].contains(aiStatus))
        }
    }

    private var gettingAround: some View {
        VStack(spacing: 20) {
            header(
                symbol: "map.fill",
                title: "Getting Around",
                subtitle: "Where to find everything in the app."
            )
            AppNavigationGuide()
        }
    }

    private var intelligence: some View {
        @Bindable var store = store
        return VStack(spacing: 20) {
            VStack(spacing: 10) {
                GlowingSymbol(name: "sparkles", size: headerSymbolSize)
                Text("On-Device AI")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Powered by on-device models via Apple Intelligence")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 8)
            VStack(alignment: .leading, spacing: 20) {
                intelligenceToggle(
                    "Prediction Intelligence",
                    symbol: "text.word.spacing",
                    text: "Picks the most natural next words by understanding your whole sentence.",
                    isOn: $store.settings.useAppleIntelligence
                )
                intelligenceToggle(
                    "Sentence Intelligence",
                    symbol: "text.bubble",
                    text: "Turns a few tapped words into complete, well-written sentences that use your own words.",
                    isOn: $store.settings.useQuickWording
                )
                intelligenceToggle(
                    "Phrase Playground",
                    symbol: "sparkles.rectangle.stack",
                    text: "Generate phrase ideas for any topic and keep the ones you like.",
                    isOn: $store.settings.usePhrasePlayground
                )
            }
            if aiStatus != .available {
                Text(aiStatus.explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Text("Some features may generate unexpected results. You can change them any time in Settings › On-Device AI.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func intelligenceToggle(_ title: LocalizedStringKey, symbol: String, text: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(alignment: .top, spacing: 14) {
                GlowingSymbol(name: symbol, size: 24)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var tips: some View {
        VStack(spacing: 20) {
            header(
                symbol: "lightbulb.fill",
                title: "A Few Tips",
                subtitle: "Make Expressive Keyboard your own."
            )
            VStack(alignment: .leading, spacing: 20) {
                    FeatureRow(symbol: "star.fill", title: "Favorites", text: "In Word Bank, touch and hold any word and choose Add to Favorites. Favorites show first on the keyboard.")
                    FeatureRow(symbol: "text.bubble.fill", title: "Phrases", text: "Save whole sentences like “I need a break” to say them with one tap.")
                    FeatureRow(symbol: "plus.circle.fill", title: "Your own words", text: "Search Word Bank for a word you need. If it's not there, add it and pick a picture.")
                    FeatureRow(symbol: "keyboard.badge.ellipsis.fill", title: "Customize", text: "Change button size, pictures, colors, and the speaking voice, with a live preview.")
                    FeatureRow(symbol: "arrow.down.circle.fill", title: "More words", text: "Download thousands more pictograms from Settings › Download More Words.")
            }
        }
    }

    // MARK: - Pieces

    /// A page title with an SF Symbol above it, or the app icon when no symbol is given.
    private func header(symbol: String? = nil, title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
            Group {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: headerSymbolSize))
                        .foregroundStyle(.tint)
                        .symbolRenderingMode(.hierarchical)
                } else {
                    // A picture of the app icon (exported from KeyboardAppIcon.icon, with
                    // light and dark versions). The rounded shape is part of the image.
                    Image("AppIconImage")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 96, height: 96)
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                }
            }
            .accessibilityHidden(true)
            Text(title)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var openSettingsButton: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        } label: {
            Label("Open Settings", systemImage: "gear")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .adaptiveGlassButtonStyle()
    }

    /// The Continue / Get Started button.
    private var controls: some View {
        VStack {
            Button {
                if isLastStep {
                    onFinish()
                } else {
                    move(by: 1)
                }
            } label: {
                Text(isLastStep ? "Get Started" : "Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .adaptiveGlassButtonStyle(prominent: true)
            .controlSize(.large)
            .accessibilityIdentifier("onboardingContinue")
            // Tells VoiceOver where the person is, since there are no page dots.
            .accessibilityHint("Step \(stepIndex + 1) of \(steps.count)")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
    }

    private func move(by offset: Int) {
        isTestFieldFocused = false
        let index = stepIndex + offset
        if steps.indices.contains(index) {
            path.append(steps[index])
        }
    }
}

/// A numbered instruction.
private struct StepCard: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "\(number).circle.fill")
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityLabel("Step \(number)")
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// An icon with a short title and explanation.
struct FeatureRow: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    OnboardingView {}
        .environment(WordBankStore())
}

/// An SF Symbol in the On-Device AI colors with a soft glow behind it that slowly breathes
/// (still with Reduce Motion).
struct GlowingSymbol: View {
    let name: String
    /// A fixed point size, or `nil` to use the surrounding font (for list-row icons).
    var size: CGFloat?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBright = false

    var body: some View {
        let gradient = LinearGradient(colors: AppleIntelligenceText.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        let font = size.map { Font.system(size: $0) }
        Image(systemName: name)
            .font(font)
            .foregroundStyle(gradient)
            .background {
                Image(systemName: name)
                    .font(font)
                    .foregroundStyle(gradient)
                    .blur(radius: (size ?? 17) * 0.3)
                    .opacity(isBright ? 0.9 : 0.5)
            }
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { isBright = true }
            }
    }
}
