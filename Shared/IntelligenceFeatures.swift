//
//  IntelligenceFeatures.swift
//  Shared between the Expressive-Keyboard app and the ExpressiveKeyboard extension.
//
//  The On-Device AI features, all run by Apple's on-device model (on devices that
//  support Apple Intelligence). Nothing is sent anywhere.
//
//  - Prediction Intelligence on the keyboard's Intelligence page: reads the whole
//    sentence so far and predicts what the person will say next ("I want" → "to go home",
//    "something to eat").
//  - Sentence Intelligence (keyboard): fixes the sentence the person wrote, working out what
//    they meant when words are missing or out of order ("want water cold" → "I want cold
//    water"), without periods or commas (question and exclamation marks stay). A sentence
//    that's already right gets nothing.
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

    /// The sentence typed so far, fixed: what the person most likely meant, written
    /// correctly, keeping their words wherever possible, without periods or commas. Empty
    /// when the sentence is already right (or nothing could be worked out). `earlier` is what
    /// they already wrote before this sentence (so the meaning fits the conversation), and
    /// `examples` are sentences they wrote before (newest last).
    static func sentences(for words: String, earlier: String = "", examples: [String]) async -> [String] {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.split(separator: " ").count >= 2 else { return [] }
        #if canImport(FoundationModels)
        if PredictionRanker.isSupported {
            let examples = Array(examples.suffix(10))
            let earlier = String(earlier.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))
            guard let fix = await withTimeout(.seconds(6), {
                try await Model.correction(of: words, earlier: earlier, examples: examples)
            }) else { return [] }
            let corrected = withQuestionMark(withoutPeriodsOrCommas(fix.corrected))
            // Nothing to fix: the sentence was already right (ignoring capitals and marks).
            guard !corrected.isEmpty, corrected.count <= 160,
                  phraseKey(withoutPeriodsOrCommas(corrected)) != phraseKey(withoutPeriodsOrCommas(words)),
                  !hasRepeatedWord(corrected),
                  // Still says what was typed, not something new.
                  usesKeyWords(corrected, of: words)
            else { return [] }
            return [corrected]
        }
        #endif
        return []
    }

    /// What the person will most likely say next after `sentence` (the sentence so far):
    /// short continuations of 1 to 4 words, most likely first. `likelyWords` are the
    /// keyboard's own next-word guesses, given as hints; `examples` are sentences they wrote
    /// before (newest last), so the predictions sound like them.
    static func nextPhrases(after sentence: String, earlier: String = "", examples: [String], likelyWords: [String]) async -> [String] {
        let sentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return [] }
        #if canImport(FoundationModels)
        if PredictionRanker.isSupported {
            let earlier = String(earlier.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))
            guard let phrases = await withTimeout(.seconds(5), {
                try await Model.nextPhrases(
                    after: sentence,
                    earlier: earlier,
                    examples: Array(examples.suffix(8)),
                    likelyWords: Array(likelyWords.prefix(12))
                )
            }) else { return [] }
            let typed = phraseKey(sentence)
            let cleaned = phrases
                .map(withoutPeriodsOrCommas)
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "?!").union(.whitespaces)) }
                .filter { phrase in
                    let wordCount = phrase.split(separator: " ").count
                    // Something new to add, not the sentence again.
                    return wordCount >= 1 && wordCount <= 5 && phrase.count <= 40
                        && !typed.hasSuffix(phraseKey(phrase))
                        && !phraseKey(phrase).hasPrefix(typed)
                }
            return unique(cleaned, limit: 6)
        }
        #endif
        return []
    }

    /// How to picture a predicted word or phrase that has no pictogram of its own: simple
    /// words to look up in ARASAAC, most fitting first, and an emoji if none of them has one.
    struct PictureIdea: Sendable {
        var keywords: [String]
        var emoji: String
    }

    /// Picture ideas for Prediction Intelligence tiles without a picture, keyed by
    /// `phraseKey`. `sentence` is what was typed, so a word is pictured in its meaning there
    /// ("so" in "I am so" pictures "very"). Empty if the model isn't available or is slow.
    static func pictureIdeas(for phrases: [String], after sentence: String) async -> [String: PictureIdea] {
        guard !phrases.isEmpty else { return [:] }
        #if canImport(FoundationModels)
        if PredictionRanker.isSupported {
            guard let pictures = await withTimeout(.seconds(5), {
                try await Model.pictures(for: phrases, after: sentence)
            }) else { return [:] }
            var ideas: [String: PictureIdea] = [:]
            for (index, picture) in pictures.enumerated() {
                // Matched by the phrase the model repeated, or by position if it reworded it.
                let key = phrases.map(phraseKey).contains(phraseKey(picture.phrase))
                    ? phraseKey(picture.phrase)
                    : (index < phrases.count ? phraseKey(phrases[index]) : nil)
                guard let key, ideas[key] == nil else { continue }
                let keywords = picture.keywords
                    .map { clean($0).lowercased() }
                    .filter { !$0.isEmpty && $0.count <= 30 }
                let emoji = clean(picture.emoji)
                ideas[key] = PictureIdea(keywords: Array(keywords.prefix(3)), emoji: isSingleEmoji(emoji) ? emoji : "")
            }
            return ideas
        }
        #endif
        return [:]
    }

    /// Whether `text` is exactly one emoji (not a letter, digit, or symbol like #).
    static func isSingleEmoji(_ text: String) -> Bool {
        guard text.count == 1, let first = text.unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation
            || (first.properties.isEmoji && text.unicodeScalars.count > 1)
    }

    /// Phrase ideas for `topic` (a list name, a word, or anything the person typed).
    /// `existing` (phrases already saved or shown) are left out, so asking again gives new
    /// ideas. `round` (0 for the first batch, then 1, 2, …) turns each "More Ideas" batch
    /// toward a different kind of phrase about the same topic, so it keeps finding new ones.
    static func phraseIdeas(about topic: String, avoiding existing: [String], count: Int = 8, round: Int = 0) async -> [PhraseIdea] {
        #if canImport(FoundationModels)
        if PredictionRanker.isSupported {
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

    /// Whether `sentence` uses the typed key words, allowing other forms ("go" as "going",
    /// "want" as "wants"), and with four or more key words, one the model reworded (like
    /// "go" as "went").
    static func usesKeyWords(_ sentence: String, of words: String) -> Bool {
        let sentenceWords = sentence.lowercased()
            .split { !$0.isLetter && $0 != "'" }
            .map(String.init)
        let keyWords = words.lowercased()
            .split { !$0.isLetter && $0 != "'" }
            .map(String.init)
        let missing = keyWords.filter { key in
            let stem = String(key.prefix(max(2, min(key.count, 4))))
            return !sentenceWords.contains { $0 == key || $0.hasPrefix(stem) || key.hasPrefix($0) && $0.count >= 3 }
        }
        return missing.count <= (keyWords.count >= 4 ? 1 : 0)
    }

    /// Adds the question mark a question is missing ("Where is Mom" → "Where is Mom?").
    static func withQuestionMark(_ sentence: String) -> String {
        guard let last = sentence.last, last != "?", last != "!" else { return sentence }
        let questionStarts: Set<String> = [
            "what", "where", "when", "who", "whom", "whose", "why", "how", "which",
            "can", "could", "do", "does", "did", "is", "are", "was", "were", "will",
            "would", "should", "may", "have", "has", "am", "shall",
        ]
        let first = sentence.split(separator: " ").first.map { $0.lowercased() } ?? ""
        // "How" can start an exclamation too, but an AAC sentence starting with it is
        // almost always a question.
        return questionStarts.contains(first) ? sentence + "?" : sentence
    }

    /// Whether a word is doubled by mistake ("the the", "I I").
    static func hasRepeatedWord(_ sentence: String) -> Bool {
        let words = sentence.lowercased().split(separator: " ")
        return zip(words, words.dropFirst()).contains { $0 == $1 && $0.first?.isLetter == true }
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
@Generable
private struct SentenceCorrection {
    // Filled in first, so the model thinks about the meaning before writing anything.
    @Guide(description: "Think first: in one short plain sentence, what does this person most likely mean? Use only their words and the earlier text.")
    var meaning: String
    @Guide(description: "Their sentence, fixed so it says that meaning in correct, natural everyday English. Keep their words wherever possible; only add missing small words and endings, fix word forms and order, or swap a word that is clearly wrong. Exactly the same if it was already right. No periods or commas.")
    var corrected: String
}

@Generable
private struct NextPhrases {
    @Guide(description: "Six different ways their sentence most likely ends, most likely first. Each one starts with exactly the words they already wrote, then adds 1 to 4 more words, and reads as a complete, correct sentence. No periods or commas.", .count(6))
    var sentences: [String]
}

@Generable
private struct PhrasePicture {
    @Guide(description: "The word or phrase, exactly as given.")
    var phrase: String
    @Guide(description: "1 to 3 simple English words a picture dictionary would have a picture for, that show what the phrase means here, most fitting first. Use concrete nouns, actions, or feelings (like \"finish\", \"agree\", \"think\", \"very\"), not the small words of the phrase.", .maximumCount(3))
    var keywords: [String]
    @Guide(description: "One emoji that best pictures what the phrase means here.")
    var emoji: String
}

@Generable
private struct PhrasePictures {
    @Guide(description: "One entry for each word or phrase, in the same order.")
    var pictures: [PhrasePicture]
}

@Generable
private struct GeneratedPhrase {
    @Guide(description: "Something a person would really say out loud, in the first person.")
    var text: String
    @Guide(description: "One emoji that pictures the phrase.")
    var emoji: String
}

@Generable
private struct GeneratedPhrases {
    @Guide(description: "Natural, different phrases: requests, questions, feelings, opinions, and friendly comments.")
    var phrases: [GeneratedPhrase]
}

private enum Model {
    static func correction(of words: String, earlier: String, examples: [String]) async throws -> SentenceCorrection {
        var instructions = """
            You fix sentences for a person who communicates with an AAC keyboard. Tapping is \
            slow, so they often leave out small words and word endings, or tap words in the \
            wrong order. Work out what they meant and write their sentence correctly.

            Rules:
            - Keep their words wherever possible. Only add missing small words ("to", "the", \
            "is", "a") and endings ("-ing", "-s"), fix word forms and order, or replace a word \
            that is clearly wrong.
            - Keep their meaning and point of view exactly. "I" means the person; don't change \
            who does what.
            - Don't add new ideas, facts, names, places, times, or details.
            - If the sentence is already correct, return it exactly as it is.
            - Proper capitalization. Don't use periods or commas. Question marks and \
            exclamation marks are fine.
            - If it starts with a question word (what, where, when, who, why, how, can, do, \
            is, are), it stays a question.

            Examples:
            want water cold → I want cold water
            where mom → Where is Mom?
            me go store tomorrow → I'm going to the store tomorrow
            he dont like it → He doesn't like it
            can I have a snack → Can I have a snack?
            I am happy today → I am happy today
            """
        if !examples.isEmpty {
            instructions += "\n\nWhen something is missing, prefer the way this person usually says things. Sentences they wrote before:\n"
                + examples.map { "- " + $0 }.joined(separator: "\n")
        }
        var prompt = "Their sentence: \(words)"
        if !earlier.isEmpty {
            prompt = "What they already wrote before this (for context only, don't repeat it): \(earlier)\n" + prompt
        }
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(
            to: prompt,
            generating: SentenceCorrection.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 160)
        )
        return response.content
    }

    /// Whole sentences that continue `sentence`; the caller keeps only the added words.
    static func nextPhrases(after sentence: String, earlier: String, examples: [String], likelyWords: [String]) async throws -> [String] {
        var instructions = """
            You predict how a person will finish what they are saying. They communicate with \
            an AAC keyboard, so every word saves them effort. Read their whole sentence so far, \
            work out where it is going, and finish it in the ways they most likely mean.

            Rules:
            - Every answer starts with exactly the words they already wrote, then adds 1 to 4 \
            more words.
            - Every answer must read as one complete, correct, natural sentence that people \
            really say in everyday conversation.
            - Make the answers different from each other, most likely first.
            - Don't use periods or commas.

            Example:
            Their sentence so far: We should go
            Answers: We should go home | We should go outside | We should go now | We should go to the park | We should go eat | We should go together
            """
        if !examples.isEmpty {
            instructions += "\n\nThey often say things like this, so prefer their way of talking:\n"
                + examples.map { "- " + $0 }.joined(separator: "\n")
        }
        var prompt = "Their sentence so far: \(sentence)"
        if !likelyWords.isEmpty {
            prompt += "\nWords that often come next (hints only): " + likelyWords.joined(separator: ", ")
        }
        if !earlier.isEmpty {
            prompt = "What they already wrote before this (for context only): \(earlier)\n" + prompt
        }
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(
            to: prompt,
            generating: NextPhrases.self,
            options: GenerationOptions(temperature: 0.3, maximumResponseTokens: 200)
        )
        // Keep only what comes after their words.
        let typed = sentence.split(separator: " ")
        return response.content.sentences.compactMap { full in
            let words = full.split(separator: " ")
            guard words.count > typed.count,
                  zip(words, typed).allSatisfy({ IntelligenceFeatures.phraseKey(String($0)) == IntelligenceFeatures.phraseKey(String($1)) })
            else { return nil }
            return words.dropFirst(typed.count).prefix(4).joined(separator: " ")
        }
    }

    /// Picture keywords and an emoji for each of `phrases`, in their meaning after `sentence`.
    static func pictures(for phrases: [String], after sentence: String) async throws -> [PhrasePicture] {
        let session = LanguageModelSession(instructions: """
            You choose pictures for word tiles on an AAC keyboard. Each word or phrase needs a \
            picture that shows its meaning, so the person can recognize it without reading. \
            For each one, give simple picture-dictionary words for what it means in their \
            sentence, and one emoji that pictures it.

            Examples:
            done → keywords: finish, end | emoji: ✅
            about that → keywords: think, idea | emoji: 💭
            sure → keywords: yes, agree | emoji: 👍
            so (after "I am") → keywords: very, a lot | emoji: ➕
            """)
        let prompt = """
            Their sentence so far: \(sentence)
            Words and phrases that come next:
            \(phrases.map { "- " + $0 }.joined(separator: "\n"))
            """
        let response = try await session.respond(
            to: prompt,
            generating: PhrasePictures.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 60 * phrases.count + 40)
        )
        return response.content.pictures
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
