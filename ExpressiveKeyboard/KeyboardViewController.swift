//
//  KeyboardViewController.swift
//  ExpressiveKeyboard
//
//  Created by Alexander Bindas on 12/18/26.
//

import UIKit
import SwiftUI
import AVFoundation

class KeyboardViewController: UIInputViewController {

    private let state = KeyboardState(bank: SharedStorage.loadWordBank(), settings: SharedStorage.loadSettings(defaultsFor: KeyboardViewController.deviceKind))
    /// iPad or phone, for the size defaults when the app hasn't saved settings yet.
    private static var deviceKind: KeyboardSettings.DeviceKind {
        UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
    }
    private let synthesizer = AVSpeechSynthesizer()
    /// The settings as saved by the app. `state.settings` is these as they apply on the
    /// current screen (iPhone Duo's inner screen can have its own height and button size).
    private lazy var savedSettings = state.settings
    /// Whether the keyboard is on iPhone Duo's big inner screen, which is the only screen
    /// with a fold (reported even when the fold is flat).
    private var isOnInnerScreen = false
    /// Next-word predictions, learned from what this person taps.
    private var predictor = WordPredictor.load()
    private var heightConstraint: NSLayoutConstraint?
    /// Keeps the keys above the home indicator (see `bottomGap`).
    private var bottomConstraint: NSLayoutConstraint?
    /// Words learned since the predictor was last saved. Saving every few words means little is
    /// lost if the system ends the keyboard without warning.
    private var unsavedLearnCount = 0
    /// Contact names and text replacements from iOS, read on the device when the keyboard
    /// loads and kept only in memory.
    private var lexicon: [WordPredictor.LexiconEntry] = []
    /// The text before the cursor last time it changed, to notice when a message is sent.
    private var lastContext = ""
    /// The Apple Intelligence request in flight, cancelled when the text changes.
    private var rankTask: Task<Void, Never>?
    /// Apple Intelligence's picks for each sentence already ranked, so the same sentence
    /// always shows the same words, instantly.
    private var rankedCache: [String: [String]] = [:]
    /// The most recent Prediction Intelligence reset this keyboard has already applied.
    private static let handledRankingResetKey = "handledPredictionIntelligenceResetDate"
    /// The Sentence Intelligence request in flight, cancelled when the text changes.
    private var sentenceTask: Task<Void, Never>?
    /// Prediction Intelligence's pending prediction of what comes next.
    private var phraseTask: Task<Void, Never>?
    /// Finds Prediction Intelligence words' pictures before they're shown.
    private let pictures = PredictionPictures()
    /// Pictures being found for the suggestion bar and the Intelligence page.
    private var barPictureTask: Task<Void, Never>?
    private var pagePictureTask: Task<Void, Never>?
    /// Whether Prediction Intelligence is predicting what comes next (it finds the pictures
    /// for its own list, so the page's words aren't looked up separately meanwhile).
    private var isPredictingPhrases = false
    /// The last Sentence Intelligence sentence inserted (with its trailing space), so
    /// choosing another one right after replaces it completely.
    private var lastInsertedSentence: String?
    /// The taps felt on key presses (need Full Access, like all keyboard haptics).
    /// Like the system keyboard: a light tap for words, a fuller one for space and the
    /// other bottom keys, and a crisp one for delete.
    private let standardHaptic = UIImpactFeedbackGenerator(style: .light)
    private let spaceHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let deleteHaptic = UIImpactFeedbackGenerator(style: .rigid)

    /// Use an input view that opts in to the system keyboard click, so key presses make the
    /// same sound as the built-in keyboard (it follows Settings › Sounds & Haptics › Keyboard Feedback).
    override func loadView() {
        let inputView = ClickableInputView(frame: .zero, inputViewStyle: .keyboard)
        inputView.allowsSelfSizing = true
        self.inputView = inputView
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let actions = KeyboardActions(
            insertWord: { [weak self] word in self?.insert(word) },
            insertSuggestion: { [weak self] word in self?.insertSuggestion(word) },
            insertIntelligentSuggestion: { [weak self] suggestion in self?.insertIntelligentSuggestion(suggestion) },
            insertPunctuation: { [weak self] mark in self?.insertPunctuation(mark) },
            insertSymbol: { [weak self] symbol in self?.insertSymbol(symbol) },
            insertSpace: { [weak self] in self?.textDocumentProxy.insertText(" ") },
            insertText: { [weak self] text, spoken in self?.insertText(text, speaking: spoken) },
            deleteWord: { [weak self] in self?.deleteWord() },
            deleteCharacter: { [weak self] in
                self?.textDocumentProxy.deleteBackward()
                self?.updateSuggestions()
            },
            returnKey: { [weak self] in self?.insertReturn() },
            speakText: { [weak self] in self?.speakTextBeforeCursor() },
            toggleSpeech: { [weak self] in self?.toggleSpeech() },
            nextKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            dismissKeyboard: { [weak self] in self?.dismissKeyboard() }
        )

        // Folding or unfolding the iPhone Duo reloads the keyboard; come back on the same page.
        restorePageIfRecent()
        state.onPageChange = { [weak self] in
            guard let self else { return }
            savePage()
            // Prediction Intelligence predicts what comes next only while its page is open, so opening it starts.
            if state.isShowingIntelligence, phraseTask == nil {
                updateSuggestions()
            } else if state.isShowingIntelligence, !state.isThinkingPhrases {
                // Words set while the page was closed get their pictures now.
                showIntelligentWords(state.intelligentWords)
            }
        }

        // Host the SwiftUI keyboard inside the input view.
        let feedback = KeyFeedback { [weak self] kind in self?.playKeyFeedback(kind) }
        let host = UIHostingController(
            rootView: AACKeyboardView(state: state, actions: actions)
                .environment(\.keyFeedback, feedback)
        )
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        // The bottom gap is set by `bottomConstraint` instead of the safe area (see
        // `bottomGap`).
        host.safeAreaRegions = []
        addChild(host)
        view.addSubview(host.view)
        let bottom = host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        bottomConstraint = bottom
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            bottom,
        ])
        host.didMove(toParent: self)

        // The keyboard height is user-configurable in the app's settings.
        let height = view.heightAnchor.constraint(equalToConstant: keyboardHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height

        // iOS's own keyboard vocabulary: contact names and text replacements.
        Task { [weak self] in
            guard let self else { return }
            let entries = await requestSupplementaryLexicon().entries
            lexicon = entries.map { WordPredictor.LexiconEntry(input: $0.userInput, text: $0.documentText) }
            predictor.setLexicon(lexicon)
            updateSuggestions()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Pick up any word bank or settings changes made in the app.
        state.bank = SharedStorage.loadWordBank()
        savedSettings = SharedStorage.loadSettings(defaultsFor: Self.deviceKind)
        isOnInnerScreen = Self.isInnerScreen(view)
        state.settings = savedSettings.forScreen(isInner: isOnInnerScreen)
        // Reload so a "reset predictions" request from the app takes effect.
        predictor = WordPredictor.load()
        predictor.setLexicon(lexicon)
        // A "reset Prediction Intelligence" request from the app forgets the remembered choices.
        let rankingReset = SharedStorage.predictionIntelligenceResetDate
        if rankingReset > UserDefaults.standard.double(forKey: Self.handledRankingResetKey) {
            rankedCache.removeAll()
            UserDefaults.standard.set(rankingReset, forKey: Self.handledRankingResetKey)
        }
        lastContext = textDocumentProxy.documentContextBeforeInput ?? ""
        state.hasFullAccess = hasFullAccess
        heightConstraint?.constant = keyboardHeight
        // Get the on-device model ready before the first word is typed.
        if state.settings.useAppleIntelligence { PredictionRanker.prepare() }
        updateSuggestions()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        predictor.save()
        savePage()
    }

    // MARK: - Remembering the open page

    /// The open page (category, 123 page, or Apple Intelligence page) and when it was saved.
    private struct SavedPage: Codable {
        var categoryID: AACCategory.ID?
        var isShowingSymbols: Bool
        var isShowingIntelligence: Bool
        var savedAt: Date
    }

    private static let savedPageKey = "savedKeyboardPage"

    /// How recently the page must have been saved to be put back. Long enough to cover
    /// folding or unfolding (which reloads the keyboard), short enough that opening the
    /// keyboard later still starts on the first category as usual.
    private static let pageRestoreWindow: TimeInterval = 15

    private func savePage() {
        let page = SavedPage(
            categoryID: state.selectedCategoryID,
            isShowingSymbols: state.isShowingSymbols,
            isShowingIntelligence: state.isShowingIntelligence,
            savedAt: .now
        )
        if let data = try? JSONEncoder().encode(page) {
            UserDefaults.standard.set(data, forKey: Self.savedPageKey)
        }
    }

    private func restorePageIfRecent() {
        guard let data = UserDefaults.standard.data(forKey: Self.savedPageKey),
              let page = try? JSONDecoder().decode(SavedPage.self, from: data),
              Date.now.timeIntervalSince(page.savedAt) < Self.pageRestoreWindow else { return }
        state.selectedCategoryID = page.categoryID
        state.isShowingSymbols = page.isShowingSymbols
        state.isShowingIntelligence = page.isShowingIntelligence
    }

    // The cursor moved or the text changed (including edits made outside the keyboard).
    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        // The field emptied: the message was most likely sent, so learn its last sentence.
        let context = textDocumentProxy.documentContextBeforeInput ?? ""
        if context.isEmpty, !lastContext.isEmpty, (textDocumentProxy.documentContextAfterInput ?? "").isEmpty {
            learnSentence(endingAt: lastContext)
        }
        lastContext = context
        // Moving to another text field can change what the return key does.
        setIfChanged(\.returnKeyAction, returnKeyAction)
        updateInputLayout()
        updateSuggestions()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        updateSuggestions()
    }

    /// The chosen height, kept a little shorter than the screen so the text being typed
    /// stays visible (iPad allows very tall keyboards, and rotating makes the screen shorter).
    /// Sideways on a phone, it's also kept to about half the screen, like the system keyboard,
    /// so the app still has room.
    private var keyboardHeight: CGFloat {
        let chosen = state.settings.keyboardHeight
        guard let screen = view.window?.windowScene?.screen.bounds else { return chosen }
        var limit = screen.height - 160
        if isPhoneLandscape {
            limit = min(limit, screen.height * 0.55)
        }
        return min(chosen, max(240, limit))
    }

    /// True on a phone held sideways (including both of iPhone Duo's screens).
    private var isPhoneLandscape: Bool {
        guard traitCollection.userInterfaceIdiom == .phone,
              let screen = view.window?.windowScene?.screen.bounds else { return false }
        return screen.width > screen.height
    }

    /// The space kept under the keys: the safe area, which clears the home indicator, but no
    /// more than the system keyboard leaves. On iPhone Duo's outer screen held sideways with
    /// the camera at the bottom, the safe area is much taller (66 pt) and would squeeze the
    /// tiles; the system keyboard ignores that, and so does this one.
    private var bottomGap: CGFloat {
        min(view.safeAreaInsets.bottom, isPhoneLandscape ? 21 : 34)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        bottomConstraint?.constant = -bottomGap
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self else { return }
            heightConstraint?.constant = keyboardHeight
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The window (and so the screen size) is known now.
        heightConstraint?.constant = keyboardHeight
        // iOS watches the left and right edges of the screen for its own gestures and holds
        // back touches there until it knows they aren't one. In a keyboard that made keys at
        // the edges slow or dead (worst on iPad). Let those touches through immediately, as
        // the system keyboard does; the system gestures still work.
        for recognizer in view.window?.gestureRecognizers ?? [] {
            recognizer.delaysTouchesBegan = false
        }
    }

    override func viewWillLayoutSubviews() {
        // iOS says when the keyboard needs its own globe key: on iPhones with a Home button
        // and on iPad. iPhones with Face ID (and others) already have a globe key below the
        // keyboard, so none is drawn there.
        setIfChanged(\.showsGlobeKey, needsInputModeSwitchKey)
        // iPad keyboards have a key to hide the keyboard; iPhones hide it by scrolling or tapping away.
        setIfChanged(\.showsDismissKey, traitCollection.userInterfaceIdiom == .pad)
        // A blue Send key in apps whose return key sends, like the system keyboard.
        setIfChanged(\.returnKeyAction, returnKeyAction)
        updateInputLayout()
        // iPhone Duo: switch to the other screen's height and button size after folding or
        // unfolding.
        let isInner = Self.isInnerScreen(view)
        if isInner != isOnInnerScreen {
            isOnInnerScreen = isInner
            state.settings = savedSettings.forScreen(isInner: isInner)
            heightConstraint?.constant = keyboardHeight
            savePage()
        }
        // Rotating changes the limit even when the safe area stays the same.
        if bottomConstraint?.constant != -bottomGap {
            bottomConstraint?.constant = -bottomGap
        }
        super.viewWillLayoutSubviews()
    }

    /// True when the view is on iPhone Duo's big inner screen. Keyboards aren't told about
    /// the fold (no division regions reach the extension), so this goes by screen size: no
    /// other iPhone screen is 600 pt or more on its short side (the Duo's inner screen is
    /// 951 × 669, its outer screen 466 × 678).
    /// The keyboard type of the field the layout was last matched to.
    private var lastKeyboardType: UIKeyboardType?

    /// Matches the layout to the field's keyboard type: number pads, or the symbols page for
    /// numbers and punctuation.
    private func updateInputLayout() {
        let type = textDocumentProxy.keyboardType ?? .default
        let layout: KeyboardInputLayout = switch type {
        case .numberPad, .asciiCapableNumberPad: .numberPad
        case .decimalPad: .decimalPad
        // iOS usually shows its own phone pad instead of other keyboards, but just in case.
        case .phonePad: .phonePad
        default: .standard
        }
        setIfChanged(\.asciiOnly, type == .asciiCapable || type == .asciiCapableNumberPad)
        // Only when moving to a field of another kind, so the person's own page choice stays.
        guard type != lastKeyboardType else { return }
        lastKeyboardType = type
        setIfChanged(\.inputLayout, layout)
        state.isShowingPhoneSymbols = false
        // A numbers-and-punctuation field opens on the symbols page, like the system keyboard.
        if type == .numbersAndPunctuation { state.isShowingSymbols = true }
    }

    /// Types text exactly where the cursor is, and says it with Speak Words on.
    private func insertText(_ text: String, speaking spoken: String?) {
        textDocumentProxy.insertText(text)
        if let spoken, state.settings.speakWords {
            speak(spoken)
        }
        updateSuggestions()
    }

    /// The return key's look for the app's return key type (Send, Search, Go, Done…).
    private var returnKeyAction: ReturnKeyAction {
        switch textDocumentProxy.returnKeyType {
        case .send: .send
        case .search, .google, .yahoo: .search
        case .go: .go
        case .join: .join
        case .next: .next
        case .route: .route
        case .done: .done
        case .continue: .continue
        case .emergencyCall: .emergencyCall
        default: .return
        }
    }

    private static func isInnerScreen(_ view: UIView) -> Bool {
        guard view.traitCollection.userInterfaceIdiom == .phone,
              let screen = view.window?.windowScene?.screen else { return false }
        return min(screen.bounds.width, screen.bounds.height) >= 600
    }

    /// The click and haptic tap for a key press, like the system keyboard.
    private func playKeyFeedback(_ kind: KeyFeedback.Kind) {
        // Plays only if the person has keyboard clicks turned on in Settings.
        UIDevice.current.playInputClick()
        guard state.settings.hapticFeedback, hasFullAccess else { return }
        let haptic = switch kind {
        case .standard: standardHaptic
        case .space: spaceHaptic
        case .delete: deleteHaptic
        }
        // Softer than full strength, so a fast run of taps doesn't feel heavy.
        haptic.impactOccurred(intensity: kind == .delete ? 0.9 : 0.7)
        // Get ready for the next press so it has no delay.
        haptic.prepare()
    }

    // MARK: - Text editing

    /// Inserts a word with sensible spacing and capitalization, then speaks it.
    private func insert(_ word: AACWord) {
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""
        predictor.learn(word.text, after: before)
        unsavedLearnCount += 1
        if unsavedLearnCount >= 5 {
            predictor.save()
            unsavedLearnCount = 0
        }

        // Add a space if the previous character isn't already whitespace.
        if let last = before.last, !last.isWhitespace {
            proxy.insertText(" ")
        }

        var text = word.text
        if state.settings.autoCapitalize, startsNewSentence(before), let first = text.first {
            text = first.uppercased() + text.dropFirst()
        }
        proxy.insertText(text + " ")

        if state.settings.speakWords {
            speak(word.text)
        }
        updateSuggestions()
    }

    /// Inserts a suggested word, first removing any partly typed word it completes.
    private func insertSuggestion(_ word: AACWord) {
        let partial = WordPredictor.partialWord(in: textDocumentProxy.documentContextBeforeInput ?? "")
        for _ in 0..<partial.count {
            textDocumentProxy.deleteBackward()
        }
        insert(word)
    }

    /// The pending suggestion refresh. Quick bursts of key presses (like tapping a symbol over
    /// and over) and the text-changed callbacks they cause are combined into one refresh,
    /// so the keyboard never falls behind the taps.
    private var suggestionUpdateTask: Task<Void, Never>?

    /// Refreshes the suggestion bar from the text before the cursor, once the taps pause
    /// for a moment.
    private func updateSuggestions() {
        suggestionUpdateTask?.cancel()
        suggestionUpdateTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            await self?.refreshSuggestions()
        }
    }

    private func refreshSuggestions() async {
        guard state.settings.showPredictions else {
            rankTask?.cancel()
            barPictureTask?.cancel()
            state.isRankingSuggestions = false
            state.suggestions = []
            return
        }
        let context = textDocumentProxy.documentContextBeforeInput ?? ""
        let standard: [AACWord]
        let candidates: [AACWord]
        if WordPredictor.partialWord(in: context).isEmpty {
            // Scoring the next words takes a while, so it runs in the background (one pass
            // for both the bar and On-Device AI). On the main thread it froze the keys'
            // tap animations for a moment after every tap.
            let predictor = self.predictor
            let bank = state.bank
            let next = await Task.detached(priority: .userInitiated) {
                predictor.nextWords(for: context, in: bank)
            }.value
            // A newer tap or text change has started its own refresh.
            guard !Task.isCancelled else { return }
            standard = next?.suggestions ?? []
            candidates = next?.candidates ?? []
        } else {
            // Completing a partly typed word needs the spell checker, on the main thread.
            standard = predictor.suggestions(for: context, in: state.bank)
            candidates = []
        }
        updateIntelligentSuggestions(context: context, candidates: candidates)
        // With Prediction Intelligence, the words appear once, already in Apple
        // Intelligence's order, instead of showing the standard order and then reshuffling.
        if !rerankWithAppleIntelligence(context: context, standard: standard, candidates: candidates) {
            showSuggestions(standard)
        }
    }

    // MARK: - Prediction pictures

    /// Shows words in the suggestion bar once each has its picture (see `PredictionPictures`).
    /// While pictures are still being found, the bar keeps its loading shimmer instead of
    /// showing a speech bubble that then changes.
    private func showSuggestions(_ words: [AACWord]) {
        barPictureTask?.cancel()
        updatePictureOptions()
        guard state.settings.showSymbols, pictures.needsLookup(words) else {
            setIfChanged(\.isRankingSuggestions, false)
            setIfChanged(\.suggestions, pictures.withKnownPictures(words))
            return
        }
        setIfChanged(\.suggestions, [])
        setIfChanged(\.isRankingSuggestions, true)
        let sentence = currentSentence
        barPictureTask = Task { [weak self] in
            guard let self else { return }
            let pictured = await pictures.withPictures(words, after: sentence)
            guard !Task.isCancelled else { return }
            state.isRankingSuggestions = false
            state.suggestions = pictured
        }
    }

    /// Shows words on the Intelligence page once each has its picture. Pictures are only
    /// looked up while the page is open; opening it looks them up (see `onPageChange`).
    private func showIntelligentWords(_ words: [AACWord]) {
        pagePictureTask?.cancel()
        updatePictureOptions()
        guard state.isShowingIntelligence, state.settings.showSymbols, pictures.needsLookup(words) else {
            setIfChanged(\.intelligentWords, pictures.withKnownPictures(words))
            return
        }
        // The page's glowing Generating panel shows until the pictures are found.
        state.isThinkingPhrases = true
        let sentence = currentSentence
        pagePictureTask = Task { [weak self] in
            guard let self else { return }
            let pictured = await pictures.withPictures(words, after: sentence)
            guard !Task.isCancelled else { return }
            state.intelligentWords = pictured
            state.isThinkingPhrases = false
        }
    }

    /// The sentence being typed, so On-Device AI pictures each word in its meaning there.
    private var currentSentence: String {
        WordPredictor.currentSentence(in: textDocumentProxy.documentContextBeforeInput ?? "")
    }

    /// Pictures download only with Full Access; On-Device AI helps only while Prediction
    /// Intelligence is on.
    private func updatePictureOptions() {
        pictures.canDownload = hasFullAccess
        pictures.usesOnDeviceAI = state.settings.useAppleIntelligence && PredictionRanker.isSupported
    }

    /// Changes a keyboard state value only if it's different, so the keyboard doesn't redraw
    /// (and pause key animations) for nothing.
    private func setIfChanged<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<KeyboardState, Value>, _ value: Value) {
        if state[keyPath: keyPath] != value {
            state[keyPath: keyPath] = value
        }
    }

    // MARK: - Sentence Intelligence

    private var canUseIntelligence: Bool {
        state.settings.showPredictions && PredictionRanker.isSupported && canLearnSentences
    }

    /// Offers full sentences once a few words are typed and the person pauses. Anything shown
    /// is cleared as soon as the text changes.
    private func updateIntelligentSuggestions(context: String, candidates: [AACWord]) {
        sentenceTask?.cancel()
        phraseTask?.cancel()
        phraseTask = nil
        setIfChanged(\.intelligentSuggestions, [])
        setIfChanged(\.isThinkingSentences, false)
        setIfChanged(\.isThinkingPhrases, false)
        // Prediction Intelligence alone shows the button too (for its section on the Intelligence
        // page); only ready sentences make it glow.
        setIfChanged(\.showsIntelligenceButton, canUseIntelligence
            && (state.settings.useAppleIntelligence || state.settings.useQuickWording))
        // Leave the Intelligence page if it's no longer offered (both features turned off).
        if !state.showsIntelligenceButton { setIfChanged(\.isShowingIntelligence, false) }
        // The grammatically fitting next words for the Intelligence page's Prediction Intelligence section,
        // which is part of Prediction Intelligence (none while that's turned off).
        // Shown once their pictures are found (see `showIntelligentWords`), unless Prediction
        // Intelligence predicts what comes next first, which finds them for its own list.
        pagePictureTask?.cancel()
        isPredictingPhrases = false
        let words = state.showsIntelligenceButton && state.settings.useAppleIntelligence ? candidates : []
        setIfChanged(\.intelligentWords, pictures.withKnownPictures(words))
        guard canUseIntelligence, WordPredictor.partialWord(in: context).isEmpty else {
            showIntelligentWords(words)
            return
        }

        let sentence = WordPredictor.currentSentence(in: context)
        let examples = predictor.recentSentences
        // Earlier sentences in the same text, so the meaning fits the conversation.
        let earlier = context.range(of: sentence, options: .backwards).map { String(context[..<$0.lowerBound]) } ?? ""
        predictNextPhrases(after: sentence, earlier: earlier, examples: examples, candidates: candidates)
        if !isPredictingPhrases {
            showIntelligentWords(words)
        }

        guard state.settings.useQuickWording, sentence.split(separator: " ").count >= 2 else { return }
        sentenceTask = Task { [weak self] in
            // Wait for a pause, so it doesn't work on every tap.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            self.state.isThinkingSentences = true
            let sentences = await IntelligenceFeatures.sentences(for: sentence, earlier: earlier, examples: examples)
            guard !Task.isCancelled else { return }
            self.state.isThinkingSentences = false
            self.state.intelligentSuggestions = sentences.map { IntelligentSuggestion(text: $0) }
        }
    }

    /// Prediction Intelligence on the Intelligence page: reads the whole sentence so far and predicts what comes next
    /// (1 to 4 words each), shown on the Intelligence page ahead of the keyboard's own
    /// next-word guesses. Only while that page is open, so the model isn't kept busy for
    /// nothing; opening the page starts it (see `onPageChange`).
    private func predictNextPhrases(after sentence: String, earlier: String, examples: [String], candidates: [AACWord]) {
        guard state.settings.useAppleIntelligence, state.isShowingIntelligence,
              !sentence.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        state.isThinkingPhrases = true
        isPredictingPhrases = true
        phraseTask = Task { [weak self] in
            // Wait for a pause, so it doesn't work on every tap.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            let phrases = await IntelligenceFeatures.nextPhrases(
                after: sentence,
                earlier: earlier,
                examples: examples,
                likelyWords: candidates.map(\.text)
            )
            guard !Task.isCancelled else { return }
            // A predicted single word that's also a guess keeps that tile (and its picture).
            let predicted = phrases.map { phrase in
                candidates.first { $0.text.caseInsensitiveCompare(phrase) == .orderedSame }
                    ?? WordPredictor.pictured(phrase, kind: .misc)
            }
            let shown = Set(predicted.map { $0.text.lowercased() })
            let rest = candidates.filter { !shown.contains($0.text.lowercased()) }
            // The Generating panel stays until every word has its picture.
            self.updatePictureOptions()
            let words = self.state.settings.showSymbols
                ? await self.pictures.withPictures(predicted + rest, after: sentence)
                : predicted + rest
            guard !Task.isCancelled else { return }
            self.isPredictingPhrases = false
            self.state.intelligentWords = words
            self.state.isThinkingPhrases = false
        }
    }

    /// Replaces the words of the current sentence with the chosen full sentence. Choosing
    /// another one right after replaces the whole earlier choice, even if it ended with a
    /// question or exclamation mark.
    private func insertIntelligentSuggestion(_ suggestion: IntelligentSuggestion) {
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""
        let deleteCount: Int
        if let last = lastInsertedSentence, before.hasSuffix(last) {
            deleteCount = last.count
        } else {
            let sentence = WordPredictor.currentSentence(in: before)
            let trailingSpaces = before.reversed().prefix { $0 == " " }.count
            deleteCount = sentence.count + trailingSpaces
        }
        for _ in 0..<deleteCount {
            proxy.deleteBackward()
        }
        let inserted = suggestion.text + " "
        proxy.insertText(inserted)
        lastInsertedSentence = inserted
        if state.settings.speakWords {
            speak(suggestion.text)
        }
        state.intelligentSuggestions = []
        updateSuggestions()
    }

    /// Shows the next-word suggestions in Apple Intelligence's order, on the device.
    /// Returns false when Apple Intelligence isn't used for this text, so the caller shows
    /// `standard` right away. Otherwise the bar is filled once: with Apple Intelligence's
    /// picks, or with `standard` if it doesn't answer in time. It never reshuffles.
    @discardableResult
    private func rerankWithAppleIntelligence(context: String, standard: [AACWord], candidates: [AACWord]) -> Bool {
        rankTask?.cancel()
        barPictureTask?.cancel()
        setIfChanged(\.isRankingSuggestions, false)
        guard state.settings.useAppleIntelligence, PredictionRanker.isSupported,
              WordPredictor.partialWord(in: context).isEmpty else { return false }
        guard candidates.count > 1 else { return false }
        let sentence = WordPredictor.currentSentence(in: context)
        let earlier = context.range(of: sentence, options: .backwards).map { String(context[..<$0.lowerBound]) } ?? ""
        let key = sentence.lowercased() + "|" + candidates.map { $0.text.lowercased() }.joined(separator: ",")

        if let cached = rankedCache[key] {
            apply(ranked: cached, candidates: candidates, standard: standard)
            return true
        }
        // Only a loading shimmer shows until the answer (or the time limit), so words don't move.
        state.suggestions = []
        state.isRankingSuggestions = true
        rankTask = Task { [weak self] in
            // Wait until the taps pause before asking the model. Running it after every tap
            // in a quick run of taps kept the device busy and the keys' tap animations
            // stuttered or didn't show. A newer tap cancels this wait.
            try? await Task.sleep(for: Self.rankingPause)
            guard !Task.isCancelled else { return }
            let ranked = await PredictionRanker.rank(sentence: sentence, earlier: earlier, candidates: candidates.map(\.text))
            // A newer change cancels this task. (Comparing the text again isn't reliable: after
            // a return, iOS can report the text before the cursor differently each time, which
            // left the bar empty.)
            guard !Task.isCancelled, let self else { return }
            self.state.isRankingSuggestions = false
            if let ranked, !ranked.isEmpty {
                if self.rankedCache.count > 200 { self.rankedCache.removeAll() }
                self.rankedCache[key] = ranked
                self.apply(ranked: ranked, candidates: candidates, standard: standard)
            } else {
                self.showSuggestions(standard)
            }
        }
        return true
    }

    /// How long the taps must pause before On-Device AI picks the next words.
    private static let rankingPause: Duration = .milliseconds(350)

    /// Fills the suggestion bar with Apple Intelligence's picks, topped up with the
    /// predictor's own, and puts them first on the Apple Intelligence page.
    private func apply(ranked: [String], candidates: [AACWord], standard: [AACWord]) {
        let byText = Dictionary(candidates.map { ($0.text.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var words = ranked.compactMap { byText[$0.lowercased()] ?? predictor.word(forSuggestion: $0, in: state.bank) }
        // Fill any empty places with the predictor's own picks.
        for word in standard where words.count < standard.count && !words.contains(where: { $0.text.lowercased() == word.text.lowercased() }) {
            words.append(word)
        }
        // Shown once each word has its picture (the shimmer stays until then).
        showSuggestions(Array(words.prefix(max(standard.count, 1))))
        if state.showsIntelligenceButton {
            let picked = Set(words.map { $0.text.lowercased() })
            let pageWords = words + state.intelligentWords.filter { !picked.contains($0.text.lowercased()) }
            if isPredictingPhrases {
                // Replaced (with pictures) when the prediction of what comes next arrives.
                state.intelligentWords = pageWords
            } else {
                showIntelligentWords(pageWords)
            }
        }
    }

    // MARK: - Learning sentences

    /// Whether this field may be learned from. Passwords, codes, email and web addresses,
    /// and numbers are never learned.
    private var canLearnSentences: Bool {
        let proxy = textDocumentProxy
        if proxy.isSecureTextEntry == true { return false }
        if let type = proxy.keyboardType,
           [.URL, .emailAddress, .numberPad, .phonePad, .decimalPad, .numbersAndPunctuation, .asciiCapableNumberPad, .webSearch].contains(type) {
            return false
        }
        if let contentType = proxy.textContentType, let content = contentType {
            let privateTypes: Set<UITextContentType> = [
                .password, .newPassword, .oneTimeCode, .username, .emailAddress, .telephoneNumber,
                .creditCardNumber, .creditCardSecurityCode, .creditCardExpiration, .URL,
                .fullStreetAddress, .postalCode, .streetAddressLine1, .streetAddressLine2,
            ]
            if privateTypes.contains(content) { return false }
        }
        return true
    }

    /// The sentence most recently learned, so tapping "." or "!" again and again doesn't
    /// learn (and save) the same sentence each time.
    private var lastLearnedSentence = ""

    /// Learns the last sentence in `text` (including dictated or pasted words).
    private func learnSentence(endingAt text: String) {
        guard canLearnSentences else { return }
        let sentence = WordPredictor.currentSentence(in: text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard sentence.contains(where: \.isLetter), sentence != lastLearnedSentence else { return }
        lastLearnedSentence = sentence
        predictor.learnSentence(sentence)
        predictor.save()
        unsavedLearnCount = 0
    }

    private func insertReturn() {
        learnSentence(endingAt: textDocumentProxy.documentContextBeforeInput ?? "")
        textDocumentProxy.insertText("\n")
    }

    /// Inserts punctuation directly after the previous word (removing the trailing space).
    private func insertPunctuation(_ mark: String) {
        let proxy = textDocumentProxy
        if [".", "?", "!"].contains(mark) {
            learnSentence(endingAt: proxy.documentContextBeforeInput ?? "")
        }
        if proxy.documentContextBeforeInput?.last == " " {
            proxy.deleteBackward()
        }
        proxy.insertText(mark + " ")
        updateSuggestions()
    }

    /// Sentence punctuation snaps onto the previous word (like the . and ? keys);
    /// every other symbol is typed exactly where the cursor is.
    private func insertSymbol(_ symbol: String) {
        if KeyboardSymbols.sentencePunctuation.contains(symbol) {
            insertPunctuation(symbol)
        } else {
            textDocumentProxy.insertText(symbol)
            updateSuggestions()
        }
    }

    /// Deletes the word before the cursor (plus any trailing whitespace), like an AAC "delete word" key.
    private func deleteWord() {
        let proxy = textDocumentProxy
        let before = Array(proxy.documentContextBeforeInput ?? "")
        var chars = before
        var count = 0

        while let last = chars.last, last.isWhitespace {
            chars.removeLast()
            count += 1
        }
        while let last = chars.last, !last.isWhitespace {
            chars.removeLast()
            count += 1
        }

        for _ in 0..<max(count, 1) {
            proxy.deleteBackward()
        }
        // If that was the word just tapped, it was probably a mis-tap: don't learn from it.
        let deletedWord = String(before.suffix(count)).trimmingCharacters(in: .whitespaces)
        predictor.forgetLastLearned(ifItWas: deletedWord)
        // Clearing the text with delete isn't sending a message, so nothing is learned.
        lastContext = proxy.documentContextBeforeInput ?? ""
        updateSuggestions()
    }

    /// True when the text before the cursor is empty or ends a sentence.
    private func startsNewSentence(_ before: String) -> Bool {
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        guard let last = trimmed.last else { return true }
        return ".!?\n".contains(last)
    }

    // MARK: - Speech

    private func toggleSpeech() {
        state.settings.speakWords.toggle()
        // Saved from the app's own settings, not the screen-adjusted ones, so the inner
        // screen's sizes don't overwrite the usual ones.
        // Only persists when Full Access is on; otherwise it lasts for this session.
        savedSettings.speakWords = state.settings.speakWords
        SharedStorage.saveSettings(savedSettings)
    }

    private func speakTextBeforeCursor() {
        let text = (textDocumentProxy.documentContextBeforeInput ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        speak(text)
    }

    private func speak(_ text: String) {
        // A Personal Voice needs the keyboard's own permission; ask the first time.
        SpeechHelper.requestPersonalVoiceIfNeeded(settings: state.settings)
        // Interrupt any current speech so rapid taps stay responsive.
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        synthesizer.speak(SpeechHelper.utterance(for: text, settings: state.settings))
    }
}

/// The keyboard's input view, opted in to the standard keyboard click sound.
private final class ClickableInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
