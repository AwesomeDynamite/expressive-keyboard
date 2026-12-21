//
//  BuiltInPictograms.swift
//  Shared between the AAC-Keyboard app and the AACKeyboard extension.
//
//  The built-in word bank and which ARASAAC pictogram goes with each built-in word and phrase.
//  Both come from BuiltInWordBank.json, and the images are bundled in Pictograms.xcassets,
//  so everything works offline.
//
//  Pictographic symbols are property of the Government of Aragón and have been created by
//  Sergio Palao for ARASAAC (https://arasaac.org), which distributes them under
//  Creative Commons License BY-NC-SA 4.0.
//

import Foundation

/// The contents of BuiltInWordBank.json. Short keys keep the file small.
nonisolated struct BuiltInWordBankFile: Decodable {
    struct Word: Decodable {
        /// Text.
        let t: String
        /// Emoji (empty for words that only have a pictogram).
        let s: String
        /// Word kind (raw value of `WordKind`).
        let k: String
        /// ARASAAC pictogram ID.
        let p: Int?

        var word: AACWord {
            // A word repeated with another meaning (orange the fruit, orange the color)
            // carries its own picture; otherwise the picture is found by the word's text.
            let ownPicture = p.flatMap { $0 == BuiltInPictograms.ids[t.lowercased()] ? nil : $0 }
            return AACWord(text: t, symbol: s, kind: WordKind(rawValue: k) ?? .noun, pictogramID: ownPicture)
        }
    }

    struct Category: Decodable {
        let name: String
        let symbol: String
        let words: [Word]
    }

    let categories: [Category]
    let phrases: [Word]

    /// Loaded once from the app's (or keyboard's) bundle.
    static let shared: BuiltInWordBankFile = {
        guard let url = Bundle.main.url(forResource: "BuiltInWordBank", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(BuiltInWordBankFile.self, from: data) else {
            assertionFailure("BuiltInWordBank.json is missing or invalid")
            return BuiltInWordBankFile(categories: [], phrases: [])
        }
        return file
    }()
}

nonisolated enum BuiltInPictograms {
    /// ARASAAC pictogram ID for each built-in word and phrase (lowercased).
    static let ids: [String: Int] = {
        let file = BuiltInWordBankFile.shared
        let words = file.categories.flatMap(\.words) + file.phrases
        var ids: [String: Int] = [:]
        for word in words {
            guard let id = word.p else { continue }
            // The first occurrence wins if a word appears twice.
            ids[word.t.lowercased()] = ids[word.t.lowercased()] ?? id
        }
        return ids
    }()

    /// Every bundled pictogram, including the ones for repeated words with another meaning.
    static let allIDs: Set<Int> = {
        let file = BuiltInWordBankFile.shared
        return Set((file.categories.flatMap(\.words) + file.phrases).compactMap(\.p))
            .union(predictionIDs.values)
    }()

    /// The pictogram for a word, if it's one of the built-in ones.
    static func id(for text: String) -> Int? {
        ids[text.lowercased()]
    }
    // MARK: - Pictures for predicted words

    /// Bundled pictograms for words the predictor suggests that aren't in the word bank.
    static let predictionIDs: [String: Int] = [
        "a lot": 5521, "lot": 5521, "at": 7034, "be": 5465, "breathe": 34409, "door": 3244,
        "food": 4610, "friends": 25792, "funny": 24733, "job": 16087, "luck": 11164,
        "many": 7168, "much": 5521, "name": 27357, "of": 7074, "question": 7217,
        "see you": 6028, "time": 22631, "tv": 25498, "yours": 12281,
    ]

    /// Emoji for predicted words that have no fitting ARASAAC pictogram.
    static let predictionEmoji: [String: String] = [
        "911": "🚑", "about that": "💭", "done": "✅", "fine": "👌", "good day": "☀️",
        "happened": "❓", "idea": "💡", "longer": "⏳", "meet you": "🤝", "mine": "🙋",
        "nice day": "☀️", "not fair": "😠", "right": "✅", "so": "💬", "sure": "👍",
        "light": "💡", "yet": "⏳", "fair": "⚖️", "meet": "🤝",
    ]

    /// Small words that can be left off a suggestion to find its picture
    /// ("the doctor" → doctor, "help me" → help, "is my turn" → my turn).
    private static let fillerWords: Set<String> = [
        "the", "my", "to", "is", "a", "an", "for", "your", "are", "we", "do", "you", "me",
        "that", "it", "am", "was", "so", "at", "in", "on", "of", "i",
    ]

    /// Irregular forms and their base word.
    private static let baseForms: [String: String] = [
        "does": "do", "did": "do", "has": "have", "had": "have", "were": "are", "was": "is",
        "goes": "go", "went": "go", "gone": "go", "ate": "eat", "made": "make", "felt": "feel",
    ]

    /// The bundled pictogram for a predicted word or phrase: an exact match, then the same
    /// word without small filler words or endings ("playing" → play, "the doctor" → doctor).
    static func suggestionID(for text: String) -> Int? {
        bestMatch(for: text) { ids[$0] ?? predictionIDs[$0] }
    }

    /// ARASAAC's own pictogram for a predicted word that has no bundled one, found in the
    /// bundled list of ARASAAC keywords. The image itself comes from ARASAAC's server, only
    /// while the keyboard shows it (see `QuickPictures`).
    static func onlineID(for text: String) -> Int? {
        bestMatch(for: text) { keywordIDs[$0] }
    }

    /// The main ARASAAC pictogram for each English keyword, loaded when first needed.
    private static let keywordIDs: [String: Int] = {
        guard let url = Bundle.main.url(forResource: "ARASAACKeywords", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let ids = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
        return ids
    }()

    /// Tries the whole text, its base forms, then the text without leading or trailing filler
    /// words. Stops at a word with its own emoji, which fits better than a loose match.
    private static func bestMatch(for text: String, lookup: (String) -> Int?) -> Int? {
        var words = text.lowercased().split(separator: " ").map(String.init)
        while !words.isEmpty {
            let phrase = words.joined(separator: " ")
            for candidate in [phrase] + baseCandidates(for: phrase) {
                if let id = lookup(candidate) { return id }
            }
            if predictionEmoji[phrase] != nil { return nil }
            if words.count > 1, fillerWords.contains(words[0]) {
                words.removeFirst()
            } else if words.count > 1, let last = words.last, fillerWords.contains(last) {
                words.removeLast()
            } else {
                break
            }
        }
        return nil
    }

    /// An emoji for a predicted word without a pictogram (a speech bubble if nothing fits).
    static func suggestionEmoji(for text: String) -> String {
        let key = text.lowercased()
        if let emoji = predictionEmoji[key] { return emoji }
        let words = key.split(separator: " ").map(String.init)
        for word in words.reversed() {
            if let emoji = predictionEmoji[word] { return emoji }
        }
        return "💬"
    }

    /// Possible base forms of a word: "playing" → play, "coming" → come, "wants" → want.
    private static func baseCandidates(for word: String) -> [String] {
        var candidates: [String] = []
        if let base = baseForms[word] { candidates.append(base) }
        if word.hasSuffix("ing"), word.count > 4 {
            let stem = String(word.dropLast(3))
            candidates += [stem, stem + "e"]
            if let last = stem.last, stem.dropLast().last == last { candidates.append(String(stem.dropLast())) }
        }
        if word.hasSuffix("ies") { candidates.append(String(word.dropLast(3)) + "y") }
        if word.hasSuffix("es") { candidates.append(String(word.dropLast(2))) }
        if word.hasSuffix("s"), !word.hasSuffix("ss") { candidates.append(String(word.dropLast())) }
        if word.hasSuffix("ed"), word.count > 3 { candidates += [String(word.dropLast(2)), String(word.dropLast())] }
        return candidates
    }
}
