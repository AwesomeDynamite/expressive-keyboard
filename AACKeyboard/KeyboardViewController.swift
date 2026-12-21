//
//  KeyboardViewController.swift
//  AACKeyboard
//
//  Created by Alexander Bindas on 12/18/26.
//

import UIKit
import SwiftUI
import AVFoundation

class KeyboardViewController: UIInputViewController {

    private let state = KeyboardState(bank: SharedStorage.loadWordBank(), settings: SharedStorage.loadSettings())
    private let synthesizer = AVSpeechSynthesizer()
    /// Next-word predictions, learned from what this person taps.
    private var predictor = WordPredictor.load()
    private var heightConstraint: NSLayoutConstraint?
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
            insertPunctuation: { [weak self] mark in self?.insertPunctuation(mark) },
            insertSymbol: { [weak self] symbol in self?.insertSymbol(symbol) },
            insertSpace: { [weak self] in self?.textDocumentProxy.insertText(" ") },
            deleteWord: { [weak self] in self?.deleteWord() },
            returnKey: { [weak self] in self?.insertReturn() },
            speakText: { [weak self] in self?.speakTextBeforeCursor() },
            toggleSpeech: { [weak self] in self?.toggleSpeech() },
            nextKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            dismissKeyboard: { [weak self] in self?.dismissKeyboard() }
        )

        // Host the SwiftUI keyboard inside the input view.
        let feedback = KeyFeedback { [weak self] kind in self?.playKeyFeedback(kind) }
        let host = UIHostingController(
            rootView: AACKeyboardView(state: state, actions: actions)
                .environment(\.keyFeedback, feedback)
        )
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)

        // The keyboard height is user-configurable in the app's settings.
        let height = view.heightAnchor.constraint(equalToConstant: state.settings.keyboardHeight)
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
        state.settings = SharedStorage.loadSettings()
        // Reload so a "reset predictions" request from the app takes effect.
        predictor = WordPredictor.load()
        predictor.setLexicon(lexicon)
        lastContext = textDocumentProxy.documentContextBeforeInput ?? ""
        state.hasFullAccess = hasFullAccess
        heightConstraint?.constant = state.settings.keyboardHeight
        updateSuggestions()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        predictor.save()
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
        updateSuggestions()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        updateSuggestions()
    }

    override func viewWillLayoutSubviews() {
        // iOS says when the keyboard needs its own globe key: on iPhones with a Home button
        // and on iPad. iPhones with Face ID (and others) already have a globe key below the
        // keyboard, so none is drawn there.
        state.showsGlobeKey = needsInputModeSwitchKey
        // iPad keyboards have a key to hide the keyboard; iPhones hide it by scrolling or tapping away.
        state.showsDismissKey = traitCollection.userInterfaceIdiom == .pad
        super.viewWillLayoutSubviews()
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

    /// Refreshes the suggestion bar from the text before the cursor.
    private func updateSuggestions() {
        guard state.settings.showPredictions else {
            state.suggestions = []
            return
        }
        let context = textDocumentProxy.documentContextBeforeInput ?? ""
        state.suggestions = predictor.suggestions(for: context, in: state.bank)
        rerankWithAppleIntelligence(context: context)
    }

    /// Lets Apple Intelligence reorder the next-word suggestions on the device. Only used if
    /// it answers quickly and the text hasn't changed, so the bar never shifts under a finger.
    private func rerankWithAppleIntelligence(context: String) {
        rankTask?.cancel()
        guard state.settings.useAppleIntelligence, PredictionRanker.isSupported,
              WordPredictor.partialWord(in: context).isEmpty else { return }
        let candidates = predictor.candidates(for: context, in: state.bank)
        guard candidates.count > 1 else { return }
        let sentence = WordPredictor.currentSentence(in: context)
        let shown = state.suggestions
        rankTask = Task { [weak self] in
            guard let ranked = await PredictionRanker.rank(sentence: sentence, candidates: candidates.map(\.text)),
                  !ranked.isEmpty, !Task.isCancelled, let self,
                  (textDocumentProxy.documentContextBeforeInput ?? "") == context,
                  state.suggestions == shown else { return }
            let byText = Dictionary(candidates.map { ($0.text.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
            var words = ranked.compactMap { byText[$0.lowercased()] ?? self.predictor.word(forSuggestion: $0, in: self.state.bank) }
            // Fill any empty places with the predictor's own picks.
            for word in shown where words.count < shown.count && !words.contains(where: { $0.text.lowercased() == word.text.lowercased() }) {
                words.append(word)
            }
            state.suggestions = Array(words.prefix(max(shown.count, 1)))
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

    /// Learns the last sentence in `text` (including dictated or pasted words).
    private func learnSentence(endingAt text: String) {
        guard canLearnSentences else { return }
        predictor.learnSentence(WordPredictor.currentSentence(in: text))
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
        // Only persists when Full Access is on; otherwise it lasts for this session.
        SharedStorage.saveSettings(state.settings)
    }

    private func speakTextBeforeCursor() {
        let text = (textDocumentProxy.documentContextBeforeInput ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        speak(text)
    }

    private func speak(_ text: String) {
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
