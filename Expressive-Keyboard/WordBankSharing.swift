//
//  WordBankSharing.swift
//  Expressive-Keyboard
//
//  Backing up, sharing, and importing word banks.
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Backup file

/// A word bank packaged as a file for backing up or sending to someone else
/// (AirDrop, Messages, Mail, Files…). It's plain JSON, so it opens anywhere.
nonisolated struct WordBankBackup {
    var bank: WordBank

    static let fileName = "Expressive Keyboard Word Bank.json"

    /// Writes the backup to a temporary file for the share sheet. Big word banks can
    /// take a moment, so Settings calls this off the main thread.
    func writeTemporaryFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: Self.fileName)
        try encoded().write(to: url, options: .atomic)
        return url
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(bank)
    }

    /// Reads a backup file chosen in the Files picker.
    static func load(from url: URL) throws -> WordBank {
        // Files from the picker live outside the app's sandbox until access is granted.
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(WordBank.self, from: data)
    }
}

extension WordBank {
    /// Adds everything from `other` that this bank doesn't have yet. Categories are matched
    /// by name and words by their text, so importing the same file twice adds nothing new.
    mutating func merge(_ other: WordBank) {
        for incoming in other.categories {
            if let index = categories.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(incoming.name) == .orderedSame }) {
                let existing = Set(categories[index].words.map { $0.text.lowercased() })
                let newWords = incoming.words.filter { !existing.contains($0.text.lowercased()) }
                categories[index].words.append(contentsOf: newWords.map(\.withNewID))
            } else {
                var category = incoming
                // Fresh IDs so a bank shared back and forth never ends up with duplicate IDs.
                category.id = UUID()
                category.words = incoming.words.map(\.withNewID)
                categories.append(category)
            }
        }

        let existingPhrases = Set(phrases.map { $0.text.lowercased() })
        phrases.append(contentsOf: other.phrases
            .filter { !existingPhrases.contains($0.text.lowercased()) }
            .map(\.withNewID))

        // Merged words get new IDs, so star the matching words here by their text.
        let otherPhraseIDs = Set(other.phrases.map(\.id))
        for favorite in other.favorites {
            let isPhrase = otherPhraseIDs.contains(favorite.id)
            let candidates = isPhrase ? phrases : categories.flatMap(\.words)
            if let match = candidates.first(where: { $0.text.localizedCaseInsensitiveCompare(favorite.text) == .orderedSame }) {
                setFavorite(match.id, true)
            }
        }
    }

    /// How many categories, words, and phrases the bank holds, for confirmation messages.
    var summary: String {
        let wordCount = categories.reduce(0) { $0 + $1.words.count }
        return "\(categories.count.counted("category", plural: "categories")), \(wordCount.counted("word")), and \(phrases.count.counted("phrase"))"
    }
}

private extension AACWord {
    var withNewID: AACWord {
        var copy = self
        copy.id = UUID()
        return copy
    }
}
