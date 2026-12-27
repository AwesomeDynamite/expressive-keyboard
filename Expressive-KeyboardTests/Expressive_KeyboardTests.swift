//
//  Expressive_KeyboardTests.swift
//  Expressive-KeyboardTests
//
//  Created by Alexander Bindas on 12/18/26.
//

import Testing
import Foundation
import UIKit
@testable import Expressive_Keyboard

@MainActor
struct WordPredictorTests {
    let bank = WordBank.standard

    private func suggestions(_ predictor: WordPredictor, after text: String) -> [String] {
        predictor.suggestions(for: text, in: bank).map { $0.text.lowercased() }
    }

    @Test func startOfSentenceSuggestsI() {
        let result = suggestions(WordPredictor(), after: "")
        #expect(result.count == WordPredictor.suggestionCount)
        #expect(result.first == "i")
    }

    @Test func afterIOffersActions() {
        let result = suggestions(WordPredictor(), after: "I ")
        #expect(result.contains("want"))
        #expect(!result.contains("i"))
    }

    @Test func learnsWhatThePersonSays() {
        var predictor = WordPredictor()
        for _ in 0..<3 {
            predictor.learn("pizza", after: "I want ")
        }
        #expect(suggestions(predictor, after: "I want ").first == "pizza")
    }

    @Test func twoWordsOfContextBeatOne() {
        var predictor = WordPredictor()
        for _ in 0..<3 {
            predictor.learn("water", after: "I want ")
            predictor.learn("cookie", after: "Do you want ")
        }
        #expect(suggestions(predictor, after: "I want ").first == "water")
        #expect(suggestions(predictor, after: "Do you want ").first == "cookie")
    }

    @Test func recentUseOutranksOldUse() throws {
        var predictor = WordPredictor()
        for _ in 0..<3 { predictor.learn("juice", after: "I want ") }
        // Lots of other talking in between.
        for _ in 0..<800 { predictor.learn("hello", after: "") }
        for _ in 0..<3 { predictor.learn("milk", after: "I want ") }

        let result = suggestions(predictor, after: "I want ")
        let milk = try #require(result.firstIndex(of: "milk"))
        if let juice = result.firstIndex(of: "juice") {
            #expect(milk < juice)
        }
    }

    @Test func finishesSavedPhrases() {
        // "I need" + "help" finishes the shortest saved phrase.
        #expect(suggestions(WordPredictor(), after: "I need ").first == "help")
        // Further along, the rest of a longer phrase is offered as one suggestion.
        #expect(suggestions(WordPredictor(), after: "I need to ").first == "use the bathroom")
    }

    @Test func completesPartlyTypedWords() {
        let result = suggestions(WordPredictor(), after: "I want wat")
        #expect(result.first == "water")
    }

    @Test func completionMatchesCapitalization() {
        let result = WordPredictor().suggestions(for: "Wat", in: bank).map(\.text)
        #expect(result.contains { $0.hasPrefix("W") })
    }

    @Test func forgetsAMisTap() {
        var predictor = WordPredictor()
        predictor.learn("pizza", after: "I want ")
        predictor.forgetLastLearned(ifItWas: "pizza")
        #expect(!suggestions(predictor, after: "I want ").contains("pizza"))
    }

    @Test func onlyForgetsTheWordThatWasDeleted() {
        var predictor = WordPredictor()
        predictor.learn("pizza", after: "I want ")
        predictor.forgetLastLearned(ifItWas: "something else")
        #expect(suggestions(predictor, after: "I want ").contains("pizza"))
    }

    @Test func neverRepeatsThePreviousWord() {
        var predictor = WordPredictor()
        for _ in 0..<5 { predictor.learn("want", after: "I want ") }
        #expect(!suggestions(predictor, after: "I want ").contains("want"))
    }

    @Test func onlyLooksAtTheCurrentSentence() {
        // After a full stop, it's a new sentence again.
        let result = suggestions(WordPredictor(), after: "I want water. ")
        #expect(result.first == "i")
    }

    @Test func suggestsWordsUsedOutsideTheBank() {
        var predictor = WordPredictor()
        for _ in 0..<3 { predictor.learn("Grandpa Joe", after: "I miss ") }
        #expect(suggestions(predictor, after: "I miss ").contains("grandpa joe"))
    }
}

@MainActor
struct WordBankBackupTests {
    @Test func backupRoundTripsTheWholeBank() throws {
        let bank = WordBank.standard
        let data = try WordBankBackup(bank: bank).encoded()
        let restored = try JSONDecoder().decode(WordBank.self, from: data)
        #expect(restored == bank)
    }

    @Test func mergingTheSameBankAddsNothing() {
        var bank = WordBank.standard
        bank.merge(.standard)
        #expect(bank.categories.count == WordBank.standard.categories.count)
        #expect(bank.phrases.count == WordBank.standard.phrases.count)
        #expect(bank.categories.map(\.words.count) == WordBank.standard.categories.map(\.words.count))
    }

    @Test func mergingAddsOnlyNewWordsAndCategories() throws {
        var mine = WordBank.standard
        var theirs = WordBank.standard
        let firstCategoryName = try #require(theirs.categories.first?.name)
        theirs.categories[0].words.append(AACWord(text: "Grandpa Joe", symbol: "👴", kind: .pronoun))
        theirs.categories.append(AACCategory(name: "School", symbol: "🏫", words: [
            AACWord(text: "recess", symbol: "🛝", kind: .noun),
        ]))

        mine.merge(theirs)

        let merged = try #require(mine.categories.first { $0.name == firstCategoryName })
        #expect(merged.words.contains { $0.text == "Grandpa Joe" })
        #expect(mine.categories.contains { $0.name == "School" })
        // Every word keeps a unique ID after merging.
        let ids = mine.categories.flatMap(\.words).map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func oldSettingsStillLoadWithNewOptions() throws {
        // Settings saved before haptics and language existed.
        let old = Data(#"{"keyboardHeight": 300, "speakWords": false}"#.utf8)
        let settings = try JSONDecoder().decode(KeyboardSettings.self, from: old)
        #expect(settings.keyboardHeight == 300)
        #expect(settings.speakWords == false)
        #expect(settings.hapticFeedback)
        #expect(settings.language == .english)
    }
}

@MainActor
struct PictogramTests {
    @Test func everyBuiltInPictogramIsBundled() {
        let missing = Set(BuiltInPictograms.ids.values).filter { UIImage(named: "arasaac_\($0)") == nil }
        #expect(missing.isEmpty, "Missing pictogram images: \(missing.sorted())")
    }

    @Test func everyBuiltInWordHasAPictogram() {
        let bank = WordBank.standard
        let words = bank.categories.flatMap(\.words) + bank.phrases
        let without = words.filter { BuiltInPictograms.id(for: $0.text) == nil }.map(\.text)
        #expect(without.isEmpty, "Words without a pictogram: \(without)")
    }
    @Test func chosenPictogramOverridesTheAutomaticOne() throws {
        let automatic = try #require(BuiltInPictograms.id(for: "want"))
        let other = try #require(Pictograms.bundledIDs.first { $0 != automatic })
        #expect(AACWord(text: "want", symbol: "", kind: .verb).resolvedPictogramID == automatic)
        #expect(AACWord(text: "want", symbol: "", kind: .verb, pictogramID: other).resolvedPictogramID == other)
    }

    @Test func zeroMeansUseTheEmoji() {
        let word = AACWord(text: "want", symbol: "🙏", kind: .verb, pictogramID: 0)
        #expect(word.resolvedPictogramID == nil)
        #expect(word.hasPicture)
        #expect(!AACWord(text: "want", symbol: "", kind: .verb, pictogramID: 0).hasPicture)
    }

    @Test func undownloadedPictogramFallsBackToTheAutomaticOne() {
        // An ID that's neither bundled nor saved, as after importing someone else's backup.
        let word = AACWord(text: "want", symbol: "", kind: .verb, pictogramID: 999_999_999)
        #expect(word.resolvedPictogramID == BuiltInPictograms.id(for: "want"))
    }

    @Test func wordsSavedBeforePictogramsStillLoad() throws {
        let json = #"{"id":"\#(UUID().uuidString)","text":"cake","symbol":"🎂","kind":"noun"}"#
        let word = try JSONDecoder().decode(AACWord.self, from: Data(json.utf8))
        #expect(word.pictogramID == nil)
    }

    @Test func decodesSearchResults() throws {
        let json = #"[{"_id":23710,"keywords":[{"keyword":"grandmother","type":2}]},{"_id":5,"keywords":[]}]"#
        let results = try JSONDecoder().decode([ARASAAC.Pictogram].self, from: Data(json.utf8))
        #expect(results == [ARASAAC.Pictogram(id: 23710, keyword: "grandmother"), ARASAAC.Pictogram(id: 5, keyword: "")])
    }

    @Test func searchRanksExactMatchesFirst() {
        let exact = ARASAAC.Pictogram(id: 1, keywords: ["hot dog", "dog"])
        let prefix = ARASAAC.Pictogram(id: 2, keywords: ["doghouse"])
        let word = ARASAAC.Pictogram(id: 3, keywords: ["big dogs"])
        let other = ARASAAC.Pictogram(id: 4, keywords: ["puppy"])
        #expect(exact.relevance(to: "Dog") == 0)
        #expect(prefix.relevance(to: "dog") == 1)
        #expect(word.relevance(to: "dog") == 2)
        #expect(other.relevance(to: "dog") == 4)
        // The label is the keyword that matched, not just the first one.
        #expect(exact.label(for: "dog") == "dog")
    }

    @Test @MainActor func localSearchFindsBuiltInPictogramsOffline() throws {
        let results = LocalPictogramIndex.search("want")
        let first = try #require(results.first)
        #expect(first.relevance(to: "want") == 0)
        #expect(first.id == BuiltInPictograms.id(for: "want"))
        #expect(Pictograms.isAvailable(first.id), "Built-in pictograms show without the internet")
        #expect(LocalPictogramIndex.search("   ").isEmpty)
    }
}

struct FavoritesTests {
    @Test func favoritesComeFirstOnTheKeyboard() throws {
        var bank = WordBank.standard
        let word = try #require(bank.categories.first?.words.first)
        bank.setFavorite(word.id, true)
        #expect(bank.keyboardCategories.map(\.id).prefix(2) == [WordBank.favoritesCategoryID, WordBank.phrasesCategoryID])
        #expect(bank.favoritesCategory?.words == [word])
    }

    @Test func noFavoritesCategoryWhenEmpty() {
        #expect(WordBank.standard.keyboardCategories.first?.id == WordBank.phrasesCategoryID)
    }

    @Test func deletedWordsDropOutOfFavorites() throws {
        var bank = WordBank.standard
        let word = try #require(bank.categories.first?.words.first)
        bank.setFavorite(word.id, true)
        bank.categories[0].words.removeFirst()
        #expect(bank.favorites.isEmpty)
        #expect(bank.favoritesCategory == nil)
    }

    @Test func favoritesSurviveSavingAndMerging() throws {
        var original = WordBank.standard
        let word = try #require(original.categories.first?.words.first)
        let phrase = try #require(original.phrases.first)
        original.setFavorite(phrase.id, true)
        original.setFavorite(word.id, true)

        let decoded = try JSONDecoder().decode(WordBank.self, from: JSONEncoder().encode(original))
        #expect(decoded.favorites == [phrase, word])

        // Merging into a bank with the same words stars the matching ones.
        var other = WordBank.standard
        other.merge(original)
        #expect(Set(other.favorites.map(\.text)) == [phrase.text, word.text])
    }
}

struct BuiltInWordBankTests {
    @Test func categoriesAreInAACOrder() {
        let names = WordBank.standard.categories.map(\.name)
        #expect(Array(names.prefix(16)) == [
            "Core", "People", "Actions", "Feelings", "Questions", "Social", "Food", "Drinks", "Places",
            "School", "Body", "Animals", "Clothes", "Transport", "Time", "Colors",
        ])
        // Numbers are typed with the number keys, so they're a download, not a built-in category.
        #expect(!names.contains("Numbers"))
        #expect(MorePictogramPack.all.first { $0.name == "Numbers" }?.words.contains { $0.text == "5" } == true)
    }

    @Test func untouchedNumbersCategoryIsRemovedFromVersion4Banks() {
        var untouched = WordBank(
            categories: [AACCategory(name: "Numbers", symbol: "🔢", words: [AACWord("1", "", .descriptor), AACWord("2", "", .descriptor)])],
            builtInVersion: 4
        )
        untouched.mergeNewBuiltInWords()
        #expect(!untouched.categories.contains { $0.name == "Numbers" })

        var customized = WordBank(
            categories: [AACCategory(name: "Numbers", symbol: "🔢", words: [AACWord("1", "", .descriptor), AACWord("my lucky number", "", .noun)])],
            builtInVersion: 4
        )
        customized.mergeNewBuiltInWords()
        #expect(customized.categories.contains { $0.name == "Numbers" })
    }

    @Test func hasALargeVocabularyWithoutDuplicatesInACategory() {
        let standard = WordBank.standard
        let words = standard.categories.flatMap(\.words)
        #expect(words.count > 1_500)
        // Words may repeat across categories where the context needs them (fish to eat and
        // fish the animal), but never twice in the same category.
        for category in standard.categories {
            let texts = category.words.map { $0.text.lowercased() }
            #expect(Set(texts).count == texts.count, "Repeated in \(category.name)")
        }
        #expect(WordBank.builtInRepeatedWords.contains("fish"))
    }

    @Test func repeatedWordsWithAnotherMeaningHaveTheirOwnPicture() throws {
        let standard = WordBank.standard
        let food = try #require(standard.categories.first { $0.name == "Food" }?.words.first { $0.text == "orange" })
        let color = try #require(standard.categories.first { $0.name == "Colors" }?.words.first { $0.text == "orange" })
        let foodPicture = Pictograms.resolvedID(text: food.text, chosenID: food.pictogramID)
        let colorPicture = Pictograms.resolvedID(text: color.text, chosenID: color.pictogramID)
        #expect(foodPicture != nil && colorPicture != nil && foodPicture != colorPicture)
    }

    @Test func olderBanksAreReorderedAndKeepTheirOwnWords() throws {
        var bank = WordBank(
            categories: [
                AACCategory(name: "Food", symbol: "🍎", words: [AACWord("water", "💧", .noun)]),
                AACCategory(name: "My Stuff", symbol: "📁", words: [AACWord("my thing", "", .noun)]),
                AACCategory(name: "Core", symbol: "🧱", words: []),
            ],
            builtInVersion: 3
        )
        bank.mergeNewBuiltInWords()
        let names = bank.categories.map(\.name)
        #expect(names.first == "Core")
        #expect(names.last == "My Stuff")
        // "water" moved to Drinks in the built-in bank, but isn't added a second time.
        #expect(bank.categories.flatMap(\.words).count { $0.text == "water" } == 1)
        #expect(bank.builtInVersion == WordBank.currentBuiltInVersion)
    }

    @Test func downloadPacksDontRepeatBuiltInWordsInTheSameCategory() {
        let builtIn = WordBank.standard.downloadedIndex
        let packs = MorePictogramPack.all
        #expect(packs.count > 10)
        let packWords = packs.flatMap(\.words)
        #expect(packWords.count > 7_000)
        for pack in packs {
            #expect(pack.words.allSatisfy { !builtIn.contains($0, inPackNamed: pack.name) }, "\(pack.name)")
        }
    }

    @Test @MainActor func addingDownloadedWordsSkipsDuplicates() throws {
        let store = WordBankStore()
        let original = store.bank
        defer { store.bank = original }
        let pack = try #require(MorePictogramPack.all.first { $0.name == "Animals" })
        let entries = Array(pack.words.prefix(3))
        store.addDownloadedWords(entries, toCategoryNamed: "Animals", symbol: pack.symbol)
        store.addDownloadedWords(entries, toCategoryNamed: "Animals", symbol: pack.symbol)
        let animals = try #require(store.bank.categories.first { $0.name == "Animals" })
        for entry in entries {
            let matches = animals.words.filter { $0.text == entry.text }
            #expect(matches.count == 1)
            #expect(matches.first?.pictogramID == entry.pictogramID)
        }
    }
}

@MainActor
struct PredictionGrammarTests {
    let bank = WordBank.standard

    private func suggestions(_ predictor: WordPredictor, after text: String) -> [String] {
        predictor.suggestions(for: text, in: bank).map { $0.text.lowercased() }
    }

    @Test func verbsAgreeWithTheSubject() {
        let predictor = WordPredictor()
        let afterShe = suggestions(predictor, after: "she ")
        #expect(afterShe.contains("is"))
        #expect(!afterShe.contains("are") && !afterShe.contains("am") && !afterShe.contains("want"))
        #expect(suggestions(predictor, after: "they ").first == "are")
        #expect(!suggestions(predictor, after: "I ").contains("is"))
    }

    @Test func madeVerbFormsKeepTheirPicture() throws {
        let words = WordPredictor().suggestions(for: "he ", in: bank)
        let wants = try #require(words.first { $0.text == "wants" })
        let want = try #require(bank.categories.flatMap(\.words).first { $0.text.lowercased() == "want" })
        #expect(wants.symbol == want.symbol)
    }

    @Test func plainVerbAfterTo() {
        let result = suggestions(WordPredictor(), after: "I want to ")
        #expect(result.allSatisfy { !$0.hasSuffix("s") || $0 == "use the bathroom" })
    }

    @Test func wordForms() {
        #expect(PredictionGrammar.thirdPerson(of: "want") == "wants")
        #expect(PredictionGrammar.thirdPerson(of: "go") == "goes")
        #expect(PredictionGrammar.thirdPerson(of: "cry") == "cries")
        #expect(PredictionGrammar.thirdPerson(of: "play") == "plays")
        #expect(PredictionGrammar.thirdPerson(of: "have") == "has")
        #expect(PredictionGrammar.startsWithVowelSound("apple"))
        #expect(PredictionGrammar.startsWithVowelSound("hour"))
        #expect(!PredictionGrammar.startsWithVowelSound("unicorn"))
        #expect(!PredictionGrammar.startsWithVowelSound("dog"))
    }

    @Test func articleMatchesTheNextWord() {
        let slot = PredictionGrammar.Slot.nounPhrase(article: "a")
        let apple = PredictionGrammar.fit("apple", slot: slot, kind: .noun, isKnownVerb: { _ in false })
        let banana = PredictionGrammar.fit("banana", slot: slot, kind: .noun, isKnownVerb: { _ in false })
        #expect(apple < banana)
    }

    @Test func learnsWholeSentences() {
        var predictor = WordPredictor()
        predictor.learnSentence("I want to see grandma today")
        #expect(suggestions(predictor, after: "I want to ").first == "see")
        #expect(suggestions(predictor, after: "want to see ").first == "grandma")
    }

    @Test func skipsNumbersAndAddresses() {
        var predictor = WordPredictor()
        predictor.learnSentence("call me at 5551234 or bob@example.com")
        #expect(!suggestions(predictor, after: "me at ").contains("5551234"))
    }
}
