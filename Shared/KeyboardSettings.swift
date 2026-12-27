//
//  KeyboardSettings.swift
//  Shared between the Expressive-Keyboard app and the ExpressiveKeyboard extension.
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

    /// The kind of device, for the size defaults.
    enum DeviceKind {
        case phone
        /// A phone with a folding display, like iPhone Duo.
        case foldable
        case pad
    }

    static let heightRange: ClosedRange<Double> = 240...480
    /// iPad can make the keyboard much taller, nearly filling the screen. (The keyboard
    /// keeps it a little shorter than the screen, so the text being typed stays visible.)
    static let padHeightRange: ClosedRange<Double> = 240...1000

    static func heightRange(for kind: DeviceKind) -> ClosedRange<Double> {
        kind == .pad ? padHeightRange : heightRange
    }

    /// The defaults for a device: extra large buttons on iPad and iPhone Duo, and on iPad a
    /// 480 pt keyboard.
    static func defaults(for kind: DeviceKind) -> KeyboardSettings {
        var settings = KeyboardSettings()
        switch kind {
        case .phone:
            break
        case .foldable:
            settings.tileSize = .extraLarge
        case .pad:
            settings.tileSize = .extraLarge
            settings.keyboardHeight = 480
        }
        return settings
    }

    var keyboardHeight: Double = 360
    var tileSize: TileSize = .large
    /// iPhone Duo: the keyboard height and button size on the big inner screen. `nil` means
    /// the same as the outer screen (`keyboardHeight` and `tileSize`), which every other
    /// device uses.
    var innerKeyboardHeight: Double?
    var innerTileSize: TileSize?
    var showSymbols = true
    var showLabels = true
    var colorCoding = true
    var autoCapitalize = true
    /// Show a QuickType-style bar of predicted next words above the keyboard.
    var showPredictions = true
    /// Let Apple Intelligence (on the device, iOS 26 or later) pick the best predictions.
    var useAppleIntelligence = true
    /// Sentence Intelligence: offer the sentence typed so far, fixed.
    var useQuickWording = true
    /// Phrase Playground: offer phrase ideas when adding a word or phrase in the app.
    var usePhrasePlayground = true
    /// Make the keyboard's sparkle button glow when Apple Intelligence has a suggestion ready.
    var showsIntelligenceGlow = true
    var speakWords = true
    var speechRate: Double = Double(AVSpeechUtteranceDefaultSpeechRate)
    /// Identifier of the chosen `AVSpeechSynthesisVoice`, or `nil` for the system default.
    var voiceIdentifier: String?
    /// Whether `voiceIdentifier` is the person's own Personal Voice, which the keyboard has to
    /// ask permission for before it can use it.
    var usesPersonalVoice = false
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

    /// These settings as they apply on one of iPhone Duo's screens: on the inner screen, its
    /// own height and button size take the place of the usual ones.
    func forScreen(isInner: Bool) -> KeyboardSettings {
        guard isInner else { return self }
        var settings = self
        settings.keyboardHeight = innerKeyboardHeight ?? keyboardHeight
        settings.tileSize = innerTileSize ?? tileSize
        return settings
    }

    // Custom decoding so settings saved by earlier versions (missing newer keys) still load
    // instead of resetting everything to defaults.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = KeyboardSettings()
        keyboardHeight = try container.decodeIfPresent(Double.self, forKey: .keyboardHeight) ?? defaults.keyboardHeight
        tileSize = try container.decodeIfPresent(TileSize.self, forKey: .tileSize) ?? defaults.tileSize
        innerKeyboardHeight = try container.decodeIfPresent(Double.self, forKey: .innerKeyboardHeight)
        innerTileSize = try? container.decodeIfPresent(TileSize.self, forKey: .innerTileSize)
        showSymbols = try container.decodeIfPresent(Bool.self, forKey: .showSymbols) ?? defaults.showSymbols
        showLabels = try container.decodeIfPresent(Bool.self, forKey: .showLabels) ?? defaults.showLabels
        colorCoding = try container.decodeIfPresent(Bool.self, forKey: .colorCoding) ?? defaults.colorCoding
        autoCapitalize = try container.decodeIfPresent(Bool.self, forKey: .autoCapitalize) ?? defaults.autoCapitalize
        showPredictions = try container.decodeIfPresent(Bool.self, forKey: .showPredictions) ?? defaults.showPredictions
        useAppleIntelligence = try container.decodeIfPresent(Bool.self, forKey: .useAppleIntelligence) ?? defaults.useAppleIntelligence
        useQuickWording = try container.decodeIfPresent(Bool.self, forKey: .useQuickWording) ?? defaults.useQuickWording
        usePhrasePlayground = try container.decodeIfPresent(Bool.self, forKey: .usePhrasePlayground) ?? defaults.usePhrasePlayground
        showsIntelligenceGlow = try container.decodeIfPresent(Bool.self, forKey: .showsIntelligenceGlow) ?? defaults.showsIntelligenceGlow
        speakWords = try container.decodeIfPresent(Bool.self, forKey: .speakWords) ?? defaults.speakWords
        speechRate = try container.decodeIfPresent(Double.self, forKey: .speechRate) ?? defaults.speechRate
        voiceIdentifier = try container.decodeIfPresent(String.self, forKey: .voiceIdentifier)
        usesPersonalVoice = try container.decodeIfPresent(Bool.self, forKey: .usesPersonalVoice) ?? defaults.usesPersonalVoice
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

    /// Asks once for permission to use Personal Voice when it's the chosen voice. Until it's
    /// granted, speech falls back to the standard voice for the language.
    static func requestPersonalVoiceIfNeeded(settings: KeyboardSettings) {
        guard settings.usesPersonalVoice,
              AVSpeechSynthesizer.personalVoiceAuthorizationStatus == .notDetermined else { return }
        AVSpeechSynthesizer.requestPersonalVoiceAuthorization { _ in }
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
    /// The active fold when it runs top to bottom (iPhone Duo partially folded like a book),
    /// in this view's coordinates, or nil.
    var verticalDivisionFrame: CGRect? {
        if #available(iOS 27.1, *),
           let frame = reservedRegions(kind: .division).first?.frame,
           frame.height > frame.width {
            return frame
        }
        return nil
    }

    /// True on a device with a folding display (iPhone Duo), folded or not.
    var hasFoldingDisplay: Bool {
        if #available(iOS 27.1, *) {
            return !reservedRegions(kind: .division, options: .includeInactive).isEmpty
        }
        return false
    }

    /// True when a hardware division (the iPhone Duo fold) runs through this view.
    /// The API needs iOS 27.1; earlier systems run only on devices without a fold.
    var crossesDisplayDivision: Bool {
        if #available(iOS 27.1, *) {
            return !reservedRegions(kind: .division).isEmpty
        }
        return false
    }
}
