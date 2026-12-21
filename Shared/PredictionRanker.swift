//
//  PredictionRanker.swift
//  Shared between the AAC-Keyboard app (for the Customize toggle) and the AACKeyboard extension.
//
//  Optional: on iOS 26 and later, with Apple Intelligence turned on, the on-device language
//  model picks the most fitting next words from the predictor's candidates, so suggestions
//  read naturally ("I want to" → "go", "eat", "play"). It runs entirely on the device;
//  nothing is sent anywhere. Without Apple Intelligence the predictor's own order is used.
//

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum PredictionRanker {
    /// Whether Apple Intelligence can help with predictions on this device.
    enum Status: Equatable {
        /// Ready to use.
        case available
        /// This iPhone or iPad doesn't support Apple Intelligence (or runs iOS 18). The
        /// built-in engine is used.
        case notSupported
        /// Supported, but Apple Intelligence is turned off in Settings.
        case turnedOff
        /// Supported and turned on, but still downloading or getting ready.
        case notReady
        /// The device supports Apple Intelligence, but it runs a version of iOS without
        /// Apple Intelligence for apps (iOS 26 or later is needed).
        case needsUpdate

        /// A short explanation for Customize.
        var explanation: String {
            switch self {
            case .available:
                "On-Device AI picks the most natural next words, right on this device."
            case .notSupported:
                "Prediction Intelligence isn't available because this device doesn't support Apple Intelligence. Predictions use the standard engine."
            case .turnedOff:
                "Turn on Apple Intelligence in the Settings app to use Prediction Intelligence. Until then, predictions use the standard engine."
            case .notReady:
                "Apple Intelligence is getting ready on this device. Until then, predictions use the standard engine."
            case .needsUpdate:
                "Update to iOS 26 or later to use On-Device AI features."
            }
        }
    }

    /// Checks whether this device supports Apple Intelligence and whether it's ready.
    static var status: Status {
        // An iPhone or iPad without Apple Intelligence hardware is never offered the features,
        // even if the system answers otherwise (the simulator, for example, reports the Mac's
        // model as available for every simulated device).
        if isKnownIPhoneOrIPad, !deviceSupportsAppleIntelligence {
            return .notSupported
        }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .available
            case .unavailable(.deviceNotEligible): return .notSupported
            case .unavailable(.appleIntelligenceNotEnabled): return .turnedOff
            case .unavailable: return .notReady
            }
        }
        #endif
        return deviceSupportsAppleIntelligence ? .needsUpdate : .notSupported
    }

    /// Whether this iPhone or iPad's hardware supports Apple Intelligence, for iOS versions
    /// that can't ask the system: iPhone 15 Pro and later, and iPads with an M-series chip
    /// or A17 Pro.
    private static var deviceSupportsAppleIntelligence: Bool {
        let model = hardwareModel
        func numbers(after prefix: String) -> (Int, Int)? {
            guard model.hasPrefix(prefix) else { return nil }
            let parts = model.dropFirst(prefix.count).split(separator: ",").compactMap { Int($0) }
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }
        if let (major, minor) = numbers(after: "iPhone") {
            // iPhone16,1 and 16,2 are the iPhone 15 Pro and Pro Max; every iPhone after supports it.
            return major >= 17 || (major == 16 && minor <= 2)
        }
        if let (major, minor) = numbers(after: "iPad") {
            switch major {
            case 13: return (4...11).contains(minor) || (16...17).contains(minor) // M1 Pro and Air
            case 14: return (3...6).contains(minor) || (8...11).contains(minor)   // M2 Pro and Air
            case 15: return (3...6).contains(minor)                               // M3 Air (not the A16 iPad)
            default: return major >= 16                                           // A17 Pro mini, M4 and later
            }
        }
        return false
    }

    /// Whether the hardware identifier is an iPhone's or iPad's (not a Mac running the app).
    private static var isKnownIPhoneOrIPad: Bool {
        hardwareModel.hasPrefix("iPhone") || hardwareModel.hasPrefix("iPad")
    }

    /// The hardware identifier, like "iPhone17,1" (on the simulator, the simulated device's).
    private static var hardwareModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// Whether this device can use Apple Intelligence for predictions right now.
    static var isSupported: Bool { status == .available }

    /// Loads the model and its instructions ahead of time, so the next ranking answers
    /// quickly (and so within the time limit far more often). Call it when typing starts.
    @MainActor
    static func prepare() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            ModelRanker.prepare()
        }
        #endif
    }

    /// The best next words for `sentence`, chosen from `candidates` (best first), or `nil`
    /// if Apple Intelligence isn't available or doesn't answer in time. `earlier` is the
    /// text before this sentence, so the words fit the conversation.
    @MainActor
    static func rank(sentence: String, earlier: String = "", candidates: [String], timeout: Duration = .milliseconds(1200)) async -> [String]? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable, !candidates.isEmpty {
            let session = ModelRanker.takeSession()
            let earlier = String(earlier.trimmingCharacters(in: .whitespacesAndNewlines).suffix(200))
            defer { ModelRanker.prepare() }
            return await withTaskGroup(of: [String]?.self) { group in
                group.addTask { try? await ModelRanker.rank(sentence: sentence, earlier: earlier, candidates: candidates, session: session) }
                group.addTask {
                    try? await Task.sleep(for: timeout)
                    return nil
                }
                // Whichever finishes first: the answer, or the time limit.
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct NextWords {
    @Guide(description: "The choices that most likely come next, most likely first. Each is one entry copied exactly from the list of choices. Only choices that make the sentence grammatical and meaningful.", .maximumCount(5))
    var words: [String]
}

@available(iOS 26.0, *)
private enum ModelRanker {
    static let instructions = """
        You help a person who communicates with an AAC keyboard choose their next word. \
        Given the start of a sentence and a list of choices, pick the choices that most \
        naturally and grammatically come next in everyday spoken English.

        Rules:
        - Only pick from the choices, copied exactly. Never add anything else.
        - The sentence plus the choice must be correct English (right verb form, right \
        article, no repeated word).
        - Prefer what a person would most often say next in daily life.
        - Use the earlier text, if any, to understand what they're talking about.

        Examples:
        Sentence so far: "I want to" / Choices: go, eat, the, play, happy, is → go, eat, play
        Sentence so far: "Can I have" / Choices: a, some, water, go, is, more → some, a, more, water
        Sentence so far: "(new sentence)" / Choices: I, the, can, want, yes, hello → I, can, yes, hello
        """

    /// A session made ahead of time with its instructions already processed.
    @MainActor private static var readySession: LanguageModelSession?

    /// Makes and warms up the session the next ranking will use.
    @MainActor static func prepare() {
        guard readySession == nil else { return }
        let session = LanguageModelSession(instructions: instructions)
        session.prewarm(promptPrefix: Prompt("Sentence so far:"))
        readySession = session
    }

    /// The warmed-up session (each is used once), or a new one.
    @MainActor static func takeSession() -> LanguageModelSession {
        defer { readySession = nil }
        return readySession ?? LanguageModelSession(instructions: instructions)
    }

    static func rank(sentence: String, earlier: String, candidates: [String], session: LanguageModelSession) async throws -> [String] {
        var prompt = """
            Sentence so far: "\(sentence.isEmpty ? "(new sentence)" : sentence)"
            Choices: \(candidates.joined(separator: ", "))
            """
        if !earlier.isEmpty {
            prompt += "\nEarlier text, for context only: \(earlier)"
        }
        let response = try await session.respond(
            to: Prompt(prompt),
            generating: NextWords.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 60)
        )
        // Keep only real choices, in the model's order.
        let allowed = Set(candidates.map { $0.lowercased() })
        var seen: Set<String> = []
        return response.content.words.filter {
            let key = $0.lowercased().trimmingCharacters(in: .whitespaces)
            return allowed.contains(key) && seen.insert(key).inserted
        }
    }
}
#endif
