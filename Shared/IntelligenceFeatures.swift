//
//  IntelligenceFeatures.swift
//  Shared between the AAC-Keyboard app and the AACKeyboard extension.
//
//  The Apple Intelligence features (beta), all run by Apple's on-device model (iOS 26 or
//  later on devices that support Apple Intelligence). Nothing is sent anywhere.
//
//  - Sentence Intelligence (keyboard): turns a few tapped words ("want water cold") into
//    clear, well-written sentences that use this person's own words ("Can I have some cold
//    water please"), without periods or commas (question and exclamation marks stay).
//  - Phrase Playground (app): phrase ideas, each with a picture, for a topic or prompt.
//
//  Every function returns an empty list when Apple Intelligence isn't available, is slow,
//  or declines, so callers simply show nothing extra.
//

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum IntelligenceFeatures {
    /// A phrase idea from Phrase Playground: what to say and an emoji picture for it.
    struct PhraseIdea: Hashable, Sendable, Identifiable {
        var text: String
        var emoji: String
        var id: String { text.lowercased() }
    }

    /// Up to three full sentences for the words typed so far: well written, in the words this
    /// person tends to use, without periods or commas. `earlier` is what they already wrote
    /// before this sentence (so the meaning fits the conversation), and `examples` are
    /// sentences they wrote before (newest last).
    static func sentences(for words: String, earlier: String = "", examples: [String]) async -> [String] {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.split(separator: " ").count >= 2 else { return [] }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), PredictionRanker.isSupported {
            let examples = Array(examples.suffix(10))
            let earlier = String(earlier.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))
            let found = await withTimeout(.seconds(6), {
                try await Model.sentences(for: words, earlier: earlier, examples: examples)
            }) ?? []
            let typed = words.lowercased()
            return unique(
                found.map(withoutPeriodsOrCommas).filter { !$0.isEmpty && $0.count <= 160 && $0.lowercased() != typed },
                limit: 3
            )
        }
        #endif
        return []
    }

    /// Phrase ideas for `topic` (a list name, a word, or anything the person typed).
    /// `existing` (phrases already saved or shown) are left out, so asking again gives new
    /// ideas. `round` (0 for the first batch, then 1, 2, …) turns each "More Ideas" batch
    /// toward a different kind of phrase about the same topic, so it keeps finding new ones.
    static func phraseIdeas(about topic: String, avoiding existing: [String], count: Int = 8, round: Int = 0) async -> [PhraseIdea] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), PredictionRanker.isSupported {
            // Phrases already saved or shown count as taken even if their capitals,
            // punctuation, or spacing differ ("Can I have a drink?" = "can I have a drink").
            var taken = Set(existing.map(phraseKey))
            var results: [PhraseIdea] = []
            // If most of a batch repeats earlier ideas, try once more from another angle.
            for attempt in 0..<2 where results.count < count / 2 + 1 {
                let avoid = Array(existing.suffix(60)) + results.map(\.text)
                let angle = phraseAngles[(round + attempt * 3) % phraseAngles.count]
                let ideas = await withTimeout(.seconds(20), {
                    try await Model.phrases(about: topic, angle: round == 0 && attempt == 0 ? nil : angle, avoiding: avoid, count: count + 4)
                }) ?? []
                for idea in ideas where results.count < count {
                    let text = clean(idea.text)
                    guard !text.isEmpty, text.count <= 80, taken.insert(phraseKey(text)).inserted else { continue }
                    let emoji = idea.emoji.trimmingCharacters(in: .whitespacesAndNewlines)
                    results.append(PhraseIdea(text: text, emoji: emoji.isEmpty || emoji.count > 2 ? "💬" : emoji))
                }
            }
            return results
        }
        #endif
        return []
    }

    /// Kinds of phrases each new batch leans toward, so more ideas about the same topic
    /// aren't the same ideas again.
    private static let phraseAngles = [
        "questions to ask other people",
        "feelings, likes, and dislikes",
        "asking for things and saying what is needed",
        "opinions, jokes, and reactions in a conversation",
        "polite and friendly things to say",
        "telling someone about it and sharing news",
        "making plans and choices",
    ]

    // MARK: - Helpers

    /// A phrase's words without capitals, accents, punctuation, or extra spaces, so two
    /// ways of writing the same phrase match.
    static func phraseKey(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let kept = folded.unicodeScalars.filter { !CharacterSet.punctuationCharacters.contains($0) && !CharacterSet.symbols.contains($0) }
        return String(String.UnicodeScalarView(kept))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
    }

    /// Removes periods and commas (but not decimal points or thousands separators, like
    /// 3.5 or 1,000). Question marks, exclamation marks, and apostrophes stay.
    static func withoutPeriodsOrCommas(_ text: String) -> String {
        let characters = Array(clean(text))
        var result = ""
        for (index, character) in characters.enumerated() {
            if character == "." || character == "," || character == "…" {
                let before = index > 0 ? characters[index - 1] : " "
                let after = index + 1 < characters.count ? characters[index + 1] : " "
                if !(before.isNumber && after.isNumber) { continue }
            }
            result.append(character)
        }
        // Removing a mark can leave double spaces ("Yes , please").
        return result.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    private static func unique(_ items: [String], limit: Int) -> [String] {
        var seen: Set<String> = []
        return Array(items.filter { seen.insert($0.lowercased()).inserted }.prefix(limit))
    }

    /// The result of `work`, or nil if it fails or takes longer than `timeout`.
    private static func withTimeout<T: Sendable>(_ timeout: Duration, _ work: @escaping @Sendable () async throws -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { try? await work() }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct SentenceOptions {
    @Guide(description: "Three different well-written sentences, most likely meaning first. Each uses every key word, in a natural order, without periods or commas. Vary them: for example a statement, a polite request, and a question when they fit.", .count(3))
    var sentences: [String]
}

@available(iOS 26.0, *)
@Generable
private struct GeneratedPhrase {
    @Guide(description: "Something a person would really say out loud, in the first person.")
    var text: String
    @Guide(description: "One emoji that pictures the phrase.")
    var emoji: String
}

@available(iOS 26.0, *)
@Generable
private struct GeneratedPhrases {
    @Guide(description: "Natural, different phrases: requests, questions, feelings, opinions, and friendly comments.")
    var phrases: [GeneratedPhrase]
}

@available(iOS 26.0, *)
private enum Model {
    static func sentences(for words: String, earlier: String, examples: [String]) async throws -> [String] {
        var instructions = """
            You help a person who communicates with an AAC keyboard. Tapping is slow, so they \
            tap only the key words, often without small words, word endings, or the right \
            order. Work out what they most likely mean and write it as complete, clear, \
            grammatically correct sentences they could say or send.

            Rules:
            - Use every key word, in its correct form (add "to", "the", "is", "-ing", and so on).
            - Keep their meaning and point of view exactly. "I" means the person; don't change \
            who does what.
            - Don't add facts, names, places, times, or details they didn't give.
            - Write well, with proper capitalization, like a thoughtful adult. Not baby talk.
            - Keep each sentence under 15 words.
            - Don't use periods or commas. Question marks and exclamation marks are fine.
            - If the key words start with a question word (what, where, when, who, why, how, \
            can, do, is, are), every sentence is a question.

            Examples:
            Key words: want water cold → I want some cold water | Can I have some cold water please | I'd like a cold glass of water
            Key words: where mom → Where is Mom? | Do you know where Mom is? | Where did Mom go?
            Key words: tired go bed → I'm tired and want to go to bed | I'm tired so I'm going to bed | Can I go to bed? I'm tired
            Key words: no like this → I don't like this | I really don't like this | No thank you I don't like this
            """
        if !examples.isEmpty {
            instructions += "\n\nPrefer the words and phrasing this person uses, while keeping the writing polished. Sentences they wrote before:\n"
                + examples.map { "- " + $0 }.joined(separator: "\n")
        }
        var prompt = "Key words: \(words)"
        if !earlier.isEmpty {
            prompt = "What they already wrote before this (for context only, don't repeat it): \(earlier)\n" + prompt
        }
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(
            to: prompt,
            generating: SentenceOptions.self,
            options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 160)
        )
        return response.content.sentences
    }

    static func phrases(about topic: String, angle: String?, avoiding existing: [String], count: Int) async throws -> [GeneratedPhrase] {
        let session = LanguageModelSession(instructions: """
            You help build a phrase board for a person who communicates with an AAC device. \
            They are an older child, teen, or adult with their own opinions, so write the way \
            people really talk in everyday conversation, not baby talk or textbook sentences. \
            Mix different kinds of phrases: asking for things, asking questions, saying how \
            they feel, giving opinions, joking or chatting, and being polite. Vary the length \
            from 2 to 10 words. Every phrase must be different and make sense on its own.
            """)
        let topic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        var prompt = topic.isEmpty
            ? "Suggest \(count) useful phrases for everyday conversations at home, school, and with friends."
            : "Suggest \(count) useful phrases someone would say about or with \"\(topic)\" in real conversations."
        if let angle {
            prompt += "\nThis time, focus on \(angle), still about the topic."
        }
        if !existing.isEmpty {
            prompt += "\nThese were already suggested, so write new, different ones (not rewordings): " + existing.joined(separator: "; ")
        }
        let response = try await session.respond(
            to: prompt,
            generating: GeneratedPhrases.self,
            options: GenerationOptions(temperature: 1.0, maximumResponseTokens: 800)
        )
        return Array(response.content.phrases.prefix(count))
    }
}
#endif
