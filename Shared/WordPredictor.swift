//
//  WordPredictor.swift
//  Shared between the AAC-Keyboard app (for previews) and the AACKeyboard extension.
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
//     next one, filled in with common core words and the person's favorites.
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

    init() {
        model = Model()
    }

    private init(model: Model) {
        self.model = model
    }

    // MARK: - Persistence

    private static let storageKey = "predictionModel.v2"
    /// Where the first version stored simple word-pair counts; imported once, then removed.
    private static let legacyStorageKey = "learnedWordPairs"
    /// The most recent app-requested reset this keyboard has already applied.
    private static let handledResetKey = "handledPredictionResetDate"

    /// Learned data lives in the keyboard's own container (not the App Group),
    /// so it's saved even when Full Access is off.
    static func load() -> WordPredictor {
        let defaults = UserDefaults.standard

        // Forget everything learned if the app asked for a reset since we last looked.
        let resetDate = SharedStorage.predictionResetDate
        if resetDate > defaults.double(forKey: handledResetKey) {
            defaults.removeObject(forKey: storageKey)
            defaults.removeObject(forKey: legacyStorageKey)
            defaults.set(resetDate, forKey: handledResetKey)
        }

        if let data = defaults.data(forKey: storageKey),
           let model = try? JSONDecoder().decode(Model.self, from: data) {
            return WordPredictor(model: model)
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
        lastLearned = record(unit, afterTokens: context.tokens)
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

        var scores: [String: Double] = [:]
        addContextScores(to: &scores, context: context, index: index)
        addGrammarScores(to: &scores, context: context, index: index)
        applyPenalties(to: &scores, context: context, index: index)

        var results = phraseContinuations(for: context, phrases: bank.phrases)
        results += Self.ranked(scores).compactMap { word(for: $0, index: index) }
        return Self.deduplicated(results, excluding: context.tokens.last)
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
            for (rank, unit) in list.enumerated() where index[unit] != nil {
                scores[unit, default: 0] += weight / Double(rank + 1).squareRoot()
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

        // Everything the person might mean: bank words and words they've used before.
        var candidates = Set(index.keys.filter { $0.hasPrefix(prefix) && $0 != prefix })
        candidates.formUnion(model.vocabulary.filter { $0.hasPrefix(prefix) && $0 != prefix })

        var contextScores: [String: Double] = [:]
        addContextScores(to: &contextScores, context: context, index: index)
        addGrammarScores(to: &contextScores, context: context, index: index)

        var scores: [String: Double] = [:]
        for unit in candidates {
            // Context first; shorter (more likely meant) words break ties.
            scores[unit] = (contextScores[unit] ?? 0) + (index[unit] != nil ? 0.05 : 0) + 0.01 / Double(unit.count)
        }

        var results = Self.ranked(scores).compactMap { word(for: $0, index: index, matchingCaseOf: context.partial) }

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
    private func word(for unit: String, index: [String: AACWord], matchingCaseOf partial: String = "") -> AACWord? {
        if var word = index[unit] {
            // Completing "Wat" should show "Water", keeping the bank word's picture.
            if !partial.isEmpty, partial.first?.isUppercase == true {
                word.text = Self.matchCase(word.text, to: partial)
            }
            return word
        }
        guard model.vocabulary.contains(unit) else { return nil }
        let text = partial.isEmpty ? Self.displayText(for: unit) : Self.matchCase(unit, to: partial)
        return AACWord(text: text, symbol: "", kind: .misc)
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
    ]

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
