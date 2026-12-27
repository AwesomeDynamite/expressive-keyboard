//
//  CustomizeView.swift
//  Expressive-Keyboard
//
//  Change how the keyboard looks, types, sounds, and feels, with a live preview pinned
//  at the top so every change shows up right away.
//

import SwiftUI
import AVFoundation

struct CustomizeView: View {
    @Environment(WordBankStore.self) private var store

    @State private var synthesizer = AVSpeechSynthesizer()
    /// Kept across updates so the preview stays on the page you picked (like the 123 page)
    /// while you change settings.
    @State private var previewState = KeyboardState(bank: .standard, settings: KeyboardSettings())
    /// Height of the whole screen, used to keep the preview from crowding out the settings.
    @State private var availableHeight: CGFloat = .infinity
    /// The width the preview has to fit in, measured on layout.
    @State private var previewWidth: CGFloat = 0
    /// iPhone Duo: its inner and outer screens each have their own keyboard height and button
    /// size. This is which one the Size controls (and the preview) show; it starts on the
    /// screen the app is on.
    @State private var editsInnerScreen = false
    @Environment(\.hasFoldingDisplay) private var hasFoldingDisplay

    /// The settings for the screen being edited (the usual ones on every other device).
    private var shownSettings: KeyboardSettings {
        store.settings.forScreen(isInner: editsInnerScreen)
    }

    /// The preview shows at the real keyboard height when it fits, but never takes more than
    /// about 45% of the screen, so the settings stay reachable on small screens such as the
    /// folded iPhone Duo.
    private var previewHeight: CGFloat {
        min(shownSettings.keyboardHeight, max(availableHeight * 0.45, 200))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                preview
                settingsForm
            }
            .navigationTitle("Customize")
            .modifier(TabTitleDisplayMode())
            // Keep the preview's words and settings in step with the app.
            .onChange(of: store.bank, initial: true) { _, bank in
                previewState.bank = bank
            }
            .onChange(of: shownSettings, initial: true) { _, settings in
                previewState.settings = settings
            }
            // iPhone Duo: start on the screen the app is on (only the inner one has a fold).
            .onGeometryChange(for: Bool.self) { $0.hasFoldingDisplay } action: { isInner in
                editsInnerScreen = isInner
            }
            // Show the same keys the real keyboard has on this device: iPad has the globe and
            // hide keyboard keys; iPhone Duo and iPhones with a Home button have the globe key;
            // iPhones with Face ID have neither (their globe sits below the keyboard).
            .onAppear {
                let platform = KeyboardGuidePlatform.current
                previewState.showsDismissKey = platform.showsDismissKey
                previewState.showsGlobeKey = platform.showsGlobeKey
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                availableHeight = height
            }
        }
    }

    /// How wide the real keyboard is on iPhone: the full width of the app's window. On iPad
    /// the preview is already wide enough, so it isn't scaled.
    private static var keyboardWidth: CGFloat? {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return nil }
        return UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.bounds.width
    }

    /// The keyboard as it will look, pinned above the settings.
    private var preview: some View {
        VStack(spacing: 4) {
            // The preview has margins, so it's narrower than the real keyboard. Lay the keyboard
            // out at the real keyboard's width and scale it down to fit, so it shows the same
            // keys (a narrower keyboard drops the speaker key to make room).
            let width = max(previewWidth, Self.keyboardWidth ?? previewWidth)
            let scale = previewWidth > 0 && width > 0 ? previewWidth / width : 1
            Color.clear
                .frame(height: previewHeight)
                .frame(maxWidth: 900)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { previewWidth = $0 }
                .overlay {
                    AACKeyboardView(state: previewState, actions: .preview)
                        .frame(width: width, height: previewHeight / scale)
                        .scaleEffect(scale)
                }
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
                .clipShape(.rect(cornerRadius: 16))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Keyboard preview")
            Text(previewHeight < shownSettings.keyboardHeight
                 ? "Preview is shortened to fit. Changes show the next time the keyboard opens."
                 : "Changes show the next time the keyboard opens.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    /// The keyboard height for the screen being edited. The inner screen follows the outer
    /// one until it's changed.
    private var keyboardHeight: Binding<Double> {
        Binding(
            get: { shownSettings.keyboardHeight },
            set: { height in
                if editsInnerScreen {
                    store.settings.innerKeyboardHeight = height
                } else {
                    store.settings.keyboardHeight = height
                }
            }
        )
    }

    /// The button size for the screen being edited.
    private var tileSize: Binding<KeyboardSettings.TileSize> {
        Binding(
            get: { shownSettings.tileSize },
            set: { size in
                if editsInnerScreen {
                    store.settings.innerTileSize = size
                } else {
                    store.settings.tileSize = size
                }
            }
        )
    }

    private var settingsForm: some View {
        @Bindable var store = store

        return Form {
            Section {
                if hasFoldingDisplay {
                    Picker("Screen", selection: $editsInnerScreen) {
                        Text("Outer Screen").tag(false)
                        Text("Inner Screen").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                VStack(alignment: .leading) {
                    // Wraps onto two lines at large text sizes or on narrow screens.
                    ViewThatFits(in: .horizontal) {
                        LabeledContent("Keyboard Height", value: "\(Int(shownSettings.keyboardHeight)) pt")
                        VStack(alignment: .leading) {
                            Text("Keyboard Height")
                            Text("\(Int(shownSettings.keyboardHeight)) pt")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Slider(
                        value: keyboardHeight,
                        in: KeyboardSettings.heightRange(for: store.deviceKind),
                        step: 10
                    ) {
                        Text("Keyboard Height")
                    } minimumValueLabel: {
                        Image(systemName: "rectangle.compress.vertical")
                    } maximumValueLabel: {
                        Image(systemName: "rectangle.expand.vertical")
                    }
                }

                Picker("Button Size", selection: tileSize) {
                    ForEach(KeyboardSettings.TileSize.allCases) { size in
                        Text(size.title)
                            .accessibilityLabel(size.accessibilityName)
                            .tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("buttonSizePicker")
            } header: {
                Text("Size")
            } footer: {
                if hasFoldingDisplay {
                    Text("The inner and outer screens each keep their own keyboard height and button size. The keyboard switches when you fold or unfold.")
                }
            }

            Section("Buttons") {
                Toggle("Show Pictures", isOn: $store.settings.showSymbols)
                Toggle("Show Words", isOn: $store.settings.showLabels)
                Toggle("Color-Code by Word Type", isOn: $store.settings.colorCoding)
            }

            Section {
                Toggle("Capitalize Sentences", isOn: $store.settings.autoCapitalize)
                Toggle("Predict Next Word", isOn: $store.settings.showPredictions)
            } header: {
                Text("Typing")
            } footer: {
                Text("Suggests likely next words above the keyboard and learns from the words and sentences you type. Everything it learns stays on this device and is never uploaded.")
            }


            Section {
                Toggle("Speak Words When Tapped", isOn: $store.settings.speakWords)

                VStack(alignment: .leading) {
                    Text("Speaking Speed")
                    Slider(
                        value: $store.settings.speechRate,
                        in: Double(AVSpeechUtteranceMinimumSpeechRate)...Double(AVSpeechUtteranceMaximumSpeechRate) * 0.75
                    ) {
                        Text("Speaking Speed")
                    } minimumValueLabel: {
                        Image(systemName: "tortoise")
                    } maximumValueLabel: {
                        Image(systemName: "hare")
                    }
                }

                NavigationLink {
                    VoicePickerView()
                } label: {
                    LabeledContent("Voice", value: VoicePickerView.name(of: store.settings))
                }
                .accessibilityIdentifier("voicePicker")

                Button("Test Voice", systemImage: "play.fill") {
                    synthesizer.stopSpeaking(at: .immediate)
                    synthesizer.speak(SpeechHelper.utterance(for: "Hi! This is how I sound.", settings: store.settings))
                }
                // A plain row button, like other actions in a settings list.
            } header: {
                Text("Speech")
            } footer: {
                Text("Speech in the keyboard needs Allow Full Access turned on.")
            }

            Section {
                Picker("Hold to Select", selection: $store.settings.holdDuration) {
                    ForEach(KeyboardSettings.holdDurationChoices, id: \.self) { seconds in
                        Text(Self.durationName(seconds)).tag(seconds)
                    }
                }
                .accessibilityIdentifier("holdDurationPicker")
                Picker("Ignore Repeated Taps", selection: $store.settings.ignoreRepeatDuration) {
                    ForEach(KeyboardSettings.ignoreRepeatChoices, id: \.self) { seconds in
                        Text(Self.durationName(seconds)).tag(seconds)
                    }
                }
                .accessibilityIdentifier("ignoreRepeatPicker")
            } header: {
                Text("Touch")
            } footer: {
                Text("Hold to Select types a word only after you keep your finger on it this long, so brushing a button doesn't type it. Ignore Repeated Taps skips extra taps that come right after one, which helps with tremors.")
            }

            Section {
                Toggle("Haptic Feedback", isOn: $store.settings.hapticFeedback)
            } header: {
                Text("Feel")
            } footer: {
                Text("A light tap on every key press, like the system keyboard. Needs Allow Full Access.")
            }
        }
    }

    /// "Off", or a short duration like "0.5 sec", in the person's language.
    private static func durationName(_ seconds: Double) -> String {
        guard seconds > 0 else { return String(localized: "Off") }
        return Measurement(value: seconds, unit: UnitDuration.seconds)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }

}

// MARK: - Voice

/// Every voice the keyboard can speak with: the person's own Personal Voice, the standard
/// and downloaded voices for their language, and the fun voices VoiceOver offers too.
/// Tapping a voice picks it and plays a sample.
struct VoicePickerView: View {
    @Environment(WordBankStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var synthesizer = AVSpeechSynthesizer()
    @State private var personalVoiceStatus = AVSpeechSynthesizer.personalVoiceAuthorizationStatus
    /// Read when the page opens and again after Personal Voice is allowed, which adds voices.
    @State private var allVoices = AVSpeechSynthesisVoice.speechVoices()

    private var personalVoices: [AVSpeechSynthesisVoice] {
        allVoices.filter { $0.voiceTraits.contains(.isPersonalVoice) }
    }

    /// The person's language, best quality first, then by name.
    private var languageVoices: [AVSpeechSynthesisVoice] {
        let language = String(AVSpeechSynthesisVoice.currentLanguageCode().prefix(2))
        return allVoices
            .filter { $0.language.hasPrefix(language) && !$0.voiceTraits.contains(.isPersonalVoice) }
            .sorted {
                if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
                return $0.name < $1.name
            }
    }

    private var standardVoices: [AVSpeechSynthesisVoice] {
        languageVoices.filter { !$0.voiceTraits.contains(.isNoveltyVoice) }
    }

    private var funVoices: [AVSpeechSynthesisVoice] {
        languageVoices.filter { $0.voiceTraits.contains(.isNoveltyVoice) }
    }

    var body: some View {
        List {
            personalVoiceSection

            Section {
                row(title: "System Default", subtitle: nil, identifier: nil, isPersonal: false)
                ForEach(standardVoices, id: \.identifier) { voice in
                    row(for: voice)
                }
            } header: {
                Text("Voices")
            } footer: {
                Text("Download more natural-sounding Enhanced and Premium voices in Settings › Accessibility › Spoken Content › Voices.")
            }

            if !funVoices.isEmpty {
                Section("Fun Voices") {
                    ForEach(funVoices, id: \.identifier) { voice in
                        row(for: voice)
                    }
                }
            }
        }
        .navigationTitle("Voice")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            personalVoiceStatus = AVSpeechSynthesizer.personalVoiceAuthorizationStatus
            allVoices = AVSpeechSynthesisVoice.speechVoices()
        }
        .onDisappear {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    @ViewBuilder
    private var personalVoiceSection: some View {
        switch personalVoiceStatus {
        case .unsupported:
            EmptyView()
        case .authorized:
            Section {
                if personalVoices.isEmpty {
                    Text("No Personal Voice yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(personalVoices, id: \.identifier) { voice in
                        row(for: voice)
                    }
                }
            } header: {
                Text("Personal Voice")
            } footer: {
                Text("Make a Personal Voice in Settings › Accessibility › Personal Voice. The first time the keyboard speaks with it, it asks for permission too.")
            }
        case .denied:
            Section {
                Button("Open Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            } header: {
                Text("Personal Voice")
            } footer: {
                Text("To speak with your Personal Voice, allow Expressive Keyboard in Settings › Accessibility › Personal Voice.")
            }
        default:
            Section {
                Button("Use Personal Voice", systemImage: "person.wave.2.fill") {
                    Task {
                        personalVoiceStatus = await AVSpeechSynthesizer.requestPersonalVoiceAuthorization()
                        allVoices = AVSpeechSynthesisVoice.speechVoices()
                    }
                }
            } header: {
                Text("Personal Voice")
            } footer: {
                Text("Speak with a voice that sounds like you. Make one in Settings › Accessibility › Personal Voice.")
            }
        }
    }

    private func row(for voice: AVSpeechSynthesisVoice) -> some View {
        row(
            title: voice.name,
            subtitle: Self.qualityName(voice.quality),
            identifier: voice.identifier,
            isPersonal: voice.voiceTraits.contains(.isPersonalVoice)
        )
    }

    private func row(title: String, subtitle: String?, identifier: String?, isPersonal: Bool) -> some View {
        let isChosen = store.settings.voiceIdentifier == identifier
        return Button {
            store.settings.voiceIdentifier = identifier
            store.settings.usesPersonalVoice = isPersonal
            synthesizer.stopSpeaking(at: .immediate)
            synthesizer.speak(SpeechHelper.utterance(for: String(localized: "Hi! This is how I sound."), settings: store.settings))
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title)
                        .foregroundStyle(Color.primary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isChosen {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityHint("Plays a sample")
    }

    private static func qualityName(_ quality: AVSpeechSynthesisVoiceQuality) -> String? {
        switch quality {
        case .premium: String(localized: "Premium")
        case .enhanced: String(localized: "Enhanced")
        default: nil
        }
    }

    /// The chosen voice's name for the Customize row, or "System Default".
    static func name(of settings: KeyboardSettings) -> String {
        guard let identifier = settings.voiceIdentifier,
              let voice = AVSpeechSynthesisVoice(identifier: identifier) else {
            return String(localized: "System Default")
        }
        return voice.name
    }
}

#Preview {
    CustomizeView()
        .environment(WordBankStore())
}

#Preview("Voice") {
    NavigationStack {
        VoicePickerView()
    }
    .environment(WordBankStore())
}

/// The title style for the Customize and Settings tabs. Small on wide screens (iPad, the
/// unfolded iPhone Duo). On phone-width screens Settings is large like Word Bank; Customize
/// stays small (a large title looks odd above its keyboard preview) except on the folded
/// iPhone Duo, where all three tab titles match.
struct TabTitleDisplayMode: ViewModifier {
    /// Large on every phone-width screen, not just the folded iPhone Duo.
    var largeOnPhones = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.hasFoldingDisplay) private var hasFoldingDisplay

    func body(content: Content) -> some View {
        let isLarge = horizontalSizeClass == .compact && (largeOnPhones || hasFoldingDisplay)
        content
            .navigationBarTitleDisplayMode(isLarge ? .large : .inline)
    }
}

extension EnvironmentValues {
    /// True on a phone with a folding display (iPhone Duo), folded or not. Set once at the
    /// app's root (ContentView), so screens know it from their first appearance.
    @Entry var hasFoldingDisplay = false
}
