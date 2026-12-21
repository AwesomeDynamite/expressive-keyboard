//
//  KeyboardSettings.swift
//  Shared between the AAC-Keyboard app and the AACKeyboard extension.
//

import SwiftUI
import AVFoundation

/// User-adjustable options for how the keyboard looks and behaves.
nonisolated struct KeyboardSettings: Codable, Equatable {
    enum TileSize: String, Codable, CaseIterable, Identifiable {
        case small, medium, large, extraLarge, huge

        var id: String { rawValue }

        var title: String {
            switch self {
            case .small: "S"
            case .medium: "M"
            case .large: "L"
            case .extraLarge: "XL"
            case .huge: "XXL"
            }
        }

        var accessibilityName: String {
            switch self {
            case .small: "Small"
            case .medium: "Medium"
            case .large: "Large"
            case .extraLarge: "Extra large"
            case .huge: "Extra extra large"
            }
        }

        /// Narrowest a tile may get before the grid drops a column.
        var minWidth: CGFloat {
            switch self {
            case .small: 56
            case .medium: 72
            case .large: 96
            case .extraLarge: 124
            case .huge: 160
            }
        }

        var height: CGFloat {
            switch self {
            case .small: 52
            case .medium: 64
            case .large: 82
            case .extraLarge: 104
            case .huge: 136
            }
        }

        /// One step smaller than the tile's size would suggest, so the pictogram (which fills
        /// whatever room the label leaves) can be as big as possible. Small is already the
        /// smallest text style, so it stays the same.
        var labelFont: Font {
            switch self {
            case .small: .caption2
            case .medium: .caption2
            case .large: .footnote
            case .extraLarge: .subheadline
            case .huge: .body
            }
        }
    }

    static let heightRange: ClosedRange<Double> = 240...480

    var keyboardHeight: Double = 320
    var tileSize: TileSize = .large
    var showSymbols = true
    var showLabels = true
    var colorCoding = true
    var autoCapitalize = true
    /// Show a QuickType-style bar of predicted next words above the keyboard.
    var showPredictions = true
    /// Let Apple Intelligence (on the device, iOS 26 or later) pick the best predictions.
    var useAppleIntelligence = true
    var speakWords = true
    var speechRate: Double = Double(AVSpeechUtteranceDefaultSpeechRate)
    /// Identifier of the chosen `AVSpeechSynthesisVoice`, or `nil` for the system default.
    var voiceIdentifier: String?
    /// A light tap felt on every key press, like the system keyboard's haptic feedback.
    var hapticFeedback = true
    /// Language of the built-in words and predictions. English is the only one so far.
    var language: AppLanguage = .english
    /// Seconds a word must be held before it's typed, for people who brush keys by accident
    /// (like Touch Accommodations' Hold Duration). 0 types on a normal tap.
    var holdDuration: Double = 0
    /// Seconds after a key press during which more presses are ignored, for people with
    /// tremors (like Touch Accommodations' Ignore Repeat). 0 accepts every press.
    var ignoreRepeatDuration: Double = 0

    /// Choices offered for the two timing settings above, in seconds (0 is Off).
    static let holdDurationChoices: [Double] = [0, 0.3, 0.5, 1, 1.5, 2]
    static let ignoreRepeatChoices: [Double] = [0, 0.3, 0.5, 1, 2]

    init() {}

    // Custom decoding so settings saved by earlier versions (missing newer keys) still load
    // instead of resetting everything to defaults.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = KeyboardSettings()
        keyboardHeight = try container.decodeIfPresent(Double.self, forKey: .keyboardHeight) ?? defaults.keyboardHeight
        tileSize = try container.decodeIfPresent(TileSize.self, forKey: .tileSize) ?? defaults.tileSize
        showSymbols = try container.decodeIfPresent(Bool.self, forKey: .showSymbols) ?? defaults.showSymbols
        showLabels = try container.decodeIfPresent(Bool.self, forKey: .showLabels) ?? defaults.showLabels
        colorCoding = try container.decodeIfPresent(Bool.self, forKey: .colorCoding) ?? defaults.colorCoding
        autoCapitalize = try container.decodeIfPresent(Bool.self, forKey: .autoCapitalize) ?? defaults.autoCapitalize
        showPredictions = try container.decodeIfPresent(Bool.self, forKey: .showPredictions) ?? defaults.showPredictions
        useAppleIntelligence = try container.decodeIfPresent(Bool.self, forKey: .useAppleIntelligence) ?? defaults.useAppleIntelligence
        speakWords = try container.decodeIfPresent(Bool.self, forKey: .speakWords) ?? defaults.speakWords
        speechRate = try container.decodeIfPresent(Double.self, forKey: .speechRate) ?? defaults.speechRate
        voiceIdentifier = try container.decodeIfPresent(String.self, forKey: .voiceIdentifier)
        hapticFeedback = try container.decodeIfPresent(Bool.self, forKey: .hapticFeedback) ?? defaults.hapticFeedback
        // An unknown language (e.g. from a newer version) falls back to the default.
        language = (try? container.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? defaults.language
        holdDuration = try container.decodeIfPresent(Double.self, forKey: .holdDuration) ?? defaults.holdDuration
        ignoreRepeatDuration = try container.decodeIfPresent(Double.self, forKey: .ignoreRepeatDuration) ?? defaults.ignoreRepeatDuration
    }
}

/// Languages the word bank and predictions can use. More are on the way.
nonisolated enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case english = "en"

    var id: String { rawValue }

    /// The language's name, written in that language.
    var displayName: String {
        switch self {
        case .english: "English"
        }
    }
}

/// Builds speech utterances that respect the user's voice settings.
nonisolated enum SpeechHelper {
    static func utterance(for text: String, settings: KeyboardSettings) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = Float(settings.speechRate)
        if let identifier = settings.voiceIdentifier,
           let voice = AVSpeechSynthesisVoice(identifier: identifier) {
            utterance.voice = voice
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        }
        return utterance
    }
}

/// Grid sizing shared by the keyboard and the app's word bank editor.
nonisolated enum GridMetrics {
    /// Number of columns that fit `width`. When the display is folded (iPhone Duo),
    /// an even count is preferred so tiles divide cleanly on either side of the fold.
    static func columnCount(for width: CGFloat, minTileWidth: CGFloat, spacing: CGFloat, preferEven: Bool) -> Int {
        var count = max(1, Int((width + spacing) / (minTileWidth + spacing)))
        if preferEven, count > 1, count.isMultiple(of: 2) == false {
            count -= 1
        }
        return count
    }
}

extension GeometryProxy {
    /// True when a hardware division (the iPhone Duo fold) runs through this view.
    /// The API needs iOS 27.1; earlier systems run only on devices without a fold.
    var crossesDisplayDivision: Bool {
        if #available(iOS 27.1, *) {
            return !reservedRegions(kind: .division).isEmpty
        }
        return false
    }
}
