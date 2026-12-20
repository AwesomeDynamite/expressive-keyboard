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
            AACWord(text: t, symbol: s, kind: WordKind(rawValue: k) ?? .noun)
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

    /// The pictogram for a word, if it's one of the built-in ones.
    static func id(for text: String) -> Int? {
        ids[text.lowercased()]
    }
}
