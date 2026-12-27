//
//  SharedStorage.swift
//  Shared between the Expressive-Keyboard app and the ExpressiveKeyboard extension.
//
//  The app writes the word bank and settings into the App Group container;
//  the keyboard reads them. (Keyboards may always read the shared container,
//  but can only write to it when the person has turned on Full Access.)
//

import Foundation

nonisolated enum SharedStorage {
    static let appGroupID = "group.Alexander-Bindas.Expressive-Keyboard"

    private static let settingsKey = "keyboardSettings"
    private static let wordBankFileName = "WordBank.json"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    /// Location of the word bank file. Falls back to the app's own Application
    /// Support folder if the App Group isn't available (e.g. signing not set up yet).
    private static var wordBankURL: URL {
        let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: wordBankFileName)
    }

    // MARK: Chosen pictograms

    /// Folder holding pictograms the person picked from search, so they show offline and
    /// in the keyboard (which can always read the shared container).
    static var pictogramsDirectory: URL {
        let directory = (FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? URL.applicationSupportDirectory)
            .appending(path: "Pictograms", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func pictogramURL(for id: Int) -> URL {
        pictogramsDirectory.appending(path: "\(id).png")
    }

    static func hasSavedPictogram(_ id: Int) -> Bool {
        FileManager.default.fileExists(atPath: pictogramURL(for: id).path())
    }

    /// Deletes every saved pictogram and photo (Reset Everything).
    static func deleteSavedPictograms() {
        try? FileManager.default.removeItem(at: pictogramsDirectory)
    }

    static func savePictogram(_ pngData: Data, id: Int) throws {
        try pngData.write(to: pictogramURL(for: id), options: .atomic)
    }

    // MARK: Word bank

    static func loadWordBank() -> WordBank {
        guard let data = try? Data(contentsOf: wordBankURL),
              let bank = try? JSONDecoder().decode(WordBank.self, from: data) else {
            return .standard
        }
        return bank
    }

    static func saveWordBank(_ bank: WordBank) {
        guard let data = try? JSONEncoder().encode(bank) else { return }
        try? data.write(to: wordBankURL, options: .atomic)
    }

    // MARK: Settings

    /// The saved settings, or the defaults for `kind` if none were saved yet.
    static func loadSettings(defaultsFor kind: KeyboardSettings.DeviceKind = .phone) -> KeyboardSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let settings = try? JSONDecoder().decode(KeyboardSettings.self, from: data) else {
            return KeyboardSettings.defaults(for: kind)
        }
        return settings
    }

    /// Whether settings have been saved yet (false on first launch).
    static var hasSavedSettings: Bool {
        defaults.data(forKey: settingsKey) != nil
    }

    static func saveSettings(_ settings: KeyboardSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: settingsKey)
    }

    // MARK: Prediction reset

    private static let predictionResetKey = "predictionResetDate"

    /// Learned predictions live in the keyboard's private container, which the app can't
    /// touch, so the app leaves a timestamp here and the keyboard clears its data when it sees it.
    static func requestPredictionReset() {
        defaults.set(Date.now.timeIntervalSince1970, forKey: predictionResetKey)
    }

    /// When the app last asked for learned predictions to be cleared (0 if never).
    static var predictionResetDate: TimeInterval {
        defaults.double(forKey: predictionResetKey)
    }

    // MARK: Apple Intelligence resets

    private static let predictionIntelligenceResetKey = "predictionIntelligenceResetDate"
    private static let sentenceIntelligenceResetKey = "sentenceIntelligenceResetDate"

    /// Asks the keyboard to forget the next-word choices Prediction Intelligence remembered.
    static func requestPredictionIntelligenceReset() {
        defaults.set(Date.now.timeIntervalSince1970, forKey: predictionIntelligenceResetKey)
    }

    /// When the app last asked for Prediction Intelligence to be reset (0 if never).
    static var predictionIntelligenceResetDate: TimeInterval {
        defaults.double(forKey: predictionIntelligenceResetKey)
    }

    /// Asks the keyboard to forget the sentences Sentence Intelligence learns writing style from.
    static func requestSentenceIntelligenceReset() {
        defaults.set(Date.now.timeIntervalSince1970, forKey: sentenceIntelligenceResetKey)
    }

    /// When the app last asked for Sentence Intelligence to be reset (0 if never).
    static var sentenceIntelligenceResetDate: TimeInterval {
        defaults.double(forKey: sentenceIntelligenceResetKey)
    }
}
