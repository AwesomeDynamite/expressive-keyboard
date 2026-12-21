//
//  CustomizeView.swift
//  AAC-Keyboard
//
//  Change how the keyboard looks, types, sounds, and feels, with a live preview pinned
//  at the top so every change shows up right away.
//

import SwiftUI
import AVFoundation

struct CustomizeView: View {
    @Environment(WordBankStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    /// Whether this device supports Apple Intelligence, checked again when the app comes
    /// back (the person may have turned it on in Settings).
    @State private var aiStatus = PredictionRanker.status

    @State private var synthesizer = AVSpeechSynthesizer()
    /// Kept across updates so the preview stays on the page you picked (like the 123 page)
    /// while you change settings.
    @State private var previewState = KeyboardState(bank: .standard, settings: KeyboardSettings())
    /// Height of the whole screen, used to keep the preview from crowding out the settings.
    @State private var availableHeight: CGFloat = .infinity

    /// The preview shows at the real keyboard height when it fits, but never takes more than
    /// about 45% of the screen, so the settings stay reachable on small screens such as the
    /// folded iPhone Duo.
    private var previewHeight: CGFloat {
        min(store.settings.keyboardHeight, max(availableHeight * 0.45, 200))
    }

    /// Voices for the person's current language, best quality first.
    private var voices: [AVSpeechSynthesisVoice] {
        let language = String(AVSpeechSynthesisVoice.currentLanguageCode().prefix(2))
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) }
            .sorted {
                if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
                return $0.name < $1.name
            }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                preview
                settingsForm
            }
            .navigationTitle("Customize")
            .navigationBarTitleDisplayMode(.inline)
            // Keep the preview's words and settings in step with the app.
            .onChange(of: store.bank, initial: true) { _, bank in
                previewState.bank = bank
            }
            .onChange(of: store.settings, initial: true) { _, settings in
                previewState.settings = settings
            }
            .onChange(of: horizontalSizeClass, initial: true) { _, sizeClass in
                // Show the iPad's hide keyboard key in the preview on iPad.
                previewState.showsDismissKey = sizeClass == .regular
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { aiStatus = PredictionRanker.status }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                availableHeight = height
            }
        }
    }

    /// The keyboard as it will look, pinned above the settings.
    private var preview: some View {
        VStack(spacing: 4) {
            AACKeyboardView(state: previewState, actions: .preview)
                .frame(height: previewHeight)
                .frame(maxWidth: 900)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
                .clipShape(.rect(cornerRadius: 16))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Keyboard preview")
            Text(previewHeight < store.settings.keyboardHeight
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

    private var settingsForm: some View {
        @Bindable var store = store

        return Form {
            Section("Size") {
                VStack(alignment: .leading) {
                    // Wraps onto two lines at large text sizes or on narrow screens.
                    ViewThatFits(in: .horizontal) {
                        LabeledContent("Keyboard Height", value: "\(Int(store.settings.keyboardHeight)) pt")
                        VStack(alignment: .leading) {
                            Text("Keyboard Height")
                            Text("\(Int(store.settings.keyboardHeight)) pt")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Slider(
                        value: $store.settings.keyboardHeight,
                        in: KeyboardSettings.heightRange,
                        step: 10
                    ) {
                        Text("Keyboard Height")
                    } minimumValueLabel: {
                        Image(systemName: "rectangle.compress.vertical")
                    } maximumValueLabel: {
                        Image(systemName: "rectangle.expand.vertical")
                    }
                }

                Picker("Button Size", selection: $store.settings.tileSize) {
                    ForEach(KeyboardSettings.TileSize.allCases) { size in
                        Text(size.title)
                            .accessibilityLabel(size.accessibilityName)
                            .tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("buttonSizePicker")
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
                Toggle("Use Apple Intelligence", isOn: $store.settings.useAppleIntelligence)
                    .disabled(!store.settings.showPredictions || aiStatus != .available)
                    .accessibilityIdentifier("appleIntelligenceToggle")
            } header: {
                Text("Prediction Engine")
            } footer: {
                Text(aiStatus.explanation)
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

                Picker("Voice", selection: $store.settings.voiceIdentifier) {
                    Text("System Default").tag(String?.none)
                    ForEach(voices, id: \.identifier) { voice in
                        Text(voiceName(voice)).tag(Optional(voice.identifier))
                    }
                }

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

    private func voiceName(_ voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium: "\(voice.name) (Premium)"
        case .enhanced: "\(voice.name) (Enhanced)"
        default: voice.name
        }
    }
}

#Preview {
    CustomizeView()
        .environment(WordBankStore())
}
