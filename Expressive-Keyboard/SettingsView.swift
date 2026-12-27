//
//  SettingsView.swift
//  Expressive-Keyboard
//
//  The word bank tools, setup guide, feedback links, and resets. How the keyboard looks
//  and sounds is in Customize.
//

import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    /// The privacy policy, hosted on GitHub Pages from PRIVACY.md.
    static let privacyPolicyURL = URL(string: "https://awesomedynamite.github.io/expressive-keyboard/PRIVACY.html")!
    /// The app's source code.
    static let sourceCodeURL = URL(string: "https://github.com/AwesomeDynamite/expressive-keyboard")!

    @Environment(WordBankStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    /// Whether this device supports Apple Intelligence, checked again when the app comes
    /// back (the person may have turned it on in the Settings app).
    @State private var aiStatus = PredictionRanker.status

    @State private var isImporting = false
    /// A word bank read from a file, waiting for the person to choose Add or Replace.
    @State private var pendingImport: WordBank?
    @State private var importError: String?
    /// The backup file the share button sends, rewritten whenever the word bank changes.
    @State private var exportFile: URL?
    /// Spinners for exporting and importing; they only appear if the work takes a moment.
    @State private var isPreparingExport = false
    @State private var isWorkingOnImport = false
    @State private var isShowingSetupGuide = false

    var body: some View {
        NavigationStack {
            Form {
                // Laid out like Customize and the system Settings app: short rows with an
                // icon, details on their own pages, and the credits at the bottom.
                Section {
                    Button {
                        isShowingSetupGuide = true
                    } label: {
                        SettingsRow("Keyboard Setup Guide", systemImage: "keyboard")
                    }
                    // Unsupported devices just show "Unsupported": there's nothing to set
                    // on the On-Device AI page, so the row doesn't open it.
                    if aiStatus == .notSupported {
                        SettingsRow("On-Device AI", systemImage: "sparkles", value: aiSummary, glows: true)
                            .accessibilityIdentifier("onDeviceAILink")
                    } else {
                        NavigationLink {
                            OnDeviceAISettingsView(status: aiStatus)
                        } label: {
                            SettingsRow("On-Device AI", systemImage: "sparkles", value: aiSummary, glows: true)
                        }
                        .accessibilityIdentifier("onDeviceAILink")
                    }
                    SettingsRow("Language", systemImage: "globe", value: store.settings.language.displayName)
                } header: {
                    Text("Keyboard")
                } footer: {
                    Text("More languages coming soon!")
                }

                Section {
                    if let exportFile, !isPreparingExport {
                        ShareLink(
                            item: exportFile,
                            preview: SharePreview("Expressive Keyboard Word Bank", image: Image(systemName: "square.grid.2x2.fill"))
                        ) {
                            SettingsRow("Back Up or Share Word Bank", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        // Still writing the backup file.
                        SettingsRow("Back Up or Share Word Bank", systemImage: "square.and.arrow.up", isBusy: isPreparingExport)
                    }
                    Button {
                        isImporting = true
                    } label: {
                        SettingsRow("Import Word Bank…", systemImage: "square.and.arrow.down", isBusy: isWorkingOnImport)
                    }
                    .disabled(isWorkingOnImport)
                    // Attached to the button so on iPad and iPhone Duo it points at it.
                    .confirmationDialog(
                        "Import Word Bank",
                        isPresented: Binding(
                            get: { pendingImport != nil },
                            set: { if !$0 { pendingImport = nil } }
                        ),
                        titleVisibility: .visible,
                        presenting: pendingImport
                    ) { imported in
                        Button("Add to My Words") {
                            Task { await importWords(imported, replacing: false) }
                        }
                        Button("Replace My Words", role: .destructive) {
                            Task { await importWords(imported, replacing: true) }
                        }
                    } message: { imported in
                        Text("This file has \(imported.summary). Add the ones you don't have yet, or replace your whole word bank with it?")
                    }
                    NavigationLink {
                        MoreWordsView()
                    } label: {
                        SettingsRow("Download More Words", systemImage: "arrow.down.circle")
                    }
                } header: {
                    Text("Word Bank")
                } footer: {
                    Text("Save a backup to Files, or send your words to a family member, teacher, or therapist.")
                }

                Section("Support") {
                    if let url = Feedback.emailURL(for: .feature) {
                        Link(destination: url) {
                            SettingsRow("Request a Feature", systemImage: "lightbulb", opensElsewhere: true)
                        }
                    }
                    if let url = Feedback.emailURL(for: .bug) {
                        Link(destination: url) {
                            SettingsRow("Report a Bug", systemImage: "ladybug", opensElsewhere: true)
                        }
                    }
                    Link(destination: Self.sourceCodeURL) {
                        SettingsRow("Source Code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right", opensElsewhere: true)
                    }
                    .accessibilityIdentifier("sourceCodeLink")
                    Link(destination: Self.privacyPolicyURL) {
                        SettingsRow("Privacy Policy", systemImage: "hand.raised", opensElsewhere: true)
                    }
                    .accessibilityIdentifier("privacyPolicyLink")
                }

                Section {
                    NavigationLink {
                        ResetSettingsView(options: resetOptions, perform: reset)
                    } label: {
                        SettingsRow("Reset", systemImage: "arrow.counterclockwise")
                    }
                    .accessibilityIdentifier("resetLink")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        // Attribution required by the ARASAAC license (CC BY-NC-SA 4.0).
                        ARASAACLogo()
                        Text("Pictographic symbols are the property of the Government of Aragón and were created by Sergio Palao for [ARASAAC](https://arasaac.org), which distributes them under the [Creative Commons BY-NC-SA](https://creativecommons.org/licenses/by-nc-sa/4.0/) license.")
                        // The app's maker, at the very bottom of Settings.
                        Text("Created by Alexander Bindas")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                    }
                    .padding(.top, 8)
                }
            }
            .navigationTitle("Settings")
            .modifier(TabTitleDisplayMode(largeOnPhones: true))
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { aiStatus = PredictionRanker.status }
            }
            .fullScreenCover(isPresented: $isShowingSetupGuide) {
                OnboardingView { isShowingSetupGuide = false }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                Task { await readImportFile(result) }
            }
            .task(id: store.bank) {
                await prepareExportFile()
            }
            .alert(
                "Couldn't Import",
                isPresented: Binding(
                    get: { importError != nil },
                    set: { if !$0 { importError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
        }
    }

    /// The On-Device AI row's value: how many of its features are on, or why there are none.
    /// Writes the current word bank to the file the share button sends.
    private func prepareExportFile() async {
        let bank = store.bank
        let spinner = showAfterAMoment { isPreparingExport = true }
        defer {
            spinner.cancel()
            isPreparingExport = false
        }
        let file = try? await Task.detached { try WordBankBackup(bank: bank).writeTemporaryFile() }.value
        // A newer word bank already started its own file.
        guard !Task.isCancelled else { return }
        exportFile = file
    }

    /// Reads the file chosen in the Files picker, then asks Add or Replace.
    private func readImportFile(_ result: Result<URL, any Error>) async {
        let spinner = showAfterAMoment { isWorkingOnImport = true }
        defer {
            spinner.cancel()
            isWorkingOnImport = false
        }
        do {
            let url = try result.get()
            pendingImport = try await Task.detached { try WordBankBackup.load(from: url) }.value
        } catch {
            importError = "That file isn't an Expressive Keyboard word bank, or it couldn't be opened."
        }
    }

    /// Adds or replaces the words, keeping the spinner up while missing pictures download.
    private func importWords(_ imported: WordBank, replacing: Bool) async {
        let spinner = showAfterAMoment { isWorkingOnImport = true }
        defer {
            spinner.cancel()
            isWorkingOnImport = false
        }
        await store.importBank(imported, replacing: replacing)
    }

    /// Runs `show` after a short pause unless cancelled first, so quick work never
    /// flashes a spinner.
    private func showAfterAMoment(_ show: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            show()
        }
    }

    private var aiSummary: String {
        switch aiStatus {
        case .notSupported: return String(localized: "Unsupported")
        case .turnedOff, .notReady: return String(localized: "Unavailable")
        case .available:
            let on = [store.settings.useAppleIntelligence, store.settings.useQuickWording, store.settings.usePhrasePlayground]
                .filter { $0 }.count
            return on == 0 ? String(localized: "Off") : String(localized: "\(on) On")
        }
    }

    /// Every reset, with the Apple Intelligence ones only while those features are on.
    private var resetOptions: [ResetOption] {
        ResetOption.allCases.filter { option in
            switch option {
            case .predictionIntelligence: aiStatus == .available && store.settings.useAppleIntelligence
            case .sentenceIntelligence: aiStatus == .available && store.settings.useQuickWording
            default: true
            }
        }
    }

    private func reset(_ option: ResetOption) {
        switch option {
        case .categories: store.restoreBuiltInCategories()
        case .wordBank: store.resetWordBank()
        case .settings: store.resetSettings()
        case .predictions: store.resetPredictions()
        case .predictionIntelligence: store.resetPredictionIntelligence()
        case .sentenceIntelligence: store.resetSentenceIntelligence()
        case .everything: store.resetEverything()
        }
    }
}

/// A Settings row: an icon in the app's tint and the title in the normal text color (not
/// link blue), like the rows in Customize and the system Settings app. Rows that open
/// another app or the web show a small arrow.
private struct SettingsRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    var value: String?
    var opensElsewhere = false
    /// Draws the icon in the On-Device AI gradient with a soft breathing glow.
    var glows = false
    /// Shows a spinner at the end of the row while something is still working.
    var isBusy = false

    init(_ title: LocalizedStringKey, systemImage: String, value: String? = nil, opensElsewhere: Bool = false, glows: Bool = false, isBusy: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.value = value
        self.opensElsewhere = opensElsewhere
        self.glows = glows
        self.isBusy = isBusy
    }

    var body: some View {
        // Read as one item by VoiceOver, e.g. "On-Device AI, 3 On".
        HStack {
            Label {
                // `Color.primary`, not `.primary`: inside a button `.primary` means the tint.
                Text(title)
                    .foregroundStyle(Color.primary)
            } icon: {
                if glows {
                    GlowingSymbol(name: systemImage)
                } else {
                    Image(systemName: systemImage)
                        .foregroundStyle(.tint)
                }
            }
            Spacer()
            if let value {
                Text(value)
                    .foregroundStyle(Color.secondary)
            }
            if isBusy {
                ProgressView()
                    .accessibilityLabel("Working")
            }
            if opensElsewhere {
                Image(systemName: "arrow.up.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Settings › On-Device AI: the features' switches and descriptions.
private struct OnDeviceAISettingsView: View {
    let status: PredictionRanker.Status

    var body: some View {
        Form {
            AppleIntelligenceSection(status: status)
        }
        .navigationTitle("On-Device AI")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Settings › Reset: every reset, each asking before it does anything.
private struct ResetSettingsView: View {
    let options: [ResetOption]
    let perform: (ResetOption) -> Void

    var body: some View {
        Form {
            Section {
                ForEach(options.filter { $0 != .everything }) { option in
                    ResetButton(option: option) { perform(option) }
                }
            } footer: {
                Text("Each reset asks first. Learned predictions and On-Device AI resets take effect the next time the keyboard opens.")
            }
            Section {
                ResetButton(option: .everything) { perform(.everything) }
            } footer: {
                Text("Reset Everything puts the app back the way it was when you first installed it.")
            }
        }
        .navigationTitle("Reset")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Apple Intelligence Features: Prediction Intelligence, unavailable (and explained) on
/// devices that don't support Apple Intelligence.
private struct AppleIntelligenceSection: View {
    let status: PredictionRanker.Status

    @Environment(WordBankStore.self) private var store

    private var isAvailable: Bool { status == .available }

    /// Whether "Glow When Ready" shows: Sentence Intelligence is on and usable.
    private var showsGlowOption: Bool {
        isAvailable && store.settings.showPredictions && store.settings.useQuickWording
    }

    var body: some View {
        @Bindable var store = store
        switch status {
        case .notSupported:
            // No Apple Intelligence options at all, just a plain note.
            Section {
                LabeledContent("On-Device AI", value: "Unsupported")
            } header: {
                header
            }
        case .available, .turnedOff, .notReady:
            Section {
                featureToggle(
                    "Prediction Intelligence",
                    detail: "Understands your whole sentence to pick the most natural next words, and gives you more word options to choose from. On the keyboard's Intelligence page, it also predicts what you'll say next, with pictures. The standard engine uses grammar rules and the words you've used, and works on every device.",
                    isOn: $store.settings.useAppleIntelligence,
                    needsPredictions: true,
                    identifier: "predictionIntelligenceToggle"
                )
                featureToggle(
                    "Sentence Intelligence",
                    detail: "Fixes the sentence you wrote, working out what you meant when words are missing or out of order, like “want water cold” → “I want cold water”. It keeps your words, writes without periods or commas, and learns the way you say things from the sentences you send, on this device. If your sentence is already right, there's nothing to fix.",
                    isOn: $store.settings.useQuickWording,
                    needsPredictions: true,
                    identifier: "sentenceIntelligenceToggle"
                )
                // A sub-setting of Sentence Intelligence, shown only while it's on.
                if showsGlowOption {
                    Toggle(isOn: $store.settings.showsIntelligenceGlow) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Glow When Ready")
                            Text("The sparkle button glows when sentences are ready.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 20)
                    .accessibilityIdentifier("intelligenceGlowToggle")
                }
                featureToggle(
                    "Phrase Playground",
                    detail: "Generate phrase ideas for any topic when you add phrases, then keep the ones you like.",
                    isOn: $store.settings.usePhrasePlayground,
                    needsPredictions: false,
                    identifier: "phrasePlaygroundToggle"
                )
            } header: {
                header
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if !isAvailable {
                        Text(status.explanation)
                    }
                    Text("They run privately on your device using Apple Intelligence, and nothing is sent anywhere. Suggestions shimmer briefly when generated.")
                    Text("Suggest more On-Device AI features! Open to suggestions.")
                }
            }
            .animation(.default, value: showsGlowOption)
        }
    }

    /// A feature's switch, with its name in the On-Device AI style when it can be used.
    private func featureToggle(
        _ title: LocalizedStringKey,
        detail: LocalizedStringKey,
        isOn: Binding<Bool>,
        needsPredictions: Bool,
        identifier: String
    ) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 4) {
                if isAvailable {
                    AppleIntelligenceText(title)
                        .font(.headline)
                } else {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(!isAvailable || (needsPredictions && !store.settings.showPredictions))
        .accessibilityIdentifier(identifier)
    }

    private var header: some View {
        Label("On-Device AI", systemImage: "sparkles")
    }
}

/// A reset button that asks first. The warning is attached to the button itself, so on
/// iPad and the unfolded iPhone Duo it points at the button that was tapped instead of
/// floating somewhere else on the screen. Reset Everything asks with a centered alert,
/// since it removes everything.
private struct ResetButton: View {
    let option: ResetOption
    let action: () -> Void

    @State private var isConfirming = false

    var body: some View {
        // Restoring categories only adds things back, so it isn't shown in red.
        Group {
            if option.isOnDeviceAI {
                // The On-Device AI resets' icons glow like the On-Device AI row in Settings.
                Button(role: .destructive) {
                    isConfirming = true
                } label: {
                    Label {
                        Text(option.title)
                    } icon: {
                        GlowingSymbol(name: option.systemImage)
                    }
                }
            } else {
                Button(option.title, systemImage: option.systemImage, role: option == .categories ? nil : .destructive) {
                    isConfirming = true
                }
            }
        }
        .accessibilityIdentifier("reset-\(option.rawValue)")
        .modifier(ResetConfirmation(option: option, isPresented: $isConfirming, action: action))
    }
}

private struct ResetConfirmation: ViewModifier {
    let option: ResetOption
    @Binding var isPresented: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if option == .everything {
            content.alert(option.confirmationTitle, isPresented: $isPresented) {
                Button("Cancel", role: .cancel) {}
                confirmButton
            } message: {
                Text(option.message)
            }
        } else {
            content.confirmationDialog(option.confirmationTitle, isPresented: $isPresented, titleVisibility: .visible) {
                confirmButton
            } message: {
                Text(option.message)
            }
        }
    }

    private var confirmButton: some View {
        Button(option.confirmButtonTitle, role: option == .categories ? nil : .destructive, action: action)
            .accessibilityIdentifier("confirmReset")
    }
}

/// The things Settings can put back to their defaults.
private enum ResetOption: String, CaseIterable, Identifiable {
    case categories, wordBank, settings, predictions, predictionIntelligence, sentenceIntelligence, everything

    var id: Self { self }

    var title: String {
        switch self {
        case .categories: "Restore Deleted Categories"
        case .wordBank: "Reset Word Bank"
        case .settings: "Reset Settings"
        case .predictions: "Reset Learned Predictions"
        case .predictionIntelligence: "Reset Prediction Intelligence"
        case .sentenceIntelligence: "Reset Sentence Intelligence"
        case .everything: "Reset Everything"
        }
    }

    /// Prediction Intelligence and Sentence Intelligence, whose icons glow.
    var isOnDeviceAI: Bool {
        self == .predictionIntelligence || self == .sentenceIntelligence
    }

    var systemImage: String {
        switch self {
        case .categories: "folder.badge.plus"
        case .wordBank: "square.grid.2x2"
        case .settings: "slider.horizontal.3"
        case .predictions: "text.word.spacing"
        case .predictionIntelligence: "sparkles"
        case .sentenceIntelligence: "text.bubble"
        case .everything: "arrow.counterclockwise"
        }
    }

    var confirmationTitle: String {
        switch self {
        case .categories: "Restore deleted categories?"
        case .wordBank: "Reset the word bank?"
        case .settings: "Reset all settings?"
        case .predictions: "Reset learned predictions?"
        case .predictionIntelligence: "Reset Prediction Intelligence?"
        case .sentenceIntelligence: "Reset Sentence Intelligence?"
        case .everything: "Reset everything to the app's defaults?"
        }
    }

    var confirmButtonTitle: String {
        switch self {
        case .categories: "Restore Categories"
        case .everything: "Reset Everything"
        default: title
        }
    }

    var message: String {
        switch self {
        case .categories:
            "Any built-in categories you deleted will come back with their original words. Your own categories, words, and phrases are kept."
        case .wordBank:
            "Your custom categories, words, and phrases will be replaced with the built-in word bank."
        case .settings:
            "Everything in Customize (size, buttons, typing, speech, and feel) goes back to its default. Your words are kept."
        case .predictions:
            "The keyboard will forget the words and sentences it learned from you. This takes effect the next time the keyboard opens."
        case .predictionIntelligence:
            "Prediction Intelligence will forget the next-word choices it remembered for what you typed, and choose them fresh. Your learned words are kept. This takes effect the next time the keyboard opens."
        case .sentenceIntelligence:
            "Sentence Intelligence will forget the sentences it learned your way of writing from. Your learned words are kept. This takes effect the next time the keyboard opens."
        case .everything:
            "Your custom categories, words, phrases, pictures, photos, settings, and learned predictions will all be removed, and the app will start over like it was just installed."
        }
    }
}

#Preview {
    SettingsView()
        .environment(WordBankStore())
}

/// Builds the "Request a Feature" and "Report a Bug" emails.
enum Feedback {
    static let address = "ajbindas0514@gmail.com"

    enum Kind {
        case feature, bug

        var subject: String {
            switch self {
            case .feature: "Feature Request: Expressive Keyboard"
            case .bug: "Bug Report: Expressive Keyboard"
            }
        }

        var prompt: String {
            switch self {
            case .feature: "What would you like Expressive Keyboard to do?\n\n"
            case .bug: "What happened?\n\n\nWhat did you expect to happen?\n\n\nSteps to make it happen again:\n\n"
            }
        }
    }

    /// A mailto: link with the subject filled in and the app, iOS and device details
    /// at the bottom of the message.
    static func emailURL(for kind: Kind) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [
            URLQueryItem(name: "subject", value: kind.subject),
            URLQueryItem(name: "body", value: kind.prompt + "\n---\n" + deviceDetails),
        ]
        return components.url
    }

    private static var deviceDetails: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return """
        App: Expressive Keyboard \(version) (\(build))
        iOS: \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)
        Device: \(deviceModel)
        """
    }

    /// The hardware identifier, e.g. "iPhone18,1" (the simulator reports its host Mac's).
    private static var deviceModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated + " (Simulator)"
        }
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// ARASAAC's logo, shown small beside the pictogram attribution. Hidden from VoiceOver
/// because the text next to it already names ARASAAC.
struct ARASAACLogo: View {
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 20

    var body: some View {
        Image("ARASAACLogo")
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .accessibilityHidden(true)
    }
}
