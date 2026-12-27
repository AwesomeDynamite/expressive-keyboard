//
//  WordPredictor.swift
//  Shared between the Expressive-Keyboard app (for previews) and the ExpressiveKeyboard extension.
//
//  QuickType-style suggestions for an AAC keyboard. People tap whole words rather than
//  letters, so the main job is predicting the *next* word. The predictor blends several
//  signals, strongest first:
//
//  1. Saved phrases: if the sentence so far starts one of the person's saved phrases,
//     offer the rest of it ("I need" → "to use the bathroom").
//  2. What this person has said before, after the same two words (trigram), then after
//     the same one word (bigram). Recent use counts more than old use.
//  3. Built-in AAC sentence patterns, used before much has been learned.
//  4. Grammar: the kind of the previous word (pronoun, verb, …) suggests the kind of the
//     next one, filled in with common core words and the person's favorites. English rules
//     (see PredictionGrammar) then keep suggestions grammatical: "he wants", "I am",
//     "to go", "an apple", making verb forms the word bank doesn't have.
//  5. Knowledge: the time of day ("good morning", "dinner"), common English words, and
//     iOS's own keyboard vocabulary (contact names and text replacements).
//
//  It learns from every word the person taps and, at the end of each sentence, from the
//  whole sentence, including words typed by dictation (never in password, email, number,
//  or web address fields).
//
//  If there's a partly typed word before the cursor (from dictation or another keyboard),
//  suggestions complete or correct that word instead, ranked by the same signals.
//
//  Everything is learned and stored on device, in the keyboard's own container.
//

import UIKit

nonisolated struct WordPredictor {
    /// How many suggestions the bar shows.
    static let suggestionCount = 3

    private var model: Model
    /// The last thing learned, so it can be taken back if the person deletes it right away.
    private var lastLearned: LearnedEvent?
    /// Positions in the current sentence already learned from taps, so learning the whole
    /// sentence at the end doesn't count them twice.
    private var learnedPositions: Set<Int> = []
    /// The last sentence learned, so the same sentence isn't learned twice.
    private var lastLearnedSentence = ""
    /// Contact names and text replacements from iOS (see `setLexicon`). Not saved; the
    /// keyboard asks iOS for them each time it opens.
    private var lexicon: [LexiconEntry] = []
    private var names: Set<String> = []
    /// The person's last few finished sentences, as they wrote them. Sentence Intelligence
    /// uses them as examples of how this person talks. Stored on the device only.
    private(set) var recentSentences: [String] = []
    private static let recentSentenceLimit = 15

    /// A word iOS knows for this person: a contact's name, or a text replacement
    /// ("omw" → "On my way!").
    struct LexiconEntry {
        var input: String
        var text: String
    }

    init() {
        model = Model()
    }

    private init(model: Model) {
        self.model = model
    }

    // MARK: - Persistence

    private static let storageKey = "predictionModel.v2"
    private static let recentSentencesKey = "recentSentences"
    /// Where the first version stored simple word-pair counts; imported once, then removed.
    private static let legacyStorageKey = "learnedWordPairs"
    /// The most recent app-requested reset this keyboard has already applied.
    private static let handledResetKey = "handledPredictionResetDate"
    /// The most recent Sentence Intelligence reset this keyboard has already applied.
    private static let handledSentenceResetKey = "handledSentenceIntelligenceResetDate"

    /// Learned data lives in the keyboard's own container (not the App Group),
    /// so it's saved even when Full Access is off.
    static func load() -> WordPredictor {
        let defaults = UserDefaults.standard

        // Forget everything learned if the app asked for a reset since we last looked.
        let resetDate = SharedStorage.predictionResetDate
        if resetDate > defaults.double(forKey: handledResetKey) {
            defaults.removeObject(forKey: storageKey)
            defaults.removeObject(forKey: legacyStorageKey)
            defaults.removeObject(forKey: recentSentencesKey)
            defaults.set(resetDate, forKey: handledResetKey)
        }
        // Resetting Sentence Intelligence forgets only the sentences it learns style from.
        let sentenceResetDate = SharedStorage.sentenceIntelligenceResetDate
        if sentenceResetDate > defaults.double(forKey: handledSentenceResetKey) {
            defaults.removeObject(forKey: recentSentencesKey)
            defaults.set(sentenceResetDate, forKey: handledSentenceResetKey)
        }

        let recent = defaults.stringArray(forKey: recentSentencesKey) ?? []
        if let data = defaults.data(forKey: storageKey),
           let model = try? JSONDecoder().decode(Model.self, from: data) {
            var predictor = WordPredictor(model: model)
            predictor.recentSentences = recent
            return predictor
        }

        // Bring over word pairs learned by the earlier version of the predictor.
        var predictor = WordPredictor()
        if let legacy = defaults.dictionary(forKey: legacyStorageKey) as? [String: [String: Int]] {
            predictor.importLegacy(legacy)
            predictor.save()
            defaults.removeObject(forKey: legacyStorageKey)
        }
        return predictor
    }

    func save() {
        var pruned = model
        pruned.prune()
        guard let data = try? JSONEncoder().encode(pruned) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
        UserDefaults.standard.set(recentSentences, forKey: Self.recentSentencesKey)
    }

    private mutating func importLegacy(_ legacy: [String: [String: Int]]) {
        for (previous, followers) in legacy {
            // The old format keyed sentence starts as "" and two-word entries like "can you" by both words.
            let tokens = Self.tokens(in: previous)
            for (next, count) in followers {
                for _ in 0..<min(count, 20) {
                    record(Self.normalized(next), afterTokens: tokens)
                }
            }
        }
    }

    // MARK: - Learning

    /// Records that `text` (a word or phrase) was inserted after `contextBefore`, the text before the cursor.
    mutating func learn(_ text: String, after contextBefore: String) {
        let unit = Self.normalized(text)
        guard !unit.isEmpty else { return }
        let context = Self.parse(contextBefore)
        if context.tokens.isEmpty { learnedPositions = [] }
        let start = context.tokens.count
        learnedPositions.formUnion(start..<(start + Self.tokens(in: unit).count))
        lastLearned = record(unit, afterTokens: context.tokens)
    }

    /// Learns a finished sentence, including words that weren't tapped (dictation, pasting),
    /// so predictions follow how this person really talks. Words already learned from taps
    /// aren't counted again, and anything that isn't a plain word (numbers, email or web
    /// addresses) is skipped.
    mutating func learnSentence(_ sentence: String) {
        defer {
            learnedPositions = []
            lastLearned = nil
        }
        let words = Self.tokens(in: sentence)
        let key = words.joined(separator: " ")
        guard !words.isEmpty, words.count <= 40, key != lastLearnedSentence else { return }
        lastLearnedSentence = key
        // Keep the sentence as written, as an example of this person's way of talking.
        let written = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.count >= 2, written.count <= 160 {
            recentSentences.removeAll { $0.lowercased() == written.lowercased() }
            recentSentences.append(written)
            recentSentences = Array(recentSentences.suffix(Self.recentSentenceLimit))
        }
        for index in words.indices where !learnedPositions.contains(index) && Self.isLearnableWord(words[index]) {
            record(words[index], afterTokens: Array(words[..<index]))
        }
    }

    private static func isLearnableWord(_ word: String) -> Bool {
        word.count <= 24 && word.allSatisfy { $0.isLetter || $0 == "'" || $0 == "-" }
    }

    /// Adds iOS's keyboard vocabulary: contact names (offered when completing a word and
    /// understood as people in sentences) and text replacements.
    mutating func setLexicon(_ entries: [LexiconEntry]) {
        lexicon = Array(entries.prefix(5000))
        names = Set(entries.compactMap { entry in
            // A name is its own input, a single capitalized word.
            guard entry.input == entry.text, entry.text.first?.isUppercase == true,
                  !entry.text.contains(" ") else { return nil }
            return entry.text.lowercased()
        })
    }

    /// Takes back the most recent `learn` if the person deleted that word right away,
    /// so a mis-tap doesn't keep showing up as a suggestion. `deletedText` is what was removed.
    mutating func forgetLastLearned(ifItWas deletedText: String) {
        guard let event = lastLearned else { return }
        let deleted = Self.normalized(deletedText)
        // Delete Word removes one word, so match the last word of a multi-word unit too.
        guard !deleted.isEmpty, event.unit == deleted || event.unit.hasSuffix(" " + deleted) else { return }
        for key in event.contextKeys {
            model.decrement(event.unit, in: key)
        }
        lastLearned = nil
    }

    /// Adds one use of `unit` after the given sentence tokens to every context level.
    @discardableResult
    private mutating func record(_ unit: String, afterTokens tokens: [String]) -> LearnedEvent {
        model.tick += 1
        var keys = [Model.unigramKey]
        if tokens.isEmpty {
            keys.append(Model.sentenceStartKey)
        } else {
            keys.append(Model.bigramKey(tokens[tokens.count - 1]))
            if tokens.count >= 2 {
                keys.append(Model.trigramKey(tokens[tokens.count - 2], tokens[tokens.count - 1]))
            }
        }
        for key in keys {
            model.increment(unit, in: key)
        }
        return LearnedEvent(unit: unit, contextKeys: keys)
    }

    // MARK: - Suggestions

    /// The partly typed word at the end of `contextBefore`, if any.
    static func partialWord(in contextBefore: String) -> String {
        parse(contextBefore).partial
    }

    /// Up to `suggestionCount` words or phrases to offer, given the text before the cursor.
    /// Main actor because completions use `UITextChecker`, which is main-actor isolated.
    @MainActor
    func suggestions(for contextBefore: String, in bank: WordBank) -> [AACWord] {
        let context = Self.parse(contextBefore)
        let index = Self.wordIndex(for: bank)

        if !context.partial.isEmpty {
            return completions(for: context, index: index)
        }

        return Self.deduplicated(rankedNextWords(for: context, bank: bank, index: index), excluding: context.tokens.last)
    }

    /// The bar's next words and the candidates for On-Device AI, from one scoring pass.
    struct NextWords {
        var suggestions: [AACWord]
        var candidates: [AACWord]
    }

    /// The same results as `suggestions(for:in:)` and `candidates(for:in:limit:)` when no
    /// word is partly typed, worked out once instead of twice. It doesn't need the main
    /// actor, so the keyboard runs it in the background and keys keep animating smoothly.
    /// Returns nil when a word is partly typed (completions need the main actor).
    func nextWords(for contextBefore: String, in bank: WordBank, candidateLimit: Int = 12) -> NextWords? {
        let context = Self.parse(contextBefore)
        guard context.partial.isEmpty else { return nil }
        let index = Self.wordIndex(for: bank)
        let ranked = rankedNextWords(for: context, bank: bank, index: index)
        var seen: Set<String> = []
        let candidates = ranked
            .filter { seen.insert(Self.normalized($0.text)).inserted && Self.normalized($0.text) != context.tokens.last }
            .prefix(candidateLimit)
        return NextWords(
            suggestions: Self.deduplicated(ranked, excluding: context.tokens.last),
            candidates: Array(candidates)
        )
    }

    /// More candidates than the bar shows, best first, for Apple Intelligence to choose from.
    @MainActor
    func candidates(for contextBefore: String, in bank: WordBank, limit: Int = 12) -> [AACWord] {
        let context = Self.parse(contextBefore)
        guard context.partial.isEmpty else { return [] }
        let index = Self.wordIndex(for: bank)
        var seen: Set<String> = []
        return rankedNextWords(for: context, bank: bank, index: index)
            .filter { seen.insert(Self.normalized($0.text)).inserted && Self.normalized($0.text) != context.tokens.last }
            .prefix(limit)
            .map { $0 }
    }

    /// A tile for a word Apple Intelligence suggested: the bank word with its picture, a word
    /// form of a bank word, or a plain word.
    @MainActor
    func word(forSuggestion text: String, in bank: WordBank) -> AACWord? {
        let unit = Self.normalized(text)
        guard !unit.isEmpty, unit.split(separator: " ").count <= 3,
              unit.allSatisfy({ $0.isLetter || $0 == "'" || $0 == " " || $0 == "-" }) else { return nil }
        let index = Self.wordIndex(for: bank)
        if let word = index[unit] { return word }
        return Self.pictured(Self.displayText(for: unit), kind: Self.builtInKinds[unit] ?? .misc)
    }

    /// Every next-word candidate, best first: saved-phrase endings, then everything scored.
    private func rankedNextWords(for context: ParsedContext, bank: WordBank, index: [String: AACWord]) -> [AACWord] {
        var scores: [String: Double] = [:]
        addContextScores(to: &scores, context: context, index: index)
        addTimeOfDayScores(to: &scores, context: context)
        addGrammarScores(to: &scores, context: context, index: index)
        applyPenalties(to: &scores, context: context, index: index)
        var derived: [String: AACWord] = [:]
        applyGrammarRules(to: &scores, derived: &derived, context: context, index: index)

        var results = phraseContinuations(for: context, phrases: bank.phrases)
        results += Self.ranked(scores).compactMap { word(for: $0, index: index, derived: derived) }
        return results
    }

    // MARK: Scoring

    /// Learned and built-in follow-ups for the current context.
    private func addContextScores(to scores: inout [String: Double], context: ParsedContext, index: [String: AACWord]) {
        let tokens = context.tokens
        let last = tokens.last
        let lastTwo = tokens.count >= 2 ? (tokens[tokens.count - 2], tokens[tokens.count - 1]) : nil

        // What this person has said after the same words. Two words of context beat one.
        if let lastTwo {
            add(model.probabilities(in: Model.trigramKey(lastTwo.0, lastTwo.1)), weight: Weight.learnedTrigram, to: &scores)
        }
        if let last {
            add(model.probabilities(in: Model.bigramKey(last)), weight: Weight.learnedBigram, to: &scores)
        } else {
            add(model.probabilities(in: Model.sentenceStartKey), weight: Weight.learnedBigram, to: &scores)
        }
        // Their overall favorites, as a gentle nudge.
        add(model.probabilities(in: Model.unigramKey), weight: Weight.learnedUnigram, to: &scores)

        // Built-in patterns, limited to words that are in the person's word bank.
        func addPattern(_ key: String, weight: Double) {
            guard let list = Self.patterns[key] else { return }
            for (rank, unit) in list.enumerated() {
                // Words in the person's bank (with pictures) come first; other common
                // words still count, so suggestions stay knowledgeable.
                let inBank = index[unit] != nil
                scores[unit, default: 0] += weight * (inBank ? 1 : 0.5) / Double(rank + 1).squareRoot()
            }
        }
        // When there's a two-word pattern ("can you"), lean on it over the one-word one ("you"),
        // which would suggest things like "can you want".
        var hasTrigramPattern = false
        if let lastTwo {
            let key = "\(lastTwo.0) \(lastTwo.1)"
            hasTrigramPattern = Self.patterns[key] != nil
            addPattern(key, weight: Weight.builtInTrigram)
        }
        addPattern(last ?? "", weight: hasTrigramPattern ? Weight.builtInBigram * 0.3 : Weight.builtInBigram)
    }

    /// Fills in likely words based on grammar: e.g. after a pronoun, actions are likely.
    private func addGrammarScores(to scores: inout [String: Double], context: ParsedContext, index: [String: AACWord]) {
        let previousKind: WordKind? = context.tokens.last.flatMap { index[$0]?.kind }
        let kindWeights: [WordKind: Double]
        if context.tokens.isEmpty {
            kindWeights = Self.sentenceStartKinds
        } else if let previousKind {
            kindWeights = Self.nextKinds[previousKind] ?? [:]
        } else {
            return
        }

        let favorites = model.probabilities(in: Model.unigramKey)
        for (unit, word) in index {
            guard let kindWeight = kindWeights[word.kind] else { continue }
            // Only words someone is likely to want: core vocabulary or the person's own favorites.
            let familiarity = (Self.coreFrequency[unit] ?? 0) + (favorites[unit] ?? 0) * 2
            guard familiarity > 0 else { continue }
            scores[unit, default: 0] += Weight.grammar * kindWeight * familiarity
        }
    }

    /// Greetings and meals that fit the time of day ("good morning", "dinner").
    private func addTimeOfDayScores(to scores: inout [String: Double], context: ParsedContext, now: Date = .now) {
        let hour = Calendar.current.component(.hour, from: now)
        let (greeting, meal): (String, String) = switch hour {
        case 5..<11: ("morning", "breakfast")
        case 11..<14: ("afternoon", "lunch")
        case 14..<17: ("afternoon", "snack")
        case 17..<21: ("evening", "dinner")
        default: ("night", "bed")
        }
        let last = context.tokens.last
        if context.tokens.isEmpty {
            scores["good \(greeting)", default: 0] += 0.4
        } else if last == "good" {
            scores[greeting, default: 0] += 1.5
        } else if let last, ["for", "eat", "have", "want", "make", "after", "before", "time"].contains(last) {
            scores[meal, default: 0] += 0.8
        } else if last == "to", hour >= 20 || hour < 5 {
            scores["bed", default: 0] += 0.6
        }
    }

    /// Makes suggestions grammatical for where the sentence is (see PredictionGrammar):
    /// boosts words that fit, demotes ones that don't ("I wants", "the go"), and offers
    /// verb forms the bank doesn't have ("she" → "wants", with the picture for "want").
    private func applyGrammarRules(
        to scores: inout [String: Double],
        derived: inout [String: AACWord],
        context: ParsedContext,
        index: [String: AACWord]
    ) {
        let kindOf: (String) -> WordKind? = { index[$0]?.kind ?? Self.builtInKinds[$0] }
        let isKnownVerb: (String) -> Bool = { kindOf($0) == .verb }
        let slot = PredictionGrammar.slot(after: context.tokens, kindOf: kindOf, isName: { names.contains($0) })
        guard slot != .start, slot != .other else { return }

        switch slot {
        case .thirdPersonSubject:
            // "she want" → "she wants": move each plain verb's score to its -s form.
            for (unit, score) in scores where !unit.contains(" ") && isKnownVerb(unit)
                && !PredictionGrammar.modals.contains(unit)
                && !PredictionGrammar.isThirdPersonForm(unit, isKnownVerb: isKnownVerb) {
                let form = PredictionGrammar.thirdPerson(of: unit)
                if index[form] == nil, derived[form] == nil {
                    derived[form] = Self.derivedWord(form, from: index[unit], kind: .verb)
                }
                scores[form, default: 0] += score
            }
            scores["is", default: 0] = max(scores["is"] ?? 0, 0.3)
        case .baseSubject(let subject):
            if let be = PredictionGrammar.beForm(for: subject) {
                scores[be, default: 0] = max(scores[be] ?? 0, 0.25)
            }
        default:
            break
        }

        for unit in scores.keys {
            let kind = derived[unit]?.kind ?? kindOf(unit) ?? kindOf(String(unit.split(separator: " ").first ?? ""))
            scores[unit, default: 0] *= PredictionGrammar.fit(unit, slot: slot, kind: kind, isKnownVerb: isKnownVerb)
        }
    }

    /// A word form ("wants") shown with its base word's picture ("want").
    private static func derivedWord(_ text: String, from base: AACWord?, kind: WordKind) -> AACWord {
        guard let base else { return pictured(text, kind: kind) }
        return AACWord(text: text, symbol: base.symbol, kind: base.kind, pictogramID: base.resolvedPictogramID ?? base.pictogramID)
    }

    /// Avoids repeating what's already been said in this sentence.
    private func applyPenalties(to scores: inout [String: Double], context: ParsedContext, index: [String: AACWord]) {
        let used = Set(context.tokens)
        for unit in scores.keys {
            let unitTokens = Self.tokens(in: unit)
            if unitTokens.first == context.tokens.last {
                // "want" → "want" or "I" → "I want" stutters.
                scores[unit, default: 0] *= 0.05
            } else if let kind = index[unit]?.kind,
                      [.noun, .descriptor, .social, .question].contains(kind),
                      !used.isDisjoint(with: unitTokens) {
                scores[unit, default: 0] *= 0.35
            }
        }
    }

    /// If the sentence so far is the start of a saved phrase, offers the rest of it.
    private func phraseContinuations(for context: ParsedContext, phrases: [AACWord]) -> [AACWord] {
        guard !context.tokens.isEmpty else { return [] }
        var matches: [(word: AACWord, remaining: Int, uses: Double)] = []
        for phrase in phrases {
            let phraseTokens = Self.tokens(in: phrase.text)
            let rawWords = phrase.text.split(whereSeparator: \.isWhitespace)
            guard phraseTokens.count == rawWords.count,
                  phraseTokens.count > context.tokens.count,
                  Array(phraseTokens.prefix(context.tokens.count)) == context.tokens else { continue }
            let rest = rawWords.dropFirst(context.tokens.count).joined(separator: " ")
                .trimmingCharacters(in: .punctuationCharacters.subtracting(["'"]))
            guard !rest.isEmpty else { continue }
            let uses = model.probabilities(in: Model.unigramKey)[Self.normalized(phrase.text)] ?? 0
            matches.append((AACWord(text: rest, symbol: phrase.symbol, kind: phrase.kind), phraseTokens.count - context.tokens.count, uses))
        }
        // One continuation is plenty; prefer phrases the person uses, then the shortest finish.
        let best = matches.min {
            if $0.uses != $1.uses { return $0.uses > $1.uses }
            return $0.remaining < $1.remaining
        }
        return best.map { [$0.word] } ?? []
    }

    /// Completions (and spelling fixes) for a partly typed word, ranked by context.
    @MainActor
    private func completions(for context: ParsedContext, index: [String: AACWord]) -> [AACWord] {
        let prefix = Self.normalized(context.partial)
        guard !prefix.isEmpty else { return [] }

        // A text replacement the person set up in iOS ("omw" → "On my way!") comes first.
        var results: [AACWord] = lexicon
            .filter { $0.input.lowercased() == prefix && $0.input != $0.text }
            .prefix(1)
            .map { AACWord(text: $0.text, symbol: "", kind: .misc) }

        // Everything the person might mean: bank words, words they've used before, built-in
        // words, and their contacts' names.
        var candidates = Set(index.keys.filter { $0.hasPrefix(prefix) && $0 != prefix })
        candidates.formUnion(model.vocabulary.filter { $0.hasPrefix(prefix) && $0 != prefix })
        candidates.formUnion(Self.builtInKinds.keys.filter { $0.hasPrefix(prefix) && $0 != prefix })
        let matchingNames = names.filter { $0.hasPrefix(prefix) && $0 != prefix }
        candidates.formUnion(matchingNames)

        var contextScores: [String: Double] = [:]
        addContextScores(to: &contextScores, context: context, index: index)
        addGrammarScores(to: &contextScores, context: context, index: index)
        var derived: [String: AACWord] = [:]
        applyGrammarRules(to: &contextScores, derived: &derived, context: context, index: index)
        let kindOf: (String) -> WordKind? = { index[$0]?.kind ?? Self.builtInKinds[$0] }
        let slot = PredictionGrammar.slot(after: context.tokens, kindOf: kindOf, isName: { names.contains($0) })

        var scores: [String: Double] = [:]
        for unit in candidates {
            // Context first; shorter (more likely meant) words break ties.
            var score = (contextScores[unit] ?? 0) + (index[unit] != nil ? 0.05 : 0) + 0.01 / Double(unit.count)
            if matchingNames.contains(unit) { score += 0.03 }
            // Grammar counts here too, gently, since the person has already chosen the letters.
            let fit = PredictionGrammar.fit(unit, slot: slot, kind: kindOf(unit), isKnownVerb: { kindOf($0) == .verb })
            score *= fit.squareRoot()
            scores[unit] = score
        }

        results += Self.ranked(scores).compactMap { unit -> AACWord? in
            if matchingNames.contains(unit), index[unit] == nil {
                // Contacts' names keep their capital letter.
                return AACWord(text: unit.prefix(1).uppercased() + unit.dropFirst(), symbol: "", kind: .noun)
            }
            return word(for: unit, index: index, derived: derived, matchingCaseOf: context.partial)
        }

        // Top up with the system dictionary (shown without a picture).
        if results.count < Self.suggestionCount {
            let checker = UITextChecker()
            let language = Self.checkerLanguage
            let range = NSRange(location: 0, length: (context.partial as NSString).length)
            var extra = checker.completions(forPartialWordRange: range, in: context.partial, language: language) ?? []
            // A misspelled word gets spelling suggestions too, like the system keyboard.
            let misspelled = checker.rangeOfMisspelledWord(in: context.partial, range: range, startingAt: 0, wrap: false, language: language)
            if misspelled.location != NSNotFound {
                extra += checker.guesses(forWordRange: range, in: context.partial, language: language) ?? []
            }
            for text in extra {
                results.append(AACWord(text: Self.matchCase(text.lowercased(), to: context.partial), symbol: "", kind: .misc))
            }
        }
        return Self.deduplicated(results, excluding: nil)
    }

    // MARK: Helpers

    private func add(_ probabilities: [String: Double], weight: Double, to scores: inout [String: Double]) {
        for (unit, probability) in probabilities {
            scores[unit, default: 0] += probability * weight
        }
    }

    /// The tile to show for a unit: the bank word (with its picture) if there is one,
    /// otherwise a plain word the person has used before.
    private func word(
        for unit: String,
        index: [String: AACWord],
        derived: [String: AACWord] = [:],
        matchingCaseOf partial: String = ""
    ) -> AACWord? {
        if var word = index[unit] ?? derived[unit] {
            // Completing "Wat" should show "Water", keeping the bank word's picture.
            if !partial.isEmpty, partial.first?.isUppercase == true {
                word.text = Self.matchCase(word.text, to: partial)
            }
            return word
        }
        // Words they've used, or common words the predictor knows (shown with a matching
        // built-in pictogram when there is one).
        guard model.vocabulary.contains(unit) || Self.knownWords.contains(unit) else { return nil }
        let text = partial.isEmpty ? Self.displayText(for: unit) : Self.matchCase(unit, to: partial)
        return Self.pictured(text, kind: Self.builtInKinds[unit] ?? .misc)
    }

    /// A word that isn't in the bank, with the best picture for it: a bundled ARASAAC
    /// pictogram (of the word itself or its base form), or else an emoji.
    static func pictured(_ text: String, kind: WordKind) -> AACWord {
        if let id = BuiltInPictograms.suggestionID(for: text) {
            return AACWord(text: text, symbol: "", kind: kind, pictogramID: id)
        }
        return AACWord(text: text, symbol: BuiltInPictograms.suggestionEmoji(for: text), kind: kind)
    }

    private static func ranked(_ scores: [String: Double]) -> [String] {
        scores.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map(\.key)
    }

    /// Keeps the first `suggestionCount` distinct suggestions, skipping the previous word.
    /// Each slot starts with a different word ("help" and "help me" would waste a slot),
    /// unless there aren't enough other options to fill the bar.
    private static func deduplicated(_ words: [AACWord], excluding previous: String?) -> [AACWord] {
        var seen: Set<String> = []
        var firstWords: Set<String> = []
        var result: [AACWord] = []
        var overlapping: [AACWord] = []
        for word in words where result.count < suggestionCount {
            let key = normalized(word.text)
            guard !key.isEmpty, key != previous, seen.insert(key).inserted else { continue }
            if firstWords.insert(tokens(in: key).first ?? key).inserted {
                result.append(word)
            } else {
                overlapping.append(word)
            }
        }
        return result + overlapping.prefix(suggestionCount - result.count)
    }

    /// Every word and phrase in the bank, keyed by normalized text. Earlier entries win.
    private static func wordIndex(for bank: WordBank) -> [String: AACWord] {
        var index: [String: AACWord] = [:]
        for word in bank.categories.flatMap(\.words) + bank.phrases {
            let key = normalized(word.text)
            if !key.isEmpty, index[key] == nil { index[key] = word }
        }
        return index
    }

    @MainActor
    private static var checkerLanguage: String {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return UITextChecker.availableLanguages.first { $0.hasPrefix(code) } ?? "en_US"
    }

    /// Lowercased, with curly apostrophes straightened and surrounding punctuation removed.
    static func normalized(_ text: String) -> String {
        tokens(in: text).joined(separator: " ")
    }

    private static func tokens(in text: String) -> [String] {
        text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters.subtracting(["'"]).union(.symbols)) }
            .filter { !$0.isEmpty }
    }

    /// "i" and "i'm" are always capitalized; other learned words show as typed.
    private static func displayText(for unit: String) -> String {
        unit.split(separator: " ").map { word in
            word == "i" || word.hasPrefix("i'") ? "I" + word.dropFirst() : String(word)
        }.joined(separator: " ")
    }

    /// Matches a completion's capitalization to what the person started typing ("Hel" → "Hello").
    private static func matchCase(_ text: String, to partial: String) -> String {
        guard let first = partial.first, first.isUppercase, let textFirst = text.first else {
            return displayText(for: text)
        }
        if partial.count > 1, partial == partial.uppercased() { return text.uppercased() }
        return textFirst.uppercased() + text.dropFirst()
    }

    /// The current sentence's whole words, plus any partly typed word at the end.
    private struct ParsedContext {
        var tokens: [String]
        var partial: String
    }

    /// The sentence being typed: the text after the last . ! ? or new line.
    static func currentSentence(in contextBefore: String) -> String {
        let sentence = contextBefore
            .split(omittingEmptySubsequences: false, whereSeparator: { ".!?\n".contains($0) })
            .last.map(String.init) ?? ""
        return sentence.trimmingCharacters(in: .whitespaces)
    }

    private static func parse(_ contextBefore: String) -> ParsedContext {
        // Only the current sentence matters.
        let sentence = contextBefore
            .split(omittingEmptySubsequences: false, whereSeparator: { ".!?\n".contains($0) })
            .last.map(String.init) ?? ""
        let endsWithSpace = sentence.last?.isWhitespace ?? true
        var rawWords = sentence.split(whereSeparator: \.isWhitespace).map(String.init)

        var partial = ""
        if !endsWithSpace, let last = rawWords.popLast() {
            // Keep the person's original casing so completions can match it.
            partial = last
        }
        return ParsedContext(tokens: tokens(in: rawWords.joined(separator: " ")), partial: partial)
    }

    private struct LearnedEvent {
        var unit: String
        var contextKeys: [String]
    }
}

// MARK: - Learned model

nonisolated extension WordPredictor {
    /// How much each signal counts. Learned habits outrank built-in patterns, and two words
    /// of context outrank one, so suggestions get more personal and specific over time.
    private enum Weight {
        static let learnedTrigram = 4.0
        static let learnedBigram = 2.5
        static let builtInTrigram = 1.6
        static let builtInBigram = 1.0
        static let learnedUnigram = 0.3
        static let grammar = 0.25
    }

    /// Use counts per context, with a "clock" so recent use counts more than old use.
    private struct Model: Codable {
        struct Entry: Codable {
            var count: Double
            /// The `tick` when this was last used.
            var lastUsed: Int
        }

        /// Increases by one every time something is learned.
        var tick = 0
        /// Context key → word or phrase → use count.
        var contexts: [String: [String: Entry]] = [:]

        static let unigramKey = "u"
        static let sentenceStartKey = "^"
        static func bigramKey(_ previous: String) -> String { "1|" + previous }
        static func trigramKey(_ first: String, _ second: String) -> String { "2|\(first) \(second)" }

        /// After this many new uses, an old habit counts for about three quarters as much
        /// (never less than half), so the predictor adapts as the person's needs change.
        private static let halfLife = 400.0
        private static let maxEntriesPerContext = 60
        private static let maxContexts = 5000

        /// Every word or phrase the person has used.
        var vocabulary: Set<String> {
            Set(contexts[Self.unigramKey].map { Array($0.keys) } ?? [])
        }

        mutating func increment(_ unit: String, in key: String) {
            var entry = contexts[key]?[unit] ?? Entry(count: 0, lastUsed: tick)
            entry.count += 1
            entry.lastUsed = tick
            contexts[key, default: [:]][unit] = entry
        }

        mutating func decrement(_ unit: String, in key: String) {
            guard var entry = contexts[key]?[unit] else { return }
            entry.count -= 1
            if entry.count < 0.5 {
                contexts[key]?[unit] = nil
                if contexts[key]?.isEmpty == true { contexts[key] = nil }
            } else {
                contexts[key]?[unit] = entry
            }
        }

        /// Recency-weighted share of each word in a context (they add up to 1).
        func probabilities(in key: String) -> [String: Double] {
            guard let entries = contexts[key], !entries.isEmpty else { return [:] }
            var weighted: [String: Double] = [:]
            var total = 0.0
            for (unit, entry) in entries {
                let value = effectiveCount(entry)
                weighted[unit] = value
                total += value
            }
            // Smoothing: with only a few observations, don't be overconfident.
            total += 1
            return weighted.mapValues { $0 / total }
        }

        private func effectiveCount(_ entry: Entry) -> Double {
            let age = Double(max(tick - entry.lastUsed, 0))
            return entry.count * (0.5 + 0.5 * pow(0.5, age / Self.halfLife))
        }

        /// Keeps storage small by dropping the least useful entries and contexts.
        mutating func prune() {
            for (key, entries) in contexts where entries.count > Self.maxEntriesPerContext {
                let kept = entries.sorted { effectiveCount($0.value) > effectiveCount($1.value) }
                    .prefix(Self.maxEntriesPerContext)
                contexts[key] = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
            }
            if contexts.count > Self.maxContexts {
                let ranked = contexts.sorted {
                    $0.value.values.reduce(0) { $0 + effectiveCount($1) } > $1.value.values.reduce(0) { $0 + effectiveCount($1) }
                }
                contexts = Dictionary(uniqueKeysWithValues: ranked.prefix(Self.maxContexts).map { ($0.key, $0.value) })
            }
        }
    }
}

// MARK: - Built-in language knowledge

nonisolated extension WordPredictor {
    /// Common AAC follow-ups for one or two previous words ("" is the start of a sentence),
    /// most likely first. Only entries that are in the person's word bank are ever shown.
    private static let patterns: [String: [String]] = [
        "": ["i", "i want", "can you", "what", "i need help", "where", "yes", "no", "please", "can i", "help", "my", "it", "you", "let's", "i don't know", "thank you", "hi"],

        // Pronouns
        "i": ["want", "need", "feel", "like", "don't", "am", "can", "love", "have", "don't like", "think", "know", "was", "will", "can't", "see", "hate", "miss you"],
        "you": ["want", "are", "can", "like", "need", "go", "have", "too", "know", "were", "do", "see"],
        "we": ["can", "are", "go", "need", "want", "will", "have", "play", "eat"],
        "they": ["are", "want", "can", "need", "have", "go", "were"],
        "he": ["is", "wants", "can", "likes", "was", "needs"],
        "she": ["is", "wants", "can", "likes", "was", "needs"],
        "it": ["is", "hurts", "was", "is my turn", "please"],
        "me": ["too", "please", "more", "now", "a"],
        "my": ["turn", "mom", "dad", "friend", "head", "tummy", "stomach ache", "name is", "brother", "sister", "teacher"],
        "your": ["turn", "name", "mom", "dad", "friend"],

        // Verbs
        "want": ["to", "more", "that", "this", "it", "a", "the", "water", "snack", "help", "mom", "dad", "some", "to go"],
        "need": ["help", "to", "a", "more", "the", "water", "a break", "medicine", "bathroom", "you"],
        "like": ["to", "it", "that", "this", "you", "the", "pizza", "playing"],
        "don't": ["want", "like", "know", "feel", "need", "understand", "go", "do"],
        "don't like": ["it", "that", "this", "the"],
        "love": ["you", "it", "that", "this", "my"],
        "feel": ["happy", "sad", "sick", "tired", "hurt", "okay", "scared", "better", "worse", "angry", "good", "bad"],
        "am": ["happy", "tired", "hungry", "thirsty", "okay", "sad", "done", "sick", "scared", "excited", "not"],
        "is": ["it", "that", "this", "my", "here", "there", "the", "good", "not", "hot", "cold"],
        "are": ["you", "we", "they", "the", "here", "there"],
        "was": ["good", "fun", "bad", "it", "the"],
        "can": ["i", "you", "we", "have", "go", "help", "play", "eat", "get", "see"],
        "can't": ["breathe", "find", "do", "go", "see", "hear"],
        "will": ["you", "be", "go", "help"],
        "have": ["a", "more", "it", "that", "the", "some", "to", "fun", "pain", "a headache"],
        "get": ["more", "it", "that", "help", "up", "the", "a", "some", "out"],
        "give": ["me", "it", "you", "that", "the"],
        "go": ["to", "home", "outside", "now", "bathroom", "school", "back", "out", "the", "with"],
        "help": ["me", "please", "you", "with"],
        "make": ["it", "a", "the", "some", "me"],
        "take": ["a", "it", "the", "me", "medicine"],
        "eat": ["now", "more", "lunch", "dinner", "breakfast", "snack", "it", "the", "some", "pizza"],
        "drink": ["water", "juice", "milk", "more", "some", "the"],
        "play": ["with", "outside", "now", "more", "a", "the", "again"],
        "watch": ["tv", "a", "the", "movies", "it"],
        "see": ["you", "it", "the", "that", "mom", "dad", "the doctor"],
        "look": ["at", "here", "there", "this"],
        "turn": ["it", "on", "off", "the"],
        "stop": ["please", "it", "that", "now"],
        "wait": ["please", "for", "a", "here"],
        "let's": ["go", "play", "eat", "talk", "watch"],
        "think": ["so", "it", "that"],
        "know": ["that", "it", "you", "what"],
        "tell": ["me", "you", "them"],
        "call": ["mom", "dad", "the doctor", "me", "911"],
        "sit": ["down", "here", "with"],
        "come": ["here", "with", "on", "back", "home"],
        "read": ["a", "the", "it", "with"],
        "sleep": ["now", "please", "with"],

        // Little words
        "to": ["go", "eat", "drink", "play", "sleep", "see", "talk", "the", "watch", "be", "do", "have", "school", "bed"],
        "the": ["bathroom", "park", "store", "car", "doctor", "hospital", "beach", "library", "kitchen", "school", "door", "same"],
        "a": ["break", "snack", "drink", "little", "lot", "hug", "minute", "friend", "headache"],
        "some": ["water", "more", "help", "food", "snack"],
        "more": ["please", "water", "food", "time", "of", "juice"],
        "please": ["help", "stop", "more", "wait", "come"],
        "not": ["now", "good", "that", "okay", "yet", "today"],
        "and": ["i", "you", "then", "the", "a", "my", "we"],
        "with": ["me", "you", "mom", "dad", "my", "friend", "the"],
        "for": ["me", "you", "dinner", "lunch", "the"],
        "in": ["the", "my", "here", "a"],
        "on": ["the", "my", "it"],
        "at": ["home", "school", "the", "work"],
        "all": ["done", "day", "the"],
        "go to": ["the", "school", "bed", "the bathroom", "work"],
        "too": ["much", "loud", "hot", "cold", "big"],
        "very": ["happy", "sad", "tired", "hungry", "good", "much"],
        "so": ["much", "happy", "tired", "good"],

        // Questions and social
        "what": ["is", "time", "happened", "do you want", "are", "is that", "do", "now", "next"],
        "where": ["is", "are", "are we going", "is my"],
        "when": ["is", "are", "can", "do"],
        "who": ["is", "is that", "are"],
        "why": ["not", "is", "are", "do"],
        "how": ["are you", "many", "much", "long", "do", "is"],
        "can you": ["help", "help me", "please", "get", "come", "play", "give me", "do"],
        "can i": ["have", "go", "play", "eat", "get", "watch", "see", "please"],
        "do you": ["want", "like", "need", "have", "know", "want to"],
        "thank you": ["so much", "for"],
        "yes": ["please"],
        "no": ["thank you", "please", "more"],

        // Two-word contexts
        "i want": ["to", "more", "that", "this", "it", "a", "water", "snack", "mom", "dad", "to go", "help", "some"],
        "i need": ["help", "a break", "to", "the", "a", "water", "medicine", "you", "the bathroom"],
        "i feel": ["sick", "happy", "sad", "tired", "okay", "better", "worse", "scared", "hurt"],
        "i am": ["happy", "tired", "hungry", "thirsty", "okay", "sad", "done", "sick", "excited"],
        "i don't": ["want", "like", "know", "feel", "understand", "need"],
        "i like": ["it", "that", "you", "to", "this", "the"],
        "i have": ["a", "to", "pain", "a headache", "fever", "it"],
        "i can": ["do", "go", "help", "see"],
        "want to": ["go", "eat", "play", "watch", "sleep", "see", "talk", "drink", "read"],
        "need to": ["go", "eat", "sleep", "rest", "talk"],
        "like to": ["play", "eat", "go", "watch", "read"],
        "to the": ["bathroom", "park", "store", "doctor", "hospital", "beach", "library", "zoo", "movies"],
        "where is": ["my", "mom", "dad", "the", "it"],
        "what is": ["that", "it", "this", "your", "for dinner"],
        "it is": ["hot", "cold", "good", "bad", "okay", "my turn", "loud", "too"],
        "is it": ["my turn", "time", "hot", "okay", "done"],
        "how are": ["you"],
        "help me": ["please", "with"],
        "give me": ["more", "the", "a", "that", "it"],
        "let's go": ["to", "home", "outside", "now", "play"],
        "all done": ["please", "now"],

        // More everyday English
        "i'm": ["hungry", "tired", "okay", "happy", "sad", "done", "sorry", "not", "going", "sick", "fine", "ready", "here", "excited", "scared"],
        "it's": ["okay", "my turn", "hot", "cold", "fun", "time", "good", "too loud", "not fair", "mine"],
        "you're": ["welcome", "funny", "nice", "my friend", "right"],
        "we're": ["going", "done", "here", "ready", "friends"],
        "they're": ["here", "going", "nice", "my friends"],
        "he's": ["my", "here", "nice", "funny", "sad"],
        "she's": ["my", "here", "nice", "funny", "sad"],
        "i'll": ["be", "go", "do", "help", "see", "try", "wait"],
        "good": ["morning", "night", "job", "idea", "afternoon", "evening", "luck"],
        "thank": ["you"],
        "excuse": ["me"],
        "see you": ["later", "tomorrow", "soon", "too"],
        "love you": ["too", "so much"],
        "i love": ["you", "it", "that", "my", "this"],
        "i miss": ["you", "my", "home"],
        "i think": ["so", "it", "that", "i", "you"],
        "i know": ["that", "you", "it", "what"],
        "i was": ["hungry", "tired", "going", "scared", "sad", "happy"],
        "i can't": ["find", "do", "breathe", "hear", "see", "wait", "sleep"],
        "i'm not": ["hungry", "tired", "sure", "okay", "ready", "feeling"],
        "not feeling": ["well", "good"],
        "feel like": ["it", "playing", "eating", "sleeping"],
        "my name": ["is"],
        "nice to": ["meet you", "see you"],
        "how was": ["your day", "school", "it", "work"],
        "have a": ["good day", "nice day", "break", "snack", "question"],
        "can we": ["go", "play", "eat", "talk", "watch", "have"],
        "you want": ["to", "more", "some", "it", "this"],
        "want some": ["water", "more", "food", "juice"],
        "are you": ["okay", "ready", "coming", "sure", "hungry", "done", "here"],
        "is that": ["my", "yours", "okay", "right"],
        "where are": ["you", "we going", "my", "the"],
        "when is": ["it", "lunch", "dinner", "my turn"],
        "who is": ["that", "it", "there", "coming"],
        "how much": ["is", "longer", "time"],
        "how many": ["more"],
        "my head": ["hurts"],
        "my tummy": ["hurts"],
        "my stomach": ["hurts"],
        "it hurts": ["here", "a lot"],
        "go home": ["now", "please"],
        "turn on": ["the", "music", "the light", "the tv"],
        "turn off": ["the", "the light", "the tv", "the music"],
        "my turn": ["please", "now"],
        "let me": ["go", "see", "help", "try", "think", "do it"],
        "going to": ["the", "be", "go", "eat", "school"],
        "time to": ["go", "eat", "sleep", "play"],
        "time for": ["bed", "lunch", "dinner", "school", "a break"],
        "ready to": ["go", "eat", "play"],
        "hi": ["how are you", "mom", "dad", "friend"],
        "hello": ["how are you", "my"],
        "bye": ["see you later", "love you"],
        "sorry": ["about that", "i"],
        "okay": ["thank you", "good"],
        "he is": ["my", "here", "nice", "funny", "sad", "happy"],
        "she is": ["my", "here", "nice", "funny", "sad", "happy"],
        "it was": ["fun", "good", "bad", "okay", "great"],
        "does it": ["hurt", "work"],
        "did you": ["see", "eat", "like", "have"],
    ]

    /// The word type of every built-in word, so grammar works even for words the person
    /// removed from their bank.
    static let builtInKinds: [String: WordKind] = {
        var kinds: [String: WordKind] = [:]
        for word in WordBank.standard.categories.flatMap(\.words) {
            let key = normalized(word.text)
            if !key.isEmpty, kinds[key] == nil { kinds[key] = word.kind }
        }
        // Common words that might not be in the built-in bank.
        for pronoun in ["i", "you", "he", "she", "it", "we", "they", "me", "him", "her", "us", "them"] {
            kinds[pronoun] = .pronoun
        }
        for verb in ["am", "is", "are", "was", "were", "be", "has", "does", "goes", "wants", "needs", "likes"] {
            kinds[verb] = kinds[verb] ?? .verb
        }
        return kinds
    }()

    /// Words the predictor may suggest even when they aren't in the bank or learned.
    static let knownWords: Set<String> = {
        var words = Set(patterns.values.flatMap { $0 })
        words.formUnion(coreFrequency.keys)
        words.formUnion(["good morning", "good afternoon", "good evening", "good night", "morning",
                         "afternoon", "evening", "night", "breakfast", "lunch", "dinner", "snack", "bed"])
        return words
    }()

    /// After a word of one kind, how likely each kind of word is next.
    private static let nextKinds: [WordKind: [WordKind: Double]] = [
        .pronoun: [.verb: 1.0, .misc: 0.25, .descriptor: 0.2],
        .verb: [.misc: 0.7, .noun: 0.6, .pronoun: 0.5, .descriptor: 0.4],
        .descriptor: [.noun: 0.6, .misc: 0.4, .social: 0.2],
        .noun: [.misc: 0.6, .verb: 0.3, .descriptor: 0.2, .social: 0.2],
        .social: [.pronoun: 0.5, .social: 0.3, .misc: 0.2],
        .question: [.verb: 0.5, .pronoun: 0.5, .misc: 0.3],
        .misc: [.noun: 0.6, .verb: 0.5, .descriptor: 0.4, .pronoun: 0.3],
    ]

    private static let sentenceStartKinds: [WordKind: Double] = [
        .pronoun: 1.0, .question: 0.6, .social: 0.5, .verb: 0.3,
    ]

    /// Core vocabulary that makes up most of what people say, most common first,
    /// as a 0–1 familiarity score. Used to fill suggestions when there's no closer match.
    private static let coreFrequency: [String: Double] = {
        let words = [
            "i", "you", "it", "want", "the", "to", "a", "is", "go", "like", "more", "help", "not", "can",
            "do", "that", "this", "me", "my", "and", "need", "have", "get", "stop", "yes", "no", "please",
            "here", "there", "what", "where", "eat", "drink", "play", "feel", "good", "bad", "all done",
            "now", "later", "again", "with", "in", "on", "up", "down", "out", "some", "big", "little",
            "happy", "sad", "tired", "hungry", "thirsty", "sick", "okay", "we", "they", "he", "she",
            "mom", "dad", "home", "school", "water", "bathroom", "outside", "friend", "food", "look",
            "see", "make", "come", "turn", "put", "open", "finish", "wait", "know", "think", "love",
            "don't", "am", "are", "was", "will", "for", "but", "because", "then", "who", "when", "why",
            "how", "hurt", "hot", "cold", "fun", "different", "same", "thank you", "sorry", "hi", "bye",
        ]
        var scores: [String: Double] = [:]
        for (rank, word) in words.enumerated() where scores[word] == nil {
            scores[word] = 1 - Double(rank) / Double(words.count)
        }
        return scores
    }()
}
