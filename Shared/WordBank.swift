//
//  WordBank.swift
//  Shared between the Expressive-Keyboard app and the ExpressiveKeyboard extension.
//
//  The data model for the word bank: categories that each hold a list of words.
//

import SwiftUI

/// Part of speech, used to color-code word tiles. Loosely based on the
/// Fitzgerald Key color system that many AAC devices use.
nonisolated enum WordKind: String, Codable, CaseIterable, Identifiable {
    case pronoun
    case verb
    case descriptor
    case noun
    case social
    case question
    case misc

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pronoun: "People & pronouns"
        case .verb: "Actions"
        case .descriptor: "Describing words"
        case .noun: "Things & places"
        case .social: "Social phrases"
        case .question: "Questions"
        case .misc: "Little words"
        }
    }

    var color: Color {
        switch self {
        case .pronoun: .yellow
        case .verb: .green
        case .descriptor: .blue
        case .noun: .orange
        case .social: .pink
        case .question: .purple
        case .misc: .gray
        }
    }
}

nonisolated struct AACWord: Identifiable, Hashable, Codable {
    var id = UUID()
    var text: String
    var symbol: String
    var kind: WordKind
    /// The ARASAAC pictogram chosen for this word. `nil` uses the built-in pictogram that
    /// matches the text (if any), `0` means no pictogram (show the emoji), and any other
    /// value is a pictogram the person picked from search.
    var pictogramID: Int?

    init(id: UUID = UUID(), text: String, symbol: String, kind: WordKind, pictogramID: Int? = nil) {
        self.id = id
        self.text = text
        self.symbol = symbol
        self.kind = kind
        self.pictogramID = pictogramID
    }

    /// Short initializer used by the built-in word list.
    init(_ text: String, _ symbol: String, _ kind: WordKind) {
        self.init(text: text, symbol: symbol, kind: kind)
    }
}

nonisolated struct AACCategory: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var symbol: String
    var words: [AACWord]

    init(id: UUID = UUID(), name: String, symbol: String, words: [AACWord] = []) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.words = words
    }
}


nonisolated struct WordBank: Codable, Equatable {
    /// Fixed ID for the virtual Phrases category shown first on the keyboard and in the app.
    static let phrasesCategoryID = UUID(uuidString: "FA7E0000-0000-4000-8000-00000000FA7E")!
    /// Fixed ID for the virtual Favorites category shown before Phrases.
    static let favoritesCategoryID = UUID(uuidString: "FA7E0000-0000-4000-8000-0000000057A2")!

    /// Bump when the built-in vocabulary or phrases grow so existing word banks pick them up.
    static let currentBuiltInVersion = 6

    var categories: [AACCategory]
    /// Saved multi-word phrases that insert all at once, in the order they appear.
    var phrases: [AACWord] = []
    /// Words and phrases the person starred, in the order they appear in Favorites.
    var favoriteIDs: [AACWord.ID] = []
    /// Which version of the built-in vocabulary this bank has been merged with.
    var builtInVersion: Int = WordBank.currentBuiltInVersion

    init(
        categories: [AACCategory],
        phrases: [AACWord] = [],
        favoriteIDs: [AACWord.ID] = [],
        builtInVersion: Int = WordBank.currentBuiltInVersion
    ) {
        self.categories = categories
        self.phrases = phrases
        self.favoriteIDs = favoriteIDs
        self.builtInVersion = builtInVersion
    }

    private enum CodingKeys: String, CodingKey {
        case categories, phrases, builtInVersion
        case favoriteIDs = "favorites"
        /// Much older banks saved favorite word IDs under this key; those words became phrases.
        case favoriteWordIDs
    }

    // Custom decoding so word banks saved by earlier versions still load.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        categories = try container.decode([AACCategory].self, forKey: .categories)
        phrases = try container.decodeIfPresent([AACWord].self, forKey: .phrases) ?? []
        builtInVersion = try container.decodeIfPresent(Int.self, forKey: .builtInVersion) ?? 1
        favoriteIDs = try container.decodeIfPresent([AACWord.ID].self, forKey: .favoriteIDs) ?? []

        // Carry earlier favorites over as phrases so nothing the person picked is lost.
        let favoriteIDs = try container.decodeIfPresent([AACWord.ID].self, forKey: .favoriteWordIDs) ?? []
        let allWords = categories.flatMap(\.words)
        for id in favoriteIDs {
            guard let word = allWords.first(where: { $0.id == id }),
                  !phrases.contains(where: { $0.text.localizedCaseInsensitiveCompare(word.text) == .orderedSame })
            else { continue }
            phrases.append(AACWord(text: word.text, symbol: word.symbol, kind: word.kind))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(categories, forKey: .categories)
        try container.encode(phrases, forKey: .phrases)
        try container.encode(favoriteIDs, forKey: .favoriteIDs)
        try container.encode(builtInVersion, forKey: .builtInVersion)
    }

    // MARK: Phrases

    /// A virtual category holding the phrases, or `nil` when there are none.
    var phrasesCategory: AACCategory? {
        guard !phrases.isEmpty else { return nil }
        return AACCategory(id: Self.phrasesCategoryID, name: "Phrases", symbol: "🗣️", words: phrases)
    }

    // MARK: Favorites

    /// The starred words and phrases, in Favorites order. IDs of deleted words are skipped.
    var favorites: [AACWord] {
        let all = categories.flatMap(\.words) + phrases
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return favoriteIDs.compactMap { byID[$0] }
    }

    func isFavorite(_ id: AACWord.ID) -> Bool {
        favoriteIDs.contains(id)
    }

    mutating func setFavorite(_ id: AACWord.ID, _ isFavorite: Bool) {
        if isFavorite {
            if !favoriteIDs.contains(id) { favoriteIDs.append(id) }
        } else {
            favoriteIDs.removeAll { $0 == id }
        }
    }

    /// A virtual category holding the favorites, or `nil` when there are none.
    var favoritesCategory: AACCategory? {
        let favorites = favorites
        guard !favorites.isEmpty else { return nil }
        return AACCategory(id: Self.favoritesCategoryID, name: "Favorites", symbol: "⭐", words: favorites)
    }

    /// Categories to show on the keyboard: Favorites and Phrases first (when there are any),
    /// then the rest.
    var keyboardCategories: [AACCategory] {
        [favoritesCategory, phrasesCategory].compactMap { $0 } + categories
    }

    // MARK: Built-in updates

    /// Adds built-in words, categories, and phrases that this bank doesn't have yet,
    /// without touching the person's own words or phrases.
    mutating func mergeNewBuiltInWords() {
        guard builtInVersion < Self.currentBuiltInVersion else { return }
        // Version 5 dropped the built-in Numbers category (the keyboard has its own number
        // keys). Remove it only if it's exactly as it was built in, so nobody loses their own words.
        if builtInVersion == 4 {
            categories.removeAll { category in
                category.name == "Numbers" && category.words.allSatisfy { Self.version4NumberWords.contains($0.text) }
            }
        }
        let standard = WordBank.standard
        // A word already anywhere in the bank isn't added again (some built-in words moved
        // to new categories, like drinks from Food to Drinks), except words the built-in
        // bank itself repeats in several categories (version 6), which are added to each
        // of those categories that doesn't have them yet.
        var everyWord = Set(categories.flatMap(\.words).map { $0.text.lowercased() })
        let repeated = Self.builtInRepeatedWords
        for builtIn in standard.categories {
            let existingCategory = categories.first { $0.name.localizedCaseInsensitiveCompare(builtIn.name) == .orderedSame }
            let inCategory = Set(existingCategory?.words.map { $0.text.lowercased() } ?? [])
            let newWords = builtIn.words.filter { word in
                let text = word.text.lowercased()
                if inCategory.contains(text) { return false }
                return !everyWord.contains(text) || repeated.contains(text)
            }
            everyWord.formUnion(newWords.map { $0.text.lowercased() })
            if let index = categories.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(builtIn.name) == .orderedSame }) {
                categories[index].words += newWords
            } else if !newWords.isEmpty {
                var category = builtIn
                category.words = newWords
                categories.append(category)
            }
        }
        // Version 4 reorganized the built-in categories into the usual AAC order.
        if builtInVersion < 4 {
            sortCategoriesInBuiltInOrder()
        }
        let existingPhrases = Set(phrases.map { $0.text.lowercased() })
        phrases += standard.phrases.filter { !existingPhrases.contains($0.text.lowercased()) }
        builtInVersion = Self.currentBuiltInVersion
    }

    /// Words the built-in bank puts in more than one category, because they're needed (or
    /// mean something else) in each, like "fish" in Food and Animals.
    nonisolated static let builtInRepeatedWords: Set<String> = {
        var counts: [String: Int] = [:]
        for category in WordBank.standard.categories {
            for text in Set(category.words.map { $0.text.lowercased() }) {
                counts[text, default: 0] += 1
            }
        }
        return Set(counts.filter { $0.value > 1 }.keys)
    }()

    /// The words in version 4's built-in Numbers category.
    private static let version4NumberWords: Set<String> = Set((0...20).map(String.init))
        .union(["30", "40", "50", "60", "70", "80", "90", "100", "1000", "second", "third", "fourth", "sixth"])

    /// Puts built-in categories in their built-in order, followed by the person's own
    /// categories in the order they had them.
    mutating func sortCategoriesInBuiltInOrder() {
        let order = Self.builtInCategoryOrder.map { $0.lowercased() }
        let ranked = categories.enumerated().map { offset, category in
            (rank: order.firstIndex(of: category.name.lowercased()) ?? order.count + offset, category: category)
        }
        categories = ranked.sorted { $0.rank < $1.rank }.map(\.category)
    }
}

// MARK: - Built-in word bank

extension WordBank {
    /// The built-in vocabulary (from BuiltInWordBank.json): everyday core words, a few thousand
    /// topic words with ARASAAC pictograms, and common phrases. Each call makes fresh IDs.
    nonisolated static var standard: WordBank {
        let file = BuiltInWordBankFile.shared
        return WordBank(
            categories: file.categories.map { category in
                AACCategory(name: category.name, symbol: category.symbol, words: category.words.map(\.word))
            },
            phrases: file.phrases.map(\.word)
        )
    }

    /// Built-in category names in their built-in order, for sorting.
    nonisolated static var builtInCategoryOrder: [String] {
        BuiltInWordBankFile.shared.categories.map(\.name)
    }
}
