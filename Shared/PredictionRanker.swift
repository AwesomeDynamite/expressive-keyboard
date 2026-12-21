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

        /// A short explanation for Customize.
        var explanation: String {
            switch self {
            case .available:
                "Apple Intelligence picks the most natural next words, right on this device."
            case .notSupported:
                "Prediction Intelligence isn't available because this device doesn't support Apple Intelligence. Predictions use the standard engine."
            case .turnedOff:
                "Turn on Apple Intelligence in the Settings app to use Prediction Intelligence. Until then, predictions use the standard engine."
            case .notReady:
                "Apple Intelligence is getting ready on this device. Until then, predictions use the standard engine."
            }
        }
    }

    /// Checks whether this device supports Apple Intelligence and whether it's ready.
    static var status: Status {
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
        return .notSupported
    }

    /// Whether this device can use Apple Intelligence for predictions right now.
    static var isSupported: Bool { status == .available }

    /// The best next words for `sentence`, chosen from `candidates` (best first), or `nil`
    /// if Apple Intelligence isn't available or doesn't answer in time.
    static func rank(sentence: String, candidates: [String], timeout: Duration = .milliseconds(700)) async -> [String]? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable, !candidates.isEmpty {
            return await withTaskGroup(of: [String]?.self) { group in
                group.addTask { try? await ModelRanker.rank(sentence: sentence, candidates: candidates) }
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
    @Guide(description: "The words most likely to come next in the sentence, most likely first. Each is one entry copied exactly from the list of choices.", .maximumCount(5))
    var words: [String]
}

@available(iOS 26.0, *)
private enum ModelRanker {
    static let instructions = """
        You help a person who communicates with an AAC keyboard choose their next word. \
        Given the start of a sentence and a list of choices, pick the choices that most \
        naturally and grammatically come next in everyday spoken English. Only pick from the \
        choices. Never add anything else.
        """

    static func rank(sentence: String, candidates: [String]) async throws -> [String] {
        let session = LanguageModelSession(instructions: instructions)
        let prompt = """
            Sentence so far: "\(sentence.isEmpty ? "(new sentence)" : sentence)"
            Choices: \(candidates.joined(separator: ", "))
            """
        let response = try await session.respond(
            to: prompt,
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
