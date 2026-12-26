//
//  AACKeyboardView.swift
//  Shared between the AAC-Keyboard app (for previews) and the AACKeyboard extension.
//
//  The keyboard UI: a category bar, a grid of word tiles, and a row of utility keys.
//

import SwiftUI

/// State the keyboard controller shares with the SwiftUI view.
@MainActor
@Observable
final class KeyboardState {
    var bank: WordBank
    var settings: KeyboardSettings
    /// Whether the system wants a "next keyboard" (globe) key.
    var showsGlobeKey = true
    /// Whether to show a key that hides the keyboard, like the system keyboard has on iPad.
    var showsDismissKey = false
    /// Whether the person turned on Full Access (needed for speech).
    var hasFullAccess = true
    /// Predicted next words (or completions of a partly typed word) for the suggestion bar.
    var suggestions: [AACWord] = []
    /// Whether Prediction Intelligence is still picking the next words. The suggestion bar
    /// shows a short loading shimmer until they appear.
    var isRankingSuggestions = false
    /// Sentence Intelligence's full sentences, shown on the Apple Intelligence page. The
    /// suggestion bar shows only predicted words.
    var intelligentSuggestions: [IntelligentSuggestion] = []
    /// Whether Sentence Intelligence is still writing sentences (thinking bubbles show).
    var isThinkingSentences = false
    /// The category whose words are showing. Kept here rather than in the view so it
    /// survives the view being rebuilt (e.g. the Settings preview inside a Form).
    var selectedCategoryID: AACCategory.ID?
    /// Whether the 123 page (numbers and symbols) is showing in place of the word tiles.
    var isShowingSymbols = false {
        didSet { if isShowingSymbols { isShowingIntelligence = false } }
    }
    /// Whether the Apple Intelligence button shows at the start of the category bar
    /// (Prediction Intelligence or Sentence Intelligence is on and the device supports Apple Intelligence).
    var showsIntelligenceButton = false {
        didSet { if !showsIntelligenceButton { isShowingIntelligence = false } }
    }
    /// Whether the Apple Intelligence page (the full sentence and likely next words) is
    /// showing in place of the word tiles.
    var isShowingIntelligence = false
    /// The grammatically fitting next words, best first, for the Apple Intelligence page.
    var intelligentWords: [AACWord] = []
    /// When the last key press was accepted, for Ignore Repeated Taps. Not shown anywhere,
    /// so changing it doesn't redraw the keyboard.
    @ObservationIgnored var lastAcceptedPress = Date.distantPast

    /// Shows ARASAAC's picture on Phrase Intelligence tiles that don't have a bundled one.
    /// The pictures are downloaded (with Full Access) and kept in memory only; a tile keeps its
    /// emoji if there's no connection.
    func loadQuickPictures() async {
        guard hasFullAccess else { return }
        let missing = intelligentWords.compactMap { word -> (UUID, Int)? in
            guard word.resolvedPictogramID == nil, let id = BuiltInPictograms.onlineID(for: word.text) else { return nil }
            return (word.id, id)
        }
        guard !missing.isEmpty else { return }
        var found: [UUID: Int] = [:]
        await withTaskGroup(of: (UUID, Int, Bool).self) { group in
            for (wordID, id) in missing {
                group.addTask { (wordID, id, await QuickPictures.load(id)) }
            }
            for await (wordID, id, loaded) in group where loaded {
                found[wordID] = id
            }
        }
        guard !Task.isCancelled, !found.isEmpty else { return }
        intelligentWords = intelligentWords.map { word in
            guard let id = found[word.id] else { return word }
            var pictured = word
            pictured.pictogramID = id
            return pictured
        }
    }

    init(bank: WordBank, settings: KeyboardSettings, hasFullAccess: Bool = true) {
        self.bank = bank
        self.settings = settings
        self.hasFullAccess = hasFullAccess
        // Start with sentence-starter predictions so previews show the bar too.
        self.suggestions = WordPredictor().suggestions(for: "", in: bank)
    }
}

/// A full sentence from Sentence Intelligence. Choosing it replaces the words of the
/// current sentence.
struct IntelligentSuggestion: Identifiable, Equatable {
    let id = UUID()
    var text: String
}

/// Callbacks into whatever hosts the keyboard (the extension's text proxy, or nothing in previews).
struct KeyboardActions {
    var insertWord: (AACWord) -> Void = { _ in }
    var insertSuggestion: (AACWord) -> Void = { _ in }
    /// Uses a Sentence Intelligence sentence.
    var insertIntelligentSuggestion: (IntelligentSuggestion) -> Void = { _ in }
    var insertPunctuation: (String) -> Void = { _ in }
    /// Inserts a character from the 123 symbols page.
    var insertSymbol: (String) -> Void = { _ in }
    var insertSpace: () -> Void = {}
    var deleteWord: () -> Void = {}
    var returnKey: () -> Void = {}
    var speakText: () -> Void = {}
    var toggleSpeech: () -> Void = {}
    var nextKeyboard: () -> Void = {}
    /// Hides the keyboard (iPad).
    var dismissKeyboard: () -> Void = {}

    /// No-op actions for previews inside the app.
    static let preview = KeyboardActions()
}

struct AACKeyboardView: View {
    let state: KeyboardState
    let actions: KeyboardActions


    private let spacing: CGFloat = 6


    /// Favorites and saved phrases (when there are any) followed by the regular categories.
    private var categories: [AACCategory] {
        state.bank.keyboardCategories
    }

    private var selectedCategory: AACCategory? {
        categories.first { $0.id == state.selectedCategoryID } ?? categories.first
    }

    var body: some View {
        VStack(spacing: spacing) {
            if showsSuggestionBar {
                suggestionBar
            }
            categoryBar
            if state.settings.speakWords && !state.hasFullAccess {
                Label("Turn on Allow Full Access in Settings to hear words spoken.", systemImage: "speaker.slash")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if state.isShowingSymbols {
                symbolsGrid
            } else if state.isShowingIntelligence {
                intelligenceGrid
            } else {
                wordGrid
            }
            bottomRow
        }
        .padding(.horizontal, spacing)
        .padding(.bottom, spacing)
        // The suggestion bar's tap areas reach right up to the top edge of the keyboard
        // (like the system keyboard's predictions), so it needs no padding above it.
        .padding(.top, showsSuggestionBar ? 0 : spacing)
        // The keyboard has no toolbars for content to scroll under, so the system's
        // Liquid Glass scroll edge blur only smears the category chips and tiles.
        .adaptiveScrollEdgeEffectHidden()
        // Like the system keyboard, text grows only up to the largest standard size so the
        // word grid keeps its room. At accessibility sizes, touching and holding a key shows
        // it enlarged with the Large Content Viewer instead.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: - Motor access

    /// Wraps a key's action so presses that come too soon after the last one are ignored
    /// (Customize › Touch › Ignore Repeated Taps). Helps people with tremors.
    private func guarded(_ action: @escaping () -> Void) -> () -> Void {
        { [state] in
            let interval = state.settings.ignoreRepeatDuration
            let now = Date()
            if interval > 0, now.timeIntervalSince(state.lastAcceptedPress) < interval { return }
            state.lastAcceptedPress = now
            action()
        }
    }

    // MARK: - Suggestion bar

    /// Shown whenever predictions are on, even with nothing to suggest, so the word tiles
    /// never jump up and down. People rely on muscle memory to find words in the same place.
    private var showsSuggestionBar: Bool {
        state.settings.showPredictions
    }

    /// Height of the suggestion bar, from the top edge of the keyboard: tall enough for a
    /// pictogram people can make out, and more than the standard 44 pt tap target. Every
    /// slot's tap area is the full height and a full third of the width.
    private static let suggestionBarHeight: CGFloat = 48

    /// QuickType-style row of predicted words, styled like the system keyboard: plain centered
    /// words separated by thin dividers, with no button backgrounds. Tapping one inserts it
    /// (or finishes a partly typed word).
    private var suggestionBar: some View {
        HStack(spacing: 0) {
            if state.suggestions.isEmpty && state.isRankingSuggestions {
                // Prediction Intelligence is still choosing: a brief shimmer in each slot.
                ForEach(0..<3, id: \.self) { index in
                    if index > 0 {
                        Divider()
                            .frame(height: 28)
                    }
                    SuggestionLoadingShimmer()
                        .frame(maxWidth: .infinity, minHeight: Self.suggestionBarHeight)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Finding suggestions")
            } else {
                // Always three equal slots, like the system keyboard, so each word's tap area
                // is its whole third of the bar, wherever the word sits and however many there are.
                ForEach(0..<Self.suggestionSlots, id: \.self) { index in
                    if index > 0 {
                        Divider()
                            .frame(height: 28)
                    }
                    if index < state.suggestions.count {
                        suggestionButton(state.suggestions[index])
                    } else {
                        Color.clear
                            .frame(maxWidth: .infinity, minHeight: Self.suggestionBarHeight)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .frame(height: Self.suggestionBarHeight)
        // The outer slots reach the keyboard's edges, so a tap in the side margin still
        // picks the word, like the system keyboard's predictions.
        .padding(.horizontal, -spacing)
    }

    /// How many places the suggestion bar has.
    private static let suggestionSlots = WordPredictor.suggestionCount

    /// One predicted word, filling its whole slot of the bar.
    private func suggestionButton(_ word: AACWord) -> some View {
        Button(action: guarded { actions.insertSuggestion(word) }) {
            // The emoji and word are centered together as one unit in the slot, sitting
            // on the same text line with the same small gap in every slot.
            HStack(spacing: 6) {
                if state.settings.showSymbols, word.hasPicture {
                    PictogramView(word: word, size: 34)
                }
                Text(word.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .font(.body)
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            // The whole slot, edge to edge and top to bottom, is the tap area.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        // The same key style as the word tiles: the slot shades the moment a finger lands
        // and every tap, however quick, flashes. The slot keeps its identity when the
        // suggestions change (no `.id(word.id)`), so a tap that lands while Prediction
        // Intelligence swaps the words isn't cancelled.
        .keyboardKeyStyle(holdDuration: state.settings.holdDuration, cornerRadius: 10, fallback: KeyboardKeyButtonStyle(cornerRadius: 10))
        .accessibilityLabel(word.text)
        .accessibilityHint("Suggested word")
        .accessibilityAddTraits(.isKeyboardKey)
        .accessibilityShowsLargeContentViewer { Text(word.text) }
    }

    // MARK: - Category bar

    private var categoryBar: some View {
        ScrollView(.horizontal) {
            AdaptiveGlassContainer(spacing: spacing) {
                HStack(spacing: spacing) {
                    if state.showsIntelligenceButton {
                        intelligenceChip
                    }
                    ForEach(categories) { category in
                        categoryChip(
                            category,
                            isSelected: !state.isShowingSymbols && !state.isShowingIntelligence
                                && category.id == selectedCategory?.id
                        ) {
                            // Picking a category also leaves the symbols and Apple Intelligence pages.
                            state.selectedCategoryID = category.id
                            state.isShowingSymbols = false
                            state.isShowingIntelligence = false
                        }
                    }
                }
                // Inset to line up with the keys; the bar itself reaches the keyboard's edges,
                // so chips scroll right to the edge and the end chips' margins are tappable.
                .padding(.horizontal, 2 + spacing)
                .padding(.vertical, 2)
            }
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -spacing)
        .fixedSize(horizontal: false, vertical: true)
        // The chips' taller tap areas overlap the gaps above and below the bar instead of
        // making it taller, so the word grid keeps its room.
        .padding(.vertical, -Self.chipHitSlop)
    }

    /// How far a category chip's tap area reaches past the chip, above and below: with the
    /// chip's own 32 pt that makes the 44 pt minimum. It fits inside the 6 pt gaps.
    private static let chipHitSlop: CGFloat = 6

    private func categoryChip(_ category: AACCategory, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                // Categories use their emoji; pictograms are for the words themselves.
                Text(category.symbol)
                    .accessibilityHidden(true)
                Text(category.name)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.leading, 8)
            .padding(.trailing, 14)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            // Interactive Liquid Glass does the press animation itself (no custom bounce).
            .adaptiveGlass(
                isSelected ? .regular.tint(.selectedChip).interactive() : .regular.interactive(),
                in: .capsule
            )
            // A taller invisible tap area (44 pt), reaching into the gaps above and below.
            .padding(.vertical, Self.chipHitSlop)
            .contentShape(.rect)
        }
        .buttonStyle(KeyboardChipButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Text("\(category.symbol) \(category.name)")
        }
    }

    // MARK: - Apple Intelligence page

    private func intelligenceHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    /// Sentence Intelligence's sentences, thinking bubbles while it writes, or "Nothing to identify".
    private func intelligenceSection(_ title: LocalizedStringKey, suggestions: [IntelligentSuggestion]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            intelligenceHeader(title)
            if state.isThinkingSentences {
                IntelligenceGeneratingPanel(cornerRadius: 12)
                    .frame(height: 44)
                    .transition(.opacity)
            } else if suggestions.isEmpty {
                Text("Nothing to identify")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
            } else {
                ForEach(suggestions) { suggestion in
                    Button(action: guarded { actions.insertIntelligentSuggestion(suggestion) }) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            AppleIntelligenceText(verbatim: suggestion.text, shimmerDuration: .seconds(2))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.body.weight(.medium))
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .adaptiveGlass(.regular, in: .rect(cornerRadius: 12))
                        .contentShape(.rect(cornerRadius: 12))
                    }
                    .id(suggestion.id)
                    .keyboardKeyStyle(holdDuration: state.settings.holdDuration, cornerRadius: 12, fallback: KeyboardKeyButtonStyle(cornerRadius: 12))
                    .accessibilityLabel(suggestion.text)
                    .accessibilityHint("On-Device AI sentence. Replaces the words you typed.")
                    .accessibilityAddTraits(.isKeyboardKey)
                }
            }
        }
    }

    /// The sparkle button at the start of the category bar. Its bubble glows while Sentence
    /// Intelligence has sentences ready, and it opens the Apple Intelligence page.
    private var intelligenceChip: some View {
        let isSelected = state.isShowingIntelligence
        return Button {
            state.isShowingIntelligence.toggle()
            if state.isShowingIntelligence { state.isShowingSymbols = false }
        } label: {
            // The sparkle plus a word makes a bigger, clearer target than the icon alone.
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .accessibilityHidden(true)
                Text("Intelligence")
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            // Interactive Liquid Glass does the press animation itself (no custom bounce).
            .adaptiveGlass(
                isSelected ? .regular.tint(.selectedChip).interactive() : .regular.interactive(),
                in: .capsule
            )
            // The whole bubble glows while Sentence Intelligence has sentences ready.
            .appleIntelligenceGlow(
                state.settings.showsIntelligenceGlow && !state.intelligentSuggestions.isEmpty && !isSelected,
                in: .capsule
            )
            .padding(.vertical, Self.chipHitSlop)
            .contentShape(.rect)
        }
        .buttonStyle(KeyboardChipButtonStyle())
        // Matches the visible word, so Voice Control's "Tap Intelligence" works.
        .accessibilityLabel("Intelligence")
        .accessibilityValue(state.intelligentSuggestions.isEmpty ? "" : "Suggestions ready")
        .accessibilityHint("Shows full sentences and the words likely to come next")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Label("Intelligence", systemImage: "sparkles")
        }
    }

    /// The Apple Intelligence page: Sentence Intelligence's full sentences, then Phrase
    /// Intelligence (the predicted next words with their pictures). Empty sections say
    /// "Nothing to identify"; while Apple Intelligence works, thinking bubbles show.
    private var intelligenceGrid: some View {
        GeometryReader { proxy in
            let count = GridMetrics.columnCount(
                for: proxy.size.width,
                minTileWidth: state.settings.tileSize.minWidth,
                spacing: spacing,
                preferEven: proxy.crossesDisplayDivision
            )
            let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)

            ScrollView {
                VStack(alignment: .leading, spacing: spacing) {
                    Label("On-Device AI can make mistakes. Check suggestions before you send them.", systemImage: "exclamationmark.bubble")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                    // Phrase Intelligence is part of Prediction Intelligence: with that turned
                    // off in Settings › On-Device AI, the section isn't shown at all.
                    if state.settings.useAppleIntelligence {
                        intelligenceHeader("Phrase Intelligence")
                        if state.isRankingSuggestions {
                            // Apple Intelligence is choosing: one glowing panel where the words will go.
                            IntelligenceGeneratingPanel(cornerRadius: WordTile.cornerRadius)
                                .frame(height: state.settings.tileSize.height * 2 + spacing)
                                .padding(2)
                        } else if state.intelligentWords.isEmpty {
                            Text("Nothing to identify")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(12)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                        } else {
                            // No glass container: it draws all the glass itself, so a pressed key's glass
                            // wouldn't grow together with its picture and words.
                            Group {
                                LazyVGrid(columns: columns, spacing: spacing) {
                                    ForEach(Array(state.intelligentWords.enumerated()), id: \.element.id) { index, word in
                                        wordKey(word, column: index % count, of: count)
                                    }
                                }
                                .padding(Self.gridInset)
                            }
                            // Pictures that aren't bundled come from ARASAAC while this page is open.
                            .task(id: state.intelligentWords.map(\.id)) {
                                await state.loadQuickPictures()
                            }
                        }
                    }
                    // Full sentences come last, below the predicted words.
                    if state.settings.useQuickWording {
                        intelligenceSection("Sentence Intelligence", suggestions: state.intelligentSuggestions)
                    }
                }
                .padding(.horizontal, spacing)
                .background(ImmediateKeyTouches())
            }
            .scrollIndicators(.hidden)
            // Reaches the keyboard's edges, like the word grid.
            .padding(.horizontal, -spacing)
        }
    }

    // MARK: - Symbols page

    /// A scrolling page of punctuation and symbols, grouped like the system keyboard's symbol pages.
    private var symbolsGrid: some View {
        GeometryReader { proxy in
            // As many columns of at least 40 pt as fit, like an adaptive grid, but counted
            // so the keys in the outer columns know to reach out to the keyboard's edges.
            let count = max(1, Int((proxy.size.width - Self.gridInset * 2 + spacing) / (40 + spacing)))
            let columns = Array(repeating: GridItem(.flexible(minimum: 40, maximum: 64), spacing: spacing), count: count)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(KeyboardSymbols.groups) { group in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 4)
                                .accessibilityAddTraits(.isHeader)
                            // No glass container: it draws all the glass itself, so a pressed key's glass
                            // wouldn't grow together with its picture and words.
                            LazyVGrid(columns: columns, spacing: spacing) {
                                ForEach(Array(group.symbols.enumerated()), id: \.element) { index, symbol in
                                    symbolKey(symbol, column: index % count, of: count)
                                }
                            }
                            .padding(Self.gridInset)
                        }
                    }
                }
                .padding(.horizontal, spacing)
                .background(ImmediateKeyTouches())
            }
            .scrollIndicators(.hidden)
            // Reaches the keyboard's edges, like the word grid.
            .padding(.horizontal, -spacing)
        }
    }

    private func symbolKey(_ symbol: String, column: Int, of columns: Int) -> some View {
        let outset = KeyHitArea.grid(column: column, of: columns, gap: spacing, edgeMargin: spacing + Self.gridInset)
        return Button(action: guarded { actions.insertSymbol(symbol) }) {
            Text(symbol)
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 44)
                // Not interactive glass, for the same reason as the word tiles.
                .adaptiveGlass(.regular, in: .rect(cornerRadius: 10))
        }
        .keyboardKeyStyle(
            holdDuration: state.settings.holdDuration,
            cornerRadius: 10,
            hitOutset: outset,
            fallback: KeyboardKeyButtonStyle(cornerRadius: 10, hitOutset: outset)
        )
        .accessibilityLabel(KeyboardSymbols.spokenName(for: symbol))
        // VoiceOver treats these like typing keys (touch typing works).
        .accessibilityAddTraits(.isKeyboardKey)
        .accessibilityShowsLargeContentViewer { Text(symbol) }
    }

    // MARK: - Word grid

    private var wordGrid: some View {
        GeometryReader { proxy in
            // On iPhone Duo, prefer an even number of columns when the display is folded.
            let isFolded = proxy.crossesDisplayDivision
            // Phrases get double-width tiles so whole sentences stay readable.
            let isPhrases = selectedCategory?.id == WordBank.phrasesCategoryID
            let count = GridMetrics.columnCount(
                for: proxy.size.width,
                minTileWidth: state.settings.tileSize.minWidth * (isPhrases ? 2 : 1),
                spacing: spacing,
                preferEven: isFolded
            )
            let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)

            ScrollView {
                // Keys react the moment a finger lands (see ImmediateKeyTouches).
                Group {
                if let category = selectedCategory, !category.words.isEmpty {
                    // No glass container: it draws all the glass itself, so a pressed key's glass
                    // wouldn't grow together with its picture and words.
                    Group {
                        LazyVGrid(columns: columns, spacing: spacing) {
                            ForEach(Array(category.words.enumerated()), id: \.element.id) { index, word in
                                wordKey(word, column: index % count, of: count)
                            }
                        }
                        .padding(Self.gridInset)
                        .padding(.horizontal, spacing)
                    }
                } else {
                    Text("No words yet. Add some in the Expressive Keyboard app.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
                }
                .background(ImmediateKeyTouches())
            }
            .scrollIndicators(.hidden)
            // The scroll view reaches the keyboard's edges (its content is inset back), so
            // touches in the side margins reach the keys in the outer columns.
            .padding(.horizontal, -spacing)
        }
        .id(selectedCategory?.id) // Reset scroll position when switching categories.
    }

    /// Room around a grid of keys so a pressed key can grow without being cut off.
    private static let gridInset: CGFloat = 2

    /// A word or Phrase Intelligence key whose touch area covers the gaps around it and,
    /// in the outer columns, the margin out to the keyboard's edge.
    private func wordKey(_ word: AACWord, column: Int, of columns: Int) -> some View {
        let outset = KeyHitArea.grid(column: column, of: columns, gap: spacing, edgeMargin: spacing + Self.gridInset)
        return Button(action: guarded { actions.insertWord(word) }) {
            WordTile(word: word, settings: state.settings, isInteractive: false)
        }
        .keyboardKeyStyle(
            holdDuration: state.settings.holdDuration,
            hitOutset: outset,
            fallback: KeyboardKeyButtonStyle(hitOutset: outset)
        )
        .accessibilityAddTraits(.isKeyboardKey)
        .accessibilityShowsLargeContentViewer { Text(word.text) }
    }

    // MARK: - Bottom row

    private var bottomRow: some View {
        AdaptiveGlassContainer(spacing: spacing) {
            // On narrow screens (like the folded iPhone Duo or the app's Settings preview)
            // drop the optional keys rather than squeezing the space bar to nothing.
            ViewThatFits(in: .horizontal) {
                bottomRowKeys(showsSpeechToggle: true)
                bottomRowKeys(showsSpeechToggle: false)
            }
        }
        .foregroundStyle(.primary)
        // The keys' invisible tap area reaches up over the gap above the row (see KeyButtonStyle);
        // pull the row up by the same amount so the visible keys stay where they were.
        .padding(.top, -KeyButtonStyle.topHitSlop)
    }

    /// The bottom row, built like the system keyboard's: mode and speech keys on the left,
    /// editing keys on the right, and the space bar centered between them.
    private func bottomRowKeys(showsSpeechToggle: Bool) -> some View {
        CenteredSpaceBarLayout(spacing: spacing) {
            HStack(spacing: spacing) {
                if state.showsGlobeKey {
                    key("globe", label: "Next keyboard", spokenNames: ["Next keyboard", "Globe"], reachesEdge: .leading, action: actions.nextKeyboard)
                }
                symbolsKey
                if showsSpeechToggle {
                    key(
                        state.settings.speakWords ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        label: state.settings.speakWords ? "Turn off speaking words" : "Turn on speaking words",
                        spokenNames: [state.settings.speakWords ? "Turn off speaking words" : "Turn on speaking words", "Speaker"],
                        action: actions.toggleSpeech
                    )
                }
            }

            Button(action: guarded(actions.insertSpace)) {
                Text("space")
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: Self.keyLabelHeight)
            }
            .buttonStyle(KeyButtonStyle(gap: spacing))
            .accessibilityLabel("Space")
            .accessibilityAddTraits(.isKeyboardKey)
            .accessibilityShowsLargeContentViewer { Text("space") }

            HStack(spacing: spacing) {
                key("text.bubble.fill", label: "Speak sentence", spokenNames: ["Speak sentence", "Speak"], action: actions.speakText)
                // Holding delete keeps deleting, like the system keyboard.
                key("delete.left", label: "Delete word", spokenNames: ["Delete word", "Delete"], feedback: .delete, action: actions.deleteWord)
                    .buttonRepeatBehavior(.enabled)
                key("return", label: "Return", reachesEdge: state.showsDismissKey ? nil : .trailing, action: actions.returnKey)
                if state.showsDismissKey {
                    key("keyboard.chevron.compact.down", label: "Hide keyboard", spokenNames: ["Hide keyboard", "Hide"], reachesEdge: .trailing, action: actions.dismissKeyboard)
                }
            }
        }
    }

    /// Key label height. With the key's padding this makes keys 44 pt tall, the minimum
    /// tap target in Apple's Human Interface Guidelines.
    private static let keyLabelHeight: CGFloat = 36

    /// Switches between the word tiles and the symbols page, like the system keyboard's 123/ABC key.
    private var symbolsKey: some View {
        Button {
            state.isShowingSymbols.toggle()
        } label: {
            Text(state.isShowingSymbols ? "ABC" : "123")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 30, maxWidth: .infinity, minHeight: Self.keyLabelHeight)
        }
        .buttonStyle(KeyButtonStyle(reachesEdge: state.showsGlobeKey ? nil : .leading, gap: spacing))
        .accessibilityLabel(state.isShowingSymbols ? "Show words" : "Show numbers and symbols")
        // Short names Voice Control users can say, besides the full label.
        .accessibilityInputLabels(
            state.isShowingSymbols
                ? ["Show words", "ABC", "Words"]
                : ["Show numbers and symbols", "123", "Numbers", "Symbols"]
        )
        .accessibilityShowsLargeContentViewer()
    }

    private func key(
        _ systemImage: String,
        label: String,
        /// Names Voice Control users can say to press the key, including shorter ones.
        spokenNames: [String] = [],
        feedback: KeyFeedback.Kind = .space,
        /// Set on the key at either end of the row, whose touch area reaches the keyboard's edge.
        reachesEdge: HorizontalEdge? = nil,
        action: @escaping () -> Void
    ) -> some View {
        // Delete repeats while held on purpose, so it isn't limited by Ignore Repeated Taps.
        Button(action: feedback == .delete ? action : guarded(action)) {
            Image(systemName: systemImage)
                .frame(minWidth: 22, maxWidth: .infinity, minHeight: Self.keyLabelHeight)
        }
        .buttonStyle(KeyButtonStyle(feedback: feedback, reachesEdge: reachesEdge, gap: spacing))
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isKeyboardKey)
        .accessibilityInputLabels(spokenNames.isEmpty ? [label] : spokenNames)
        // With large accessibility text sizes, touching and holding a key shows its symbol
        // and name enlarged, as on the system keyboard.
        .accessibilityShowsLargeContentViewer {
            Image(systemName: systemImage)
            Text(label)
        }
    }
}

/// Lays out [left keys, space bar, right keys] so the space bar is exactly centered:
/// both side groups always get the same width, whatever keys they hold. The space bar
/// aims for about a third of the row and gives up width before the side keys get cramped.
private struct CenteredSpaceBarLayout: Layout {
    var spacing: CGFloat
    /// Share of the row the space bar aims for, like the system keyboard's.
    var preferredSpaceFraction: CGFloat = 0.36
    var minimumSpaceWidth: CGFloat = 64

    /// The narrowest each side group can be without squeezing its keys.
    private func minimumSideWidth(_ subviews: Subviews) -> CGFloat {
        let left = subviews[0].sizeThatFits(ProposedViewSize(width: 0, height: nil)).width
        let right = subviews[2].sizeThatFits(ProposedViewSize(width: 0, height: nil)).width
        return max(left, right)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 3 else { return .zero }
        let minimumWidth = minimumSideWidth(subviews) * 2 + minimumSpaceWidth + spacing * 2
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        // Reporting the minimum as the ideal width lets ViewThatFits drop optional keys
        // when even the minimum doesn't fit.
        let width = proposal.width.map { max($0, minimumWidth) } ?? minimumWidth
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let available = bounds.width - spacing * 2
        let sideMinimum = minimumSideWidth(subviews)
        let spaceWidth = max(minimumSpaceWidth, min(available * preferredSpaceFraction, available - sideMinimum * 2))
        let sideWidth = (available - spaceWidth) / 2
        let height = bounds.height

        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: sideWidth, height: height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + sideWidth + spacing, y: bounds.minY),
            proposal: ProposedViewSize(width: spaceWidth, height: height)
        )
        subviews[2].place(
            at: CGPoint(x: bounds.maxX - sideWidth, y: bounds.minY),
            proposal: ProposedViewSize(width: sideWidth, height: height)
        )
    }
}

/// A glass key for the bottom row. Besides drawing the key, it adds an invisible strip above it
/// that still counts as part of the key, so a tap that lands a little high (in the gap between
/// the word tiles and the keys) presses the key instead of half-pressing the tile above.
private struct KeyButtonStyle: ButtonStyle {
    /// How far above the visible key a tap still counts. Covers the 6 pt gap plus a little extra.
    static let topHitSlop: CGFloat = 10
    /// Which tap to feel: delete has its own; every other bottom-row key feels like space.
    var feedback: KeyFeedback.Kind = .space
    /// The end of the row this key sits at, if any: its touch area reaches the keyboard's edge.
    var reachesEdge: HorizontalEdge? = nil
    /// The gap between keys. Each key's touch area covers half the gap on either side.
    var gap: CGFloat = 6

    func makeBody(configuration: Configuration) -> some View {
        // The keyboard's side margin is the same as the gap between keys.
        let leading = reachesEdge == .leading ? gap : gap / 2
        let trailing = reachesEdge == .trailing ? gap : gap / 2
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .adaptiveGlass(.regular.interactive(), in: .rect(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .keyPressFeedback(isPressed: configuration.isPressed, kind: feedback)
            .padding(.top, Self.topHitSlop)
            .contentShape(KeyHitArea(outset: EdgeInsets(top: 0, leading: leading, bottom: gap, trailing: trailing)))
    }
}

/// Characters on the 123 page, grouped like the system keyboard's symbol pages.
enum KeyboardSymbols {
    struct Group: Identifiable {
        let title: String
        let symbols: [String]
        var id: String { title }
    }

    static let groups: [Group] = [
        Group(title: "Numbers", symbols: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]),
        Group(title: "Punctuation", symbols: [
            ".", ",", "?", "!", "'", "\"", ":", ";", "-", "…", "–", "—", "¿", "¡", "‽", "·",
        ]),
        Group(title: "Common", symbols: [
            "@", "#", "&", "*", "/", "\\", "_", "~", "|", "•", "°", "%", "‰", "№", "†", "‡",
        ]),
        Group(title: "Brackets & Quotes", symbols: [
            "(", ")", "[", "]", "{", "}", "<", ">", "“", "”", "‘", "’", "«", "»", "‹", "›", "„", "`",
        ]),
        Group(title: "Math", symbols: [
            "+", "−", "×", "÷", "=", "≠", "≈", "≤", "≥", "±", "^", "√", "∞", "π", "∑", "∆",
            "µ", "∫", "∂", "∏", "∈", "∩", "∪", "∴", "∵", "∠", "⊥", "∥", "¬", "∀", "∃", "∅",
        ]),
        Group(title: "Fractions & Powers", symbols: [
            "½", "⅓", "⅔", "¼", "¾", "⅕", "⅛", "⅜", "⅝", "⅞",
            "⁰", "¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹", "ⁿ",
            "₀", "₁", "₂", "₃", "₄",
        ]),
        Group(title: "Measurements", symbols: ["°C", "°F", "′", "″", "℃", "℉", "Ω", "Å", "㎝", "㎏", "ℓ", "㎖"]),
        Group(title: "Money", symbols: [
            "$", "€", "£", "¥", "¢", "₩", "₹", "₽", "₿", "₺", "₫", "₱", "₦", "₪", "฿", "₴", "₣", "₡",
        ]),
        Group(title: "Arrows", symbols: [
            "→", "←", "↑", "↓", "↔", "↕", "↗", "↘", "↙", "↖", "⇒", "⇐", "⇔", "↩", "↪", "⟳", "⤴", "⤵",
        ]),
        Group(title: "Shapes", symbols: [
            "●", "○", "■", "□", "▲", "△", "▼", "▽", "◆", "◇", "★", "☆", "♥", "♡", "♦", "♣", "♠", "◉",
        ]),
        Group(title: "Checks & Marks", symbols: ["✓", "✔", "✗", "✘", "☐", "☑", "☒", "※", "⁂", "§", "¶", "©", "®", "™", "℗", "℠"]),
        Group(title: "Everyday", symbols: [
            "☀", "☁", "☂", "☃", "❄", "⚡", "☎", "✉", "✂", "✏", "✈", "⌚", "⌛", "♪", "♫", "☕",
            "⚽", "♻", "☺", "☹", "✌", "☝", "⚠", "⛔",
        ]),
        Group(title: "Accented Letters", symbols: [
            "á", "é", "í", "ó", "ú", "à", "è", "ì", "ò", "ù", "â", "ê", "î", "ô", "û",
            "ä", "ë", "ï", "ö", "ü", "ñ", "ç", "ß", "ø", "å", "æ", "œ",
        ]),
    ]

    /// Punctuation that attaches to the word before it and is followed by a space.
    static let sentencePunctuation: Set<String> = [".", ",", "?", "!", ":", ";", "…"]

    /// What VoiceOver reads for a symbol key, since some symbols are silent or ambiguous.
    static func spokenName(for symbol: String) -> String {
        let names: [String: String] = [
            ".": "Period", ",": "Comma", "?": "Question mark", "!": "Exclamation mark",
            "'": "Apostrophe", "\"": "Quote", ":": "Colon", ";": "Semicolon", "-": "Hyphen",
            "…": "Ellipsis", "–": "En dash", "—": "Em dash", "/": "Slash", "\\": "Backslash",
            "_": "Underscore", "|": "Vertical bar", "•": "Bullet", "−": "Minus", "×": "Times",
            "÷": "Divided by", "^": "Caret", "~": "Tilde", "*": "Asterisk",
            "¿": "Inverted question mark", "¡": "Inverted exclamation mark", "‽": "Interrobang",
            "·": "Middle dot", "‰": "Per mille", "№": "Number sign", "†": "Dagger", "‡": "Double dagger",
            "`": "Backtick", "≈": "Approximately equal", "√": "Square root", "∞": "Infinity",
            "π": "Pi", "∑": "Sum", "∆": "Delta", "µ": "Micro", "∫": "Integral", "′": "Feet",
            "″": "Inches", "※": "Reference mark", "¶": "Paragraph", "§": "Section",
        ]
        return names[symbol] ?? symbol
    }
}

/// A rounded placeholder in Apple Intelligence colors, with a light sweeping across it,
/// shown in a suggestion slot while Prediction Intelligence picks the next words.
private struct SuggestionLoadingShimmer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            // The light crosses the placeholder about once a second.
            let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.1) / 1.1
            Capsule()
                .fill(LinearGradient(colors: AppleIntelligenceText.colors, startPoint: .leading, endPoint: .trailing))
                .opacity(0.35)
                .overlay {
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.8), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: proxy.size.width * 0.5)
                        .offset(x: (phase * 1.5 - 0.5) * proxy.size.width)
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 14)
                .padding(.horizontal, 22)
        }
        .transition(.opacity)
    }
}

#Preview {
    AACKeyboardView(
        state: KeyboardState(bank: .standard, settings: KeyboardSettings()),
        actions: .preview
    )
    .frame(height: 320)
    .background(Color(.systemGray6))
}

#Preview("On-Device AI") {
    let state = KeyboardState(bank: .standard, settings: KeyboardSettings())
    state.showsIntelligenceButton = true
    state.isShowingIntelligence = false
    state.intelligentSuggestions = [IntelligentSuggestion(text: "can i get some cold water please")]
    state.intelligentWords = WordPredictor().suggestions(for: "I want ", in: .standard)
    return AACKeyboardView(state: state, actions: .preview)
        .frame(height: 320)
        .background(Color(.systemGray6))
}

