//
//  PredictionGrammar.swift
//  Shared between the Expressive-Keyboard app (for previews) and the ExpressiveKeyboard extension.
//
//  English grammar for word predictions, so suggestions make correct sentences:
//  "he wants" but "I want", "I am" but "they are", an action after "to" or "can",
//  a thing after "a" or "my", "a dog" but "an apple". It also makes verb forms the
//  word bank doesn't have ("wants" from "want"), keeping the base word's picture.
//
//  Everything here is rules and word lists that run on the device.
//

import Foundation

nonisolated enum PredictionGrammar {
    /// What kind of word should come next, judged from the words before it.
    enum Slot: Equatable {
        /// The start of a sentence.
        case start
        /// After I, you, we, or they as the subject: a matching verb ("I want", "they are").
        case baseSubject(String)
        /// After he, she, it, or a name as the subject: an -s verb ("she wants", "it is").
        case thirdPersonSubject
        /// After to, can, will, don't, let's…: the plain verb ("to go", "can help").
        case baseVerb
        /// After a, an, the, my…: a thing or a describing word ("the park", "a big").
        case nounPhrase(article: String?)
        /// After am, is, feel…: a describing word ("am tired", "feel sick").
        case complement
        /// Anywhere else.
        case other
    }

    // MARK: Word lists

    static let baseSubjects: Set<String> = ["i", "you", "we", "they"]
    static let thirdPersonSubjects: Set<String> = [
        "he", "she", "it", "this", "that", "mom", "dad", "mommy", "daddy", "everyone", "everybody",
        "someone", "somebody", "nobody", "grandma", "grandpa", "teacher", "baby",
    ]
    /// Words that put the next verb in its plain form.
    static let baseVerbTriggers: Set<String> = [
        "to", "can", "can't", "cannot", "will", "won't", "would", "wouldn't", "could", "couldn't",
        "should", "shouldn't", "must", "might", "may", "don't", "doesn't", "didn't", "do", "does",
        "did", "let's", "let", "please", "i'll", "you'll", "we'll", "they'll", "he'll", "she'll",
        "gonna", "wanna", "gotta", "i'd", "you'd", "we'd",
    ]
    /// Helpers that come before the subject in a question ("can you help", "do they want").
    static let questionHelpers: Set<String> = [
        "can", "will", "would", "could", "should", "do", "does", "did", "may", "might", "shall",
    ]
    static let determiners: Set<String> = [
        "a", "an", "the", "my", "your", "his", "our", "their", "its", "some", "any", "these",
        "those", "every", "each", "another", "no",
    ]
    static let linkingVerbs: Set<String> = [
        "am", "is", "are", "was", "were", "be", "been", "feel", "feels", "felt", "look", "looks",
        "seem", "seems", "so", "very", "too", "really", "i'm", "you're", "we're", "they're",
        "he's", "she's", "it's", "getting",
    ]
    /// Verbs of movement: "to" after them names a place ("go to the park"), not an action.
    static let motionVerbs: Set<String> = [
        "go", "goes", "going", "went", "come", "comes", "coming", "came", "walk", "drive", "run",
        "get", "back", "way", "fly", "move", "ride", "travel", "next",
    ]
    static let questionWords: Set<String> = ["what", "where", "when", "who", "why", "how", "which"]
    static let modals: Set<String> = [
        "can", "can't", "will", "won't", "would", "could", "should", "must", "might", "may", "shall",
    ]
    private static let irregularThirdPerson: [String: String] = [
        "be": "is", "am": "is", "are": "is", "have": "has", "do": "does", "go": "goes",
        "don't": "doesn't", "say": "says", "wash": "washes",
    ]
    private static let thirdPersonIrregularForms: Set<String> = ["is", "has", "does", "goes", "doesn't", "was"]

    // MARK: Finding the slot

    /// The kind of word that fits after `tokens` (the current sentence, lowercased).
    static func slot(after tokens: [String], kindOf: (String) -> WordKind?, isName: (String) -> Bool) -> Slot {
        guard let last = tokens.last else { return .start }
        let previous = tokens.count >= 2 ? tokens[tokens.count - 2] : nil
        let previousIsVerbLike = previous.map { kindOf($0) == .verb || baseVerbTriggers.contains($0) || motionVerbs.contains($0) } ?? false

        if baseSubjects.contains(last) || thirdPersonSubjects.contains(last) || isName(last) {
            // "can you" / "does she": a question, so the plain verb comes next.
            if let previous, questionHelpers.contains(previous) { return .baseVerb }
            // "I love you" / "give it": an object, not a subject.
            if previousIsVerbLike || previous.map({ ["with", "for", "at", "and", "like", "than"].contains($0) }) == true {
                return .other
            }
            return baseSubjects.contains(last) ? .baseSubject(last) : .thirdPersonSubject
        }
        if last == "to", let previous, motionVerbs.contains(previous) {
            return .nounPhrase(article: nil)
        }
        if baseVerbTriggers.contains(last) { return .baseVerb }
        if determiners.contains(last) { return .nounPhrase(article: (last == "a" || last == "an") ? last : nil) }
        if linkingVerbs.contains(last) {
            // "where is" / "what is" ask about a thing.
            if let previous, questionWords.contains(previous) { return .other }
            return .complement
        }
        return .other
    }

    // MARK: Scoring

    /// How well a suggestion fits the slot: 1 is neutral, below 1 is less likely or wrong,
    /// above 1 is a good fit.
    static func fit(_ unit: String, slot: Slot, kind: WordKind?, isKnownVerb: (String) -> Bool) -> Double {
        guard let first = unit.split(separator: " ").first.map(String.init) else { return 1 }
        let isThirdPerson = isThirdPersonForm(first, isKnownVerb: isKnownVerb)
        let isSubjectPronoun = baseSubjects.contains(first) || ["he", "she"].contains(first)

        switch slot {
        case .start, .other:
            return 1

        case .baseSubject(let subject):
            if determiners.contains(first) { return 0.15 } // "I the" isn't a sentence.
            if let be = beForm(for: subject), ["am", "is", "are"].contains(first) {
                return first == be ? 1.6 : 0.02
            }
            if first == "was" { return subject == "i" ? 1.2 : 0.05 }
            if first == "were" { return subject == "i" ? 0.05 : 1.2 }
            if isThirdPerson { return 0.05 }
            if isSubjectPronoun { return 0.1 }
            return kind == .verb || modals.contains(first) ? 1.4 : 1

        case .thirdPersonSubject:
            if determiners.contains(first) { return 0.15 }
            if ["am", "are", "were"].contains(first) { return 0.02 }
            if first == "is" || first == "was" { return 1.6 }
            if isThirdPerson { return 1.5 }
            if modals.contains(first) { return 1.2 }
            if kind == .verb { return 0.1 } // "she want": the -s form is offered instead.
            if isSubjectPronoun { return 0.1 }
            return 1

        case .baseVerb:
            if ["am", "is", "are", "was", "were"].contains(first) || isThirdPerson { return 0.05 }
            if kind == .verb {
                return first.hasSuffix("ing") || first.hasSuffix("ed") ? 0.3 : 1.5
            }
            return 1

        case .nounPhrase(let article):
            if determiners.contains(first) || isSubjectPronoun { return 0.05 }
            if ["am", "is", "are", "was", "were"].contains(first) || isThirdPerson { return 0.05 }
            var score = 1.0
            switch kind {
            case .noun?, .descriptor?: score = 1.4
            case .verb?: score = first.hasSuffix("ing") ? 0.8 : 0.35 // "a drink" is fine, "the go" isn't.
            case .pronoun?: score = 0.05
            default: break
            }
            if let article {
                let vowelSound = startsWithVowelSound(first)
                if (article == "a" && vowelSound) || (article == "an" && !vowelSound) { score *= 0.08 }
            }
            return score

        case .complement:
            switch kind {
            case .descriptor?: return 1.6
            case .verb?: return first.hasSuffix("ing") ? 1.3 : (first.hasSuffix("ed") ? 1.1 : 0.3)
            case .pronoun?: return isSubjectPronoun ? 0.2 : 1
            default: return isThirdPerson ? 0.1 : 1
            }
        }
    }

    // MARK: Word forms

    /// "am" for I; "are" for you, we, and they.
    static func beForm(for subject: String) -> String? {
        switch subject {
        case "i": "am"
        case "you", "we", "they": "are"
        default: nil
        }
    }

    /// The he/she/it form of a plain verb: want → wants, go → goes, try → tries, have → has.
    static func thirdPerson(of verb: String) -> String {
        if let irregular = irregularThirdPerson[verb] { return irregular }
        if modals.contains(verb) { return verb }
        if verb.hasSuffix("s") || verb.hasSuffix("sh") || verb.hasSuffix("ch")
            || verb.hasSuffix("x") || verb.hasSuffix("z") || verb.hasSuffix("o") {
            return verb + "es"
        }
        if verb.hasSuffix("y"), let beforeY = verb.dropLast().last, !"aeiou".contains(beforeY) {
            return String(verb.dropLast()) + "ies"
        }
        return verb + "s"
    }

    /// Whether a word is a he/she/it verb form, like "wants", "goes", or "is".
    static func isThirdPersonForm(_ word: String, isKnownVerb: (String) -> Bool) -> Bool {
        if thirdPersonIrregularForms.contains(word) { return true }
        guard word.count > 2, word.hasSuffix("s"), !word.hasSuffix("ss") else { return false }
        let candidates = [String(word.dropLast()), String(word.dropLast(2)), String(word.dropLast(3)) + "y"]
        return candidates.contains { isKnownVerb($0) && thirdPerson(of: $0) == word }
    }

    /// Whether "an" (not "a") goes before the word, by how it sounds.
    static func startsWithVowelSound(_ word: String) -> Bool {
        let w = word.lowercased()
        guard let first = w.first else { return false }
        // Sounds like "you" or "won": a uniform, a one-way street.
        for prefix in ["uni", "use", "usu", "uti", "eu", "ewe", "one", "once", "ufo"] where w.hasPrefix(prefix) {
            return false
        }
        // Silent h: an hour, an honest answer.
        for prefix in ["hour", "honest", "honor", "honour", "heir"] where w.hasPrefix(prefix) {
            return true
        }
        return "aeiou".contains(first)
    }
}
