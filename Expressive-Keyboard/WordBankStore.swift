//
//  WordBankStore.swift
//  Expressive-Keyboard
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

    /// The message showing in the middle of the screen (like "Added to Favorites"), if any.
    var toast: AppToast?

    /// Words and phrases deleted in the last 30 days, newest first, so they can be recovered.
    private(set) var recentlyDeleted: [DeletedWord] {
        didSet { RecentItemsStorage.saveDeleted(recentlyDeleted) }
    }

    /// When words and phrases were added (downloaded or made), newest first, for Recently Added.
    private var recentlyAddedDates: [AddedWord] {
        didSet { RecentItemsStorage.saveAdded(recentlyAddedDates) }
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
        recentlyDeleted = RecentItemsStorage.loadDeleted().filter { !$0.hasExpired }
        recentlyAddedDates = RecentItemsStorage.loadAdded().filter { !$0.hasExpired }
        // Persist on first launch so word IDs stay stable between app and keyboard.
        SharedStorage.saveWordBank(bank)    }

    // MARK: - Backup and sharing

    /// Brings in a word bank from a backup or shared file, either replacing this one
    /// or adding whatever it has that this one doesn't. Returns once any missing
    /// pictograms have downloaded, so Settings can show it's still working.
    func importBank(_ imported: WordBank, replacing: Bool) async {
        if replacing {
            bank = imported
        } else {
            bank.merge(imported)
        }
        await restoreMissingPictograms()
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
        noteAdded(words.map(\.id))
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

    /// Bumped by Reset Everything, so the app's screens start over (first tab, nothing open).
    private(set) var resetCount = 0

    /// Restores the app to how it was when first installed: word bank, settings, learned
    /// predictions and On-Device AI memories, saved pictures and photos, recent searches, and
    /// the privacy agreement and setup guide, which show again right away.
    func resetEverything() {
        resetWordBank()
        resetSettings()
        resetPredictions()
        resetPredictionIntelligence()
        resetSentenceIntelligence()
        recentlyDeleted = []
        recentlyAddedDates = []
        // Pictures chosen from search, downloaded words' pictures, and own photos. Nothing
        // uses them anymore: the word bank and Recently Deleted were just reset.
        SharedStorage.deleteSavedPictograms()
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "recentPictogramSearches")
        defaults.removeObject(forKey: "hasAgreedToPrivacyPolicy")
        defaults.removeObject(forKey: "hasCompletedOnboarding")
        resetCount += 1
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

    /// Deletes a category. Its words go to Recently Deleted, from where each one can be
    /// recovered (bringing the category back if it's still gone).
    func deleteCategory(_ id: AACCategory.ID) {
        guard let category = category(id) else { return }
        bank.categories.removeAll { $0.id == id }
        noteDeleted(category.words, from: category)
    }

    func moveCategories(from source: IndexSet, to destination: Int) {
        bank.categories.move(fromOffsets: source, toOffset: destination)
    }

    // MARK: - Words

    func addWord(_ word: AACWord, to categoryID: AACCategory.ID) {
        guard let index = index(of: categoryID) else { return }
        bank.categories[index].words.append(word)
        noteAdded([word.id])
    }

    /// Saves changes to a word, moving it to another category if needed.
    func updateWord(_ word: AACWord, from oldCategoryID: AACCategory.ID, to newCategoryID: AACCategory.ID) {
        guard let oldIndex = index(of: oldCategoryID) else { return }

        if oldCategoryID == newCategoryID {
            if let wordIndex = bank.categories[oldIndex].words.firstIndex(where: { $0.id == word.id }) {
                bank.categories[oldIndex].words[wordIndex] = word
            }
        } else if let newIndex = index(of: newCategoryID) {
            // A move, not a delete: it doesn't go to Recently Deleted.
            bank.categories[oldIndex].words.removeAll { $0.id == word.id }
            bank.categories[newIndex].words.append(word)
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
        let category = bank.categories[index]
        bank.categories[index].words.removeAll { wordIDs.contains($0.id) }
        noteDeleted(category.words.filter { wordIDs.contains($0.id) }, from: category)
    }

    func deleteWord(_ wordID: AACWord.ID, from categoryID: AACCategory.ID) {
        deleteWords([wordID], from: categoryID)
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
        let category = bank.categories[index]
        bank.categories[index].words.remove(atOffsets: offsets)
        noteDeleted(offsets.map { category.words[$0] }, from: category)
    }

    // MARK: - Favorites

    func isFavorite(_ id: AACWord.ID) -> Bool {
        bank.isFavorite(id)
    }

    /// Stars or unstars a word or phrase, saying so in the middle of the screen with a
    /// haptic. Nothing shows if it was already that way (e.g. saving an unchanged editor).
    func setFavorite(_ id: AACWord.ID, _ isFavorite: Bool) {
        guard bank.isFavorite(id) != isFavorite else { return }
        bank.setFavorite(id, isFavorite)
        show(isFavorite ? .addedToFavorites : .removedFromFavorites)
    }

    func toggleFavorite(_ id: AACWord.ID) {
        setFavorite(id, !bank.isFavorite(id))
    }

    func removeFavorites(_ ids: Set<AACWord.ID>) {
        guard bank.favoriteIDs.contains(where: ids.contains) else { return }
        bank.favoriteIDs.removeAll { ids.contains($0) }
        show(.removedFromFavorites)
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
        show(.removedFromFavorites)
    }

    // MARK: - Phrases

    func phrase(_ id: AACWord.ID) -> AACWord? {
        bank.phrases.first { $0.id == id }
    }

    func addPhrase(_ phrase: AACWord) {
        bank.phrases.append(phrase)
        noteAdded([phrase.id])
    }

    func updatePhrase(_ phrase: AACWord) {
        guard let index = bank.phrases.firstIndex(where: { $0.id == phrase.id }) else { return }
        bank.phrases[index] = phrase
    }

    func deletePhrase(_ id: AACWord.ID) {
        deletePhrases([id])
    }

    func deletePhrases(_ ids: Set<AACWord.ID>) {
        let deleted = bank.phrases.filter { ids.contains($0.id) }
        bank.phrases.removeAll { ids.contains($0.id) }
        noteDeleted(deleted, from: nil)
    }

    func deletePhrases(at offsets: IndexSet) {
        let deleted = offsets.map { bank.phrases[$0] }
        bank.phrases.remove(atOffsets: offsets)
        noteDeleted(deleted, from: nil)
    }

    func movePhrases(from source: IndexSet, to destination: Int) {
        bank.phrases.move(fromOffsets: source, toOffset: destination)
    }

    /// True when a saved phrase already has exactly this text.
    func containsPhrase(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return bank.phrases.contains { $0.text.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
    }

    // MARK: - Messages

    /// Shows a message in the middle of the screen for a few seconds (see `ToastOverlay`).
    func show(_ toast: AppToast) {
        self.toast = toast
    }

    // MARK: - Recently Added

    /// How long words stay in Recently Deleted.
    static let recentDays = 30

    /// How long words stay in Recently Added: a week.
    static let recentlyAddedDays = 7

    /// The most words Recently Added shows; older ones drop off as new ones come in.
    static let recentlyAddedLimit = 50

    /// Words and phrases added in the last week that are still in the word bank, newest first.
    var recentlyAdded: [AACWord] {
        let all = bank.categories.flatMap(\.words) + bank.phrases
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return recentlyAddedDates
            .filter { !$0.hasExpired }
            .compactMap { byID[$0.wordID] }
            .prefix(Self.recentlyAddedLimit)
            .map { $0 }
    }

    private func noteAdded(_ ids: [AACWord.ID]) {
        guard !ids.isEmpty else { return }
        let now = Date.now
        let added = ids.reversed().map { AddedWord(wordID: $0, addedAt: now) }
        let newIDs = Set(ids)
        recentlyAddedDates = Array(
            (added + recentlyAddedDates.filter { !newIDs.contains($0.wordID) && !$0.hasExpired })
                .prefix(Self.recentlyAddedLimit)
        )
    }

    /// Takes words out of Recently Added (they stay in the word bank).
    func clearRecentlyAdded() {
        recentlyAddedDates = []
    }

    // MARK: - Recently Deleted

    /// Keeps deleted words for 30 days. `category` is `nil` for phrases.
    private func noteDeleted(_ words: [AACWord], from category: AACCategory?) {
        guard !words.isEmpty else { return }
        let now = Date.now
        let deleted = words.map { word in
            DeletedWord(
                word: word,
                categoryID: category?.id,
                categoryName: category?.name,
                categorySymbol: category?.symbol,
                deletedAt: now
            )
        }
        let ids = Set(words.map(\.id))
        recentlyDeleted = Array(
            (deleted + recentlyDeleted.filter { !ids.contains($0.id) && !$0.hasExpired })
                .prefix(500)
        )
        show(.movedToRecentlyDeleted(count: words.count))
    }

    /// Puts deleted words and phrases back where they were. A word whose category is gone
    /// goes back into a category with the same name, or a new one like the old one.
    func recoverDeleted(_ ids: Set<DeletedWord.ID>) {
        // Oldest deletions first, and each batch (like a whole category) in its original
        // order, so words go back in the order they were in. The list is newest first, with
        // each batch kept in order, so reverse the batches but not the words inside them.
        let chosen = recentlyDeleted.filter { ids.contains($0.id) }
        let batches = Dictionary(grouping: chosen, by: \.deletedAt)
        let recovering = batches.keys.sorted().flatMap { batches[$0] ?? [] }
        guard !recovering.isEmpty else { return }
        for item in recovering {
            if item.categoryID == nil {
                if !bank.phrases.contains(where: { $0.id == item.word.id }) {
                    bank.phrases.append(item.word)
                }
            } else {
                let index = bank.categories.firstIndex { $0.id == item.categoryID }
                    ?? bank.categories.firstIndex {
                        $0.name.localizedCaseInsensitiveCompare(item.categoryName ?? "") == .orderedSame
                    }
                    ?? {
                        bank.categories.append(AACCategory(
                            id: item.categoryID ?? UUID(),
                            name: item.categoryName ?? "My Words",
                            symbol: item.categorySymbol ?? "✏️"
                        ))
                        return bank.categories.count - 1
                    }()
                if !bank.categories[index].words.contains(where: { $0.id == item.word.id }) {
                    bank.categories[index].words.append(item.word)
                }
            }
        }
        recentlyDeleted.removeAll { ids.contains($0.id) }
        show(.recovered(count: recovering.count))
    }

    /// Deletes words from Recently Deleted for good.
    func deletePermanently(_ ids: Set<DeletedWord.ID>) {
        recentlyDeleted.removeAll { ids.contains($0.id) }
        bank.favoriteIDs.removeAll { ids.contains($0) }
    }
}

// MARK: - Recent items

/// A deleted word or phrase, kept for 30 days so it can be recovered.
struct DeletedWord: Codable, Identifiable, Hashable {
    var word: AACWord
    /// The category it was in, or `nil` for a phrase.
    var categoryID: AACCategory.ID?
    var categoryName: String?
    var categorySymbol: String?
    var deletedAt: Date

    var id: AACWord.ID { word.id }

    var hasExpired: Bool {
        deletedAt.addingTimeInterval(Double(WordBankStore.recentDays) * 86_400) < .now
    }

    /// Where recovering puts it back, for the screen and VoiceOver.
    var placeName: String {
        categoryID == nil ? String(localized: "Phrases") : (categoryName ?? String(localized: "My Words"))
    }
}

/// When a word or phrase was added, for Recently Added.
struct AddedWord: Codable, Hashable {
    var wordID: AACWord.ID
    var addedAt: Date

    var hasExpired: Bool {
        addedAt.addingTimeInterval(Double(WordBankStore.recentlyAddedDays) * 86_400) < .now
    }
}

/// Saves Recently Deleted and Recently Added in the app only, apart from the word bank, so
/// deleted words never end up in a backup or a word bank shared with someone else, and the
/// keyboard never loads them.
private enum RecentItemsStorage {
    private static let deletedKey = "recentlyDeleted"
    private static let addedKey = "recentlyAdded"

    static func loadDeleted() -> [DeletedWord] {
        load(deletedKey) ?? []
    }

    static func loadAdded() -> [AddedWord] {
        load(addedKey) ?? []
    }

    static func saveDeleted(_ items: [DeletedWord]) {
        save(items, key: deletedKey)
    }

    static func saveAdded(_ items: [AddedWord]) {
        save(items, key: addedKey)
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

// MARK: - Toast

/// A short message shown in the middle of the screen for a few seconds, with a haptic.
struct AppToast: Identifiable, Equatable {
    let id = UUID()
    var message: String
    var systemImage: String
    /// Whether it confirms something added (a success haptic) or taken away (a lighter tap).
    var isPositive: Bool

    static let addedToFavorites = AppToast(
        message: String(localized: "Added to Favorites"), systemImage: "star.fill", isPositive: true
    )
    static let removedFromFavorites = AppToast(
        message: String(localized: "Removed from Favorites"), systemImage: "star.slash", isPositive: false
    )

    static func movedToRecentlyDeleted(count: Int) -> AppToast {
        AppToast(
            message: count == 1
                ? String(localized: "Moved to Recently Deleted")
                : String(localized: "\(count) Moved to Recently Deleted"),
            systemImage: "trash",
            isPositive: false
        )
    }

    static func recovered(count: Int) -> AppToast {
        AppToast(
            message: count == 1
                ? String(localized: "Recovered")
                : String(localized: "\(count) Recovered"),
            systemImage: "arrow.uturn.backward.circle.fill",
            isPositive: true
        )
    }
}
