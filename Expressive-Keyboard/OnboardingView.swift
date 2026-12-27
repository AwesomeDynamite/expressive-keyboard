//
//  OnboardingView.swift
//  Expressive-Keyboard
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
        // One Continue button for the whole guide, pinned to the bottom like Apple's setup
        // screens. It sits below the pages rather than over them, so the pages scroll in the
        // space above it and nothing ever slides underneath.
        VStack(spacing: 0) {
            NavigationStack(path: $path) {
                page(.welcome)
                    .navigationDestination(for: Step.self) { page($0) }
            }
            controls
                .background(Color(.systemBackground))
        }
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
        .modifier(AlwaysVisibleScrollBar())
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
                    FeatureRow(symbol: "photo.on.rectangle", title: "Words with pictures", text: "Nearly 2,000 everyday words with ARASAAC pictograms, sorted into categories.", drawsInAfter: 0.45)
                    FeatureRow(symbol: "speaker.wave.2.fill", title: "Speaks out loud", text: "Hear each word as you tap it, or the whole sentence at once.", drawsInAfter: 0.60)
                    FeatureRow(symbol: "star.fill", title: "Favorites and phrases", text: "Keep the words and sentences you use most right at the front.", drawsInAfter: 0.75)
                    FeatureRow(symbol: "wifi.slash", title: "Works offline", text: "Everything built in works without the internet.", drawsInAfter: 0.90)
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
                    StepCard(number: 1, text: "Tap **Open Settings** below.", drawsInAfter: 0.45)
                    StepCard(number: 2, text: "Tap **Keyboards**.", drawsInAfter: 0.60)
                    StepCard(number: 3, text: "Turn on **Expressive Keyboard**.", drawsInAfter: 0.75)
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
                    StepCard(number: 1, text: "In the same **Keyboards** screen, tap **Expressive Keyboard**.", drawsInAfter: 0.45)
                    StepCard(number: 2, text: "Turn on **Allow Full Access**, then tap **Allow**.", drawsInAfter: 0.60)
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
                    .modifier(DrawsIn(delay: 0.15))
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
                    text: "Reads your whole sentence to pick the next words and predict what you'll say next.",
                    drawsInAfter: 0.45,
                    isOn: $store.settings.useAppleIntelligence
                )
                intelligenceToggle(
                    "Sentence Intelligence",
                    symbol: "text.bubble",
                    text: "Fixes the sentence you wrote, working out what you meant when words are missing or out of order.",
                    drawsInAfter: 0.60,
                    isOn: $store.settings.useQuickWording
                )
                intelligenceToggle(
                    "Phrase Playground",
                    symbol: "sparkles.rectangle.stack",
                    text: "Generate phrase ideas for any topic and keep the ones you like.",
                    drawsInAfter: 0.75,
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

    private func intelligenceToggle(_ title: LocalizedStringKey, symbol: String, text: LocalizedStringKey, drawsInAfter delay: Double, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(alignment: .top, spacing: 14) {
                GlowingSymbol(name: symbol, size: 24)
                    .modifier(DrawsIn(delay: delay))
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
                    FeatureRow(symbol: "star.fill", title: "Favorites", text: "In Word Bank, touch and hold any word and choose Add to Favorites. Favorites show first on the keyboard.", drawsInAfter: 0.45)
                    FeatureRow(symbol: "text.bubble.fill", title: "Phrases", text: "Save whole sentences like “I need a break” to say them with one tap.", drawsInAfter: 0.60)
                    FeatureRow(symbol: "plus.circle.fill", title: "Your own words", text: "Search Word Bank for a word you need. If it's not there, add it and pick a picture.", drawsInAfter: 0.75)
                    FeatureRow(symbol: "keyboard.badge.ellipsis.fill", title: "Customize", text: "Change button size, pictures, colors, and the speaking voice, with a live preview.", drawsInAfter: 0.90)
                    FeatureRow(symbol: "arrow.down.circle.fill", title: "More words", text: "Download thousands more pictograms from Settings › Download More Words.", drawsInAfter: 1.05)
            }
        }
    }

    // MARK: - Pieces

    /// A page title with an SF Symbol above it, or the app icon when no symbol is given.
    private func header(symbol: String? = nil, title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
            Group {
                if let symbol {
                    DrawnSymbol(name: symbol, size: headerSymbolSize)
                } else {
                    // A picture of the app icon (exported from KeyboardAppIcon.icon, with
                    // light and dark versions). The rounded shape is part of the image.
                    Image("AppIconImage")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 96, height: 96)
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                        .modifier(PopIn())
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
    /// Seconds after the page appears to draw the number in; `nil` shows it at once.
    var drawsInAfter: Double?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "\(number).circle.fill")
                .font(.title2)
                .foregroundStyle(.tint)
                .modifier(DrawsIn(delay: drawsInAfter))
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
    /// Seconds after the page appears to draw the icon in; `nil` shows it at once.
    var drawsInAfter: Double?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .modifier(DrawsIn(delay: drawsInAfter))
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

// MARK: - Animation

/// Draws a symbol in, stroke by stroke, like the icons on iPhone's own setup screens
/// (symbols without drawing data fade in instead). Only icons move; text stays put. With
/// Reduce Motion, or with no delay, the symbol is simply shown.
private struct DrawsIn: ViewModifier {
    let delay: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    func body(content: Content) -> some View {
        if let delay, !reduceMotion {
            content
                .symbolEffect(.drawOff, isActive: !isDrawn)
                .task {
                    guard !isDrawn else { return }
                    try? await Task.sleep(for: .seconds(delay))
                    isDrawn = true
                }
        } else {
            content
        }
    }
}

/// The welcome page's app icon: grows into place with a little bounce.
/// A scroll bar that stays on screen, so it's always clear when a page has more below.
/// iOS fades its own scroll indicator out after scrolling (SwiftUI's `.visible` still
/// auto-hides), so this draws one from the scroll position instead. It appears only on pages
/// that are taller than the screen.
private struct AlwaysVisibleScrollBar: ViewModifier {
    @State private var geometry: ScrollGeometry?

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, new in
                geometry = new
            }
            .overlay(alignment: .topTrailing) {
                if let bar = bar {
                    Capsule()
                        .fill(.secondary)
                        .frame(width: 4, height: bar.height)
                        .offset(y: bar.y)
                        .padding(.trailing, 3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    /// The bar's height and position, or nil when the page fits without scrolling.
    private var bar: (height: CGFloat, y: CGFloat)? {
        guard let geometry else { return nil }
        let insets = geometry.contentInsets
        let track = geometry.containerSize.height - insets.top - insets.bottom
        let content = geometry.contentSize.height
        guard track > 0, content > track + 8 else { return nil }
        let height = max(36, track * track / content)
        let scrolled = geometry.contentOffset.y + insets.top
        let progress = min(max(scrolled / (content - track), 0), 1)
        return (height, insets.top + progress * (track - height))
    }
}

private struct PopIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isShown || reduceMotion ? 1 : 0.6)
            .opacity(isShown ? 1 : 0)
            .onAppear {
                withAnimation(.spring(duration: 0.7, bounce: 0.35).delay(0.1)) { isShown = true }
            }
    }
}

/// A page's big symbol, drawn in as the page appears.
private struct DrawnSymbol: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size))
            .foregroundStyle(.tint)
            .symbolRenderingMode(.hierarchical)
            .modifier(DrawsIn(delay: 0.15))
    }
}
