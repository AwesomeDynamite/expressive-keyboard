//
//  WordBankStore.swift
//  AAC-Keyboard
//
//  Owns the editable word bank and keyboard settings, saving every change
//  to the shared App Group so the keyboard picks it up.
//

import SwiftUI

@MainActor
@Observable
final class WordBankStore {
    var bank: WordBank {
        didSet { SharedStorage.saveWordBank(bank) }
    }

    var settings: KeyboardSettings {
        didSet {
            guard settings != oldValue else { return }
            SharedStorage.saveSettings(settings)
        }
    }

    /// This device's kind, for size defaults and the keyboard height range.
    private(set) var deviceKind: KeyboardSettings.DeviceKind
    /// On first launch on a phone, whether to check for a folding display (iPhone Duo).
    @ObservationIgnored private var needsFoldableCheck: Bool

    /// Called once the app's window is up: on first launch on iPhone Duo, switches to its
    /// defaults (extra large buttons).
    func applyFoldableDefaultsIfNeeded(isFoldable: Bool) {
        guard needsFoldableCheck else { return }
        needsFoldableCheck = false
        guard isFoldable else { return }
        deviceKind = .foldable
        if settings.tileSize == KeyboardSettings.defaults(for: .phone).tileSize {
            settings.tileSize = KeyboardSettings.defaults(for: .foldable).tileSize
        }
    }

    /// Downloads from "Download More Words". Kept here so downloads continue between screens.
    let packDownloader = PictogramPackDownloader()

    init() {
        var loaded = SharedStorage.loadWordBank()
        // Bring in any words added to the built-in vocabulary since this bank was saved.
        loaded.mergeNewBuiltInWords()
        // The star now means Favorites, so the built-in Core category trades its old star
        // for building blocks. Only the untouched built-in emoji is changed.
        for index in loaded.categories.indices
        where loaded.categories[index].name == "Core" && ["⭐️", "⭐"].contains(loaded.categories[index].symbol) {
            loaded.categories[index].symbol = "🧱"
        }
        bank = loaded
        // iPad is known right away; iPhone Duo is found once the app's window appears
        // (see `applyFoldableDefaultsIfNeeded`).
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let kind: KeyboardSettings.DeviceKind = isPad ? .pad : .phone
        deviceKind = kind
        needsFoldableCheck = !SharedStorage.hasSavedSettings && !isPad
        settings = SharedStorage.loadSettings(defaultsFor: kind)
        // Persist on first launch so word IDs stay stable between app and keyboard.
        SharedStorage.saveWordBank(bank)    }

    // MARK: - Backup and sharing

    /// Brings in a word bank from a backup or shared file, either replacing this one
    /// or adding whatever it has that this one doesn't.
    func importBank(_ imported: WordBank, replacing: Bool) {
        if replacing {
            bank = imported
        } else {
            bank.merge(imported)
        }
        Task { await restoreMissingPictograms() }
    }

    /// Downloads chosen pictograms this device doesn't have yet (e.g. from a backup made
    /// on another device). Skipped quietly when offline; tried again next launch.
    func restoreMissingPictograms() async {
        await ARASAAC.saveMissing(in: bank)
    }

    /// Re-reads settings the keyboard may have changed (e.g. the speech toggle).
    func reloadSettings() {
        settings = SharedStorage.loadSettings(defaultsFor: deviceKind)
    }

    /// Replaces all categories, words, and phrases with the built-in word bank.
    func resetWordBank() {
        bank = .standard
    }

    /// Brings back any built-in categories that were deleted, leaving everything else as it is.
    /// Categories are matched by name, so a renamed built-in category also comes back.
    func restoreBuiltInCategories() {
        for builtIn in WordBank.standard.categories
        where !bank.categories.contains(where: { $0.name.localizedCaseInsensitiveCompare(builtIn.name) == .orderedSame }) {
            bank.categories.append(builtIn)
        }
        bank.sortCategoriesInBuiltInOrder()
    }

    /// Adds downloaded words to the category with the given name, creating it if needed.
    /// Words already in that category (or with a pictogram already in the bank) are skipped;
    /// the same word may be in other categories, where it can mean something else.
    func addDownloadedWords(_ entries: [MorePictogramPack.Entry], toCategoryNamed name: String, symbol: String) {
        let existing = bank.downloadedIndex
        var addedTexts: Set<String> = []
        let words = entries.compactMap { entry -> AACWord? in
            guard !existing.contains(entry, inPackNamed: name),
                  addedTexts.insert(entry.text.lowercased()).inserted else { return nil }
            return AACWord(text: entry.text, symbol: "", kind: entry.kind, pictogramID: entry.pictogramID)
        }
        guard !words.isEmpty else { return }
        if let index = bank.categories.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            bank.categories[index].words += words
        } else {
            bank.categories.append(AACCategory(name: name, symbol: symbol, words: words))
        }
    }

    /// Puts every keyboard setting back to its default value.
    func resetSettings() {
        settings = KeyboardSettings.defaults(for: deviceKind)
    }

    /// Asks the keyboard to forget the word patterns it learned for predictions.
    func resetPredictions() {
        SharedStorage.requestPredictionReset()
    }

    /// Makes the keyboard forget the next-word choices Prediction Intelligence remembered.
    func resetPredictionIntelligence() {
        SharedStorage.requestPredictionIntelligenceReset()
    }

    /// Makes the keyboard forget the sentences Sentence Intelligence learned writing style from.
    func resetSentenceIntelligence() {
        SharedStorage.requestSentenceIntelligenceReset()
    }

    /// Restores the app to how it was on first launch: word bank, settings, and learned predictions.
    func resetEverything() {
        resetWordBank()
        resetSettings()
        resetPredictions()
    }

    // MARK: - Categories

    func category(_ id: AACCategory.ID) -> AACCategory? {
        bank.categories.first { $0.id == id }
    }

    private func index(of categoryID: AACCategory.ID) -> Int? {
        bank.categories.firstIndex { $0.id == categoryID }
    }

    @discardableResult
    func addCategory(name: String, symbol: String) -> AACCategory.ID {
        let category = AACCategory(name: name, symbol: symbol)
        bank.categories.append(category)
        return category.id
    }

    func updateCategory(_ id: AACCategory.ID, name: String, symbol: String) {
        guard let index = index(of: id) else { return }
        bank.categories[index].name = name
        bank.categories[index].symbol = symbol
    }

    func deleteCategory(_ id: AACCategory.ID) {
        bank.categories.removeAll { $0.id == id }
    }

    func moveCategories(from source: IndexSet, to destination: Int) {
        bank.categories.move(fromOffsets: source, toOffset: destination)
    }

    // MARK: - Words

    func addWord(_ word: AACWord, to categoryID: AACCategory.ID) {
        guard let index = index(of: categoryID) else { return }
        bank.categories[index].words.append(word)
    }

    /// Saves changes to a word, moving it to another category if needed.
    func updateWord(_ word: AACWord, from oldCategoryID: AACCategory.ID, to newCategoryID: AACCategory.ID) {
        guard let oldIndex = index(of: oldCategoryID) else { return }

        if oldCategoryID == newCategoryID {
            if let wordIndex = bank.categories[oldIndex].words.firstIndex(where: { $0.id == word.id }) {
                bank.categories[oldIndex].words[wordIndex] = word
            }
        } else {
            deleteWord(word.id, from: oldCategoryID)
            addWord(word, to: newCategoryID)
        }
    }

    /// Moves several words to another category, keeping their current order.
    func moveWords(_ wordIDs: Set<AACWord.ID>, from sourceID: AACCategory.ID, to destinationID: AACCategory.ID) {
        guard sourceID != destinationID,
              let sourceIndex = index(of: sourceID),
              let destinationIndex = index(of: destinationID) else { return }
        let moving = bank.categories[sourceIndex].words.filter { wordIDs.contains($0.id) }
        bank.categories[sourceIndex].words.removeAll { wordIDs.contains($0.id) }
        bank.categories[destinationIndex].words.append(contentsOf: moving)
    }

    func deleteWords(_ wordIDs: Set<AACWord.ID>, from categoryID: AACCategory.ID) {
        guard let index = index(of: categoryID) else { return }
        bank.categories[index].words.removeAll { wordIDs.contains($0.id) }
    }

    func deleteWord(_ wordID: AACWord.ID, from categoryID: AACCategory.ID) {
        guard let index = index(of: categoryID) else { return }
        bank.categories[index].words.removeAll { $0.id == wordID }
    }

    /// The category that currently holds a word.
    func categoryID(containing wordID: AACWord.ID) -> AACCategory.ID? {
        bank.categories.first { $0.words.contains { $0.id == wordID } }?.id
    }

    /// Finds a category to hold a new custom word, creating "My Words" if there are no categories.
    func categoryForNewWord(preferred: AACCategory.ID?) -> AACCategory.ID {
        if let preferred, category(preferred) != nil { return preferred }
        if let first = bank.categories.first { return first.id }
        return addCategory(name: "My Words", symbol: "✏️")
    }

    /// Every word whose text contains `query`, with the category it belongs to.
    func search(_ query: String) -> [(word: AACWord, category: AACCategory)] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return bank.categories.flatMap { category in
            category.words
                .filter { $0.text.localizedStandardContains(trimmed) }
                .map { (word: $0, category: category) }
        }
    }

    /// True when some category already has a word with exactly this text.
    func containsWord(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return bank.categories.contains { category in
            category.words.contains { $0.text.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
        }
    }

    func moveWords(in categoryID: AACCategory.ID, from source: IndexSet, to destination: Int) {
        guard let index = index(of: categoryID) else { return }
        bank.categories[index].words.move(fromOffsets: source, toOffset: destination)
    }

    func deleteWords(in categoryID: AACCategory.ID, at offsets: IndexSet) {
        guard let index = index(of: categoryID) else { return }
        bank.categories[index].words.remove(atOffsets: offsets)
    }

    // MARK: - Favorites

    func isFavorite(_ id: AACWord.ID) -> Bool {
        bank.isFavorite(id)
    }

    func setFavorite(_ id: AACWord.ID, _ isFavorite: Bool) {
        bank.setFavorite(id, isFavorite)
    }

    func toggleFavorite(_ id: AACWord.ID) {
        bank.setFavorite(id, !bank.isFavorite(id))
    }

    func removeFavorites(_ ids: Set<AACWord.ID>) {
        bank.favoriteIDs.removeAll { ids.contains($0) }
    }

    /// Reorders Favorites. Offsets refer to `bank.favorites` (which skips deleted words),
    /// so the stored IDs are first trimmed to match.
    func moveFavorites(from source: IndexSet, to destination: Int) {
        var ids = bank.favorites.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        bank.favoriteIDs = ids
    }

    func removeFavorites(at offsets: IndexSet) {
        var ids = bank.favorites.map(\.id)
        ids.remove(atOffsets: offsets)
        bank.favoriteIDs = ids
    }

    // MARK: - Phrases

    func phrase(_ id: AACWord.ID) -> AACWord? {
        bank.phrases.first { $0.id == id }
    }

    func addPhrase(_ phrase: AACWord) {
        bank.phrases.append(phrase)
    }

    func updatePhrase(_ phrase: AACWord) {
        guard let index = bank.phrases.firstIndex(where: { $0.id == phrase.id }) else { return }
        bank.phrases[index] = phrase
    }

    func deletePhrase(_ id: AACWord.ID) {
        bank.phrases.removeAll { $0.id == id }
    }

    func deletePhrases(_ ids: Set<AACWord.ID>) {
        bank.phrases.removeAll { ids.contains($0.id) }
    }

    func deletePhrases(at offsets: IndexSet) {
        bank.phrases.remove(atOffsets: offsets)
    }

    func movePhrases(from source: IndexSet, to destination: Int) {
        bank.phrases.move(fromOffsets: source, toOffset: destination)
    }

    /// True when a saved phrase already has exactly this text.
    func containsPhrase(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return bank.phrases.contains { $0.text.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
    }
}
