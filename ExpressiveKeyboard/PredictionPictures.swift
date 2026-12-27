//
//  PredictionPictures.swift
//  ExpressiveKeyboard
//
//  Finds a picture for every Prediction Intelligence word before it's shown, in the
//  suggestion bar and on the Intelligence page, so a tile never appears with a speech
//  bubble and then changes. ARASAAC always comes first:
//
//  1. A bundled ARASAAC pictogram, or ARASAAC's own from the bundled keyword list
//     (downloaded with Full Access, kept in memory only).
//  2. Words still without one: On-Device AI says what the word means in the sentence as a
//     few simple picture words (like "finish" for "done") and picks an emoji. ARASAAC's
//     pictogram for those words is used if there is one (bundled, keyword list, then
//     ARASAAC's online search).
//  3. Only if ARASAAC has nothing: the emoji On-Device AI picked.
//
//  The AI never makes pictures; it only chooses words to look up and an existing emoji.
//  What was found is remembered for the session, so a word keeps the same picture
//  (people who use AAC rely on recognizing it) and shows instantly the next time.
//

import Foundation

@MainActor
final class PredictionPictures {
    /// What a word ended up with.
    private enum Outcome {
        case picture(Int)
        case emoji(String)
    }

    /// Whether pictures may be downloaded (Full Access).
    var canDownload = true
    /// Whether On-Device AI may be asked (Prediction Intelligence is on and supported).
    var usesOnDeviceAI = false

    /// Found pictures, by `IntelligenceFeatures.phraseKey` of the word.
    private var outcomes: [String: Outcome] = [:]
    /// Words already looked up all the way, found or not, so a word with nothing to find
    /// (or no connection) doesn't make the bar wait again.
    private var tried: Set<String> = []
    /// On-Device AI requests, by word, so the bar and the Intelligence page share one
    /// request for the same words instead of each asking the model.
    private var ideaRequests: [String: Task<[String: IntelligenceFeatures.PictureIdea], Never>] = [:]

    /// The longest the words wait for their pictures. After this they show with what was
    /// found so far (the rest keep looking and show next time).
    private static let timeLimit: Duration = .seconds(8)

    /// Whether any of `words` still needs looking up, so the caller knows to show its
    /// loading state instead of the words.
    func needsLookup(_ words: [AACWord]) -> Bool {
        words.contains(where: needsLookup)
    }

    /// `words` with the pictures already found for them.
    func withKnownPictures(_ words: [AACWord]) -> [AACWord] {
        words.map { word in
            switch outcomes[key(word.text)] {
            case .picture(let id) where isAutomatic(word) && Pictograms.isAvailable(id):
                var pictured = word
                pictured.pictogramID = id
                return pictured
            case .emoji(let emoji) where hasFallbackEmoji(word):
                var pictured = word
                pictured.symbol = emoji
                return pictured
            default:
                return word
            }
        }
    }

    /// `words` with the best picture for each, looking up the ones not found yet.
    /// `sentence` is what was typed, so On-Device AI pictures a word in its meaning there.
    func withPictures(_ words: [AACWord], after sentence: String) async -> [AACWord] {
        let todo = words.filter(needsLookup)
        if !todo.isEmpty {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await self.lookUp(todo, after: sentence) }
                group.addTask { try? await Task.sleep(for: Self.timeLimit) }
                await group.next()
                group.cancelAll()
            }
        }
        if outcomes.count > 500 { outcomes.removeAll() }
        if ideaRequests.count > 300 { ideaRequests.removeAll() }
        return withKnownPictures(words)
    }

    // MARK: - Looking up

    private func lookUp(_ words: [AACWord], after sentence: String) async {
        let canDownload = canDownload

        // 1. ARASAAC from the bundled keyword list (or a found picture that was dropped from
        // memory and needs downloading again).
        let keywordIDs = words.compactMap { word -> (String, Int)? in
            if case .picture(let id) = outcomes[key(word.text)] { return (key(word.text), id) }
            return keywordID(for: word).map { (key(word.text), $0) }
        }
        await withTaskGroup(of: (String, Int, Bool).self) { group in
            for (wordKey, id) in keywordIDs {
                group.addTask { (wordKey, id, await Self.show(id, canDownload: canDownload)) }
            }
            for await (wordKey, id, shown) in group {
                if shown {
                    outcomes[wordKey] = .picture(id)
                } else if case .picture = outcomes[wordKey] {
                    outcomes[wordKey] = nil
                }
            }
        }
        guard !Task.isCancelled else { return }

        // 2. On-Device AI's idea of what the rest mean, looked up in ARASAAC first, then
        // 3. its emoji.
        let rest = words.filter { outcomes[key($0.text)] == nil && hasFallbackEmoji($0) }
        if !rest.isEmpty {
            let ideas = await ideas(for: rest.map(\.text), after: sentence)
            guard !Task.isCancelled else { return }
            await withTaskGroup(of: (String, Int?, String).self) { group in
                for word in rest {
                    guard let idea = ideas[key(word.text)] else { continue }
                    let wordKey = key(word.text)
                    group.addTask {
                        (wordKey, await Self.arasaacID(for: idea.keywords, canDownload: canDownload), idea.emoji)
                    }
                }
                for await (wordKey, id, emoji) in group {
                    if let id {
                        outcomes[wordKey] = .picture(id)
                    } else if !emoji.isEmpty {
                        outcomes[wordKey] = .emoji(emoji)
                    }
                }
            }
        }
        // Stopped early (a newer tap, or the time limit): try again next time.
        guard !Task.isCancelled else { return }
        tried.formUnion(words.map { key($0.text) })
    }

    /// On-Device AI's picture ideas for `texts`, sharing any request already made for them.
    private func ideas(for texts: [String], after sentence: String) async -> [String: IntelligenceFeatures.PictureIdea] {
        let new = texts.filter { ideaRequests[key($0)] == nil }
        if !new.isEmpty {
            // Not tied to the caller: if a newer tap cancels the caller, the answer still
            // arrives and is used next time.
            let request = Task { await IntelligenceFeatures.pictureIdeas(for: new, after: sentence) }
            for text in new {
                ideaRequests[key(text)] = request
            }
        }
        var ideas: [String: IntelligenceFeatures.PictureIdea] = [:]
        for request in Set(texts.compactMap { ideaRequests[key($0)] }) {
            ideas.merge(await request.value) { first, _ in first }
        }
        return ideas
    }

    /// The first ARASAAC pictogram that can be shown for any of `keywords`, best keyword
    /// first: bundled or from the bundled keyword list, else ARASAAC's online search.
    nonisolated private static func arasaacID(for keywords: [String], canDownload: Bool) async -> Int? {
        for keyword in keywords {
            if let id = BuiltInPictograms.phraseID(for: keyword), await show(id, canDownload: canDownload) {
                return id
            }
        }
        guard canDownload else { return nil }
        for keyword in keywords {
            if let id = await QuickPictures.searchID(for: keyword), await QuickPictures.load(id) {
                return id
            }
        }
        return nil
    }

    /// Makes pictogram `id` ready to show: bundled, or downloaded to memory if allowed.
    nonisolated private static func show(_ id: Int, canDownload: Bool) async -> Bool {
        if Pictograms.isAvailable(id) { return true }
        return canDownload ? await QuickPictures.load(id) : false
    }

    // MARK: - Which words

    private func needsLookup(_ word: AACWord) -> Bool {
        // Only for Prediction Intelligence; without it, words show as they always have.
        guard usesOnDeviceAI else { return false }
        let wordKey = key(word.text)
        if case .picture(let id) = outcomes[wordKey] {
            // Found before, but dropped from memory since.
            return isAutomatic(word) && !Pictograms.isAvailable(id) && canDownload
        }
        if outcomes[wordKey] != nil || tried.contains(wordKey) { return false }
        return keywordID(for: word) != nil || hasFallbackEmoji(word)
    }

    /// ARASAAC's pictogram from the bundled keyword list for a word whose picture was picked
    /// automatically, when it has none or ARASAAC's is a closer match, and it can be shown.
    private func keywordID(for word: AACWord) -> Int? {
        guard isAutomatic(word), let id = BuiltInPictograms.phraseID(for: word.text),
              id != word.resolvedPictogramID, canDownload || Pictograms.isAvailable(id) else { return nil }
        return id
    }

    /// Whether the word's picture was picked automatically: none yet, or the bundled one
    /// `WordPredictor.pictured` chose. A word's own chosen picture stays.
    private func isAutomatic(_ word: AACWord) -> Bool {
        word.pictogramID == nil
            ? word.resolvedPictogramID == nil
            : word.pictogramID == BuiltInPictograms.suggestionID(for: word.text)
    }

    /// Whether the word shows the emoji picked automatically because no picture was found
    /// (not one the person chose for their own word).
    private func hasFallbackEmoji(_ word: AACWord) -> Bool {
        word.pictogramID == nil && word.resolvedPictogramID == nil
            && word.symbol == BuiltInPictograms.suggestionEmoji(for: word.text)
    }

    private func key(_ text: String) -> String {
        IntelligenceFeatures.phraseKey(text)
    }
}
