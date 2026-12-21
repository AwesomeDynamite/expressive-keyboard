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
    /// The category whose words are showing. Kept here rather than in the view so it
    /// survives the view being rebuilt (e.g. the Settings preview inside a Form).
    var selectedCategoryID: AACCategory.ID?
    /// Whether the 123 page (numbers and symbols) is showing in place of the word tiles.
    var isShowingSymbols = false
    /// When the last key press was accepted, for Ignore Repeated Taps. Not shown anywhere,
    /// so changing it doesn't redraw the keyboard.
    @ObservationIgnored var lastAcceptedPress = Date.distantPast

    init(bank: WordBank, settings: KeyboardSettings, hasFullAccess: Bool = true) {
        self.bank = bank
        self.settings = settings
        self.hasFullAccess = hasFullAccess
        // Start with sentence-starter predictions so previews show the bar too.
        self.suggestions = WordPredictor().suggestions(for: "", in: bank)
    }
}

/// Callbacks into whatever hosts the keyboard (the extension's text proxy, or nothing in previews).
struct KeyboardActions {
    var insertWord: (AACWord) -> Void = { _ in }
    var insertSuggestion: (AACWord) -> Void = { _ in }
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
            } else {
                wordGrid
            }
            bottomRow
        }
        .padding(.horizontal, spacing)
        .padding(.bottom, spacing)
        // The suggestion bar's words already sit inside a tall tap area, so the top needs
        // almost no extra padding (the system keyboard's predictions sit right at the top too).
        .padding(.top, showsSuggestionBar ? 3 : spacing)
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

    /// Height of the suggestion bar: tall enough for a pictogram people can make out, and
    /// the standard 44 pt tap target.
    private static let suggestionBarHeight: CGFloat = 44

    /// QuickType-style row of predicted words, styled like the system keyboard: plain centered
    /// words separated by thin dividers, with no button backgrounds. Tapping one inserts it
    /// (or finishes a partly typed word).
    private var suggestionBar: some View {
        HStack(spacing: 0) {
            if state.suggestions.isEmpty {
                // Keeps the bar's height while there's nothing to suggest.
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: Self.suggestionBarHeight)
                    .accessibilityHidden(true)
            }
            ForEach(Array(state.suggestions.enumerated()), id: \.element.id) { index, word in
                if index > 0 {
                    Divider()
                        .frame(height: 28)
                }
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
                    .frame(maxWidth: .infinity, minHeight: Self.suggestionBarHeight)
                    .contentShape(.rect)
                }
                .keyboardKeyStyle(holdDuration: state.settings.holdDuration, cornerRadius: 8, fallback: SuggestionButtonStyle())
                .accessibilityLabel(word.text)
                .accessibilityHint("Suggested word")
                .accessibilityAddTraits(.isKeyboardKey)
                .accessibilityShowsLargeContentViewer { Text(word.text) }
            }
        }
    }

    // MARK: - Category bar

    private var categoryBar: some View {
        ScrollView(.horizontal) {
            AdaptiveGlassContainer(spacing: spacing) {
                HStack(spacing: spacing) {
                    ForEach(categories) { category in
                        categoryChip(
                            category,
                            isSelected: !state.isShowingSymbols && category.id == selectedCategory?.id
                        ) {
                            // Picking a category also leaves the symbols page.
                            state.selectedCategoryID = category.id
                            state.isShowingSymbols = false
                        }
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
        }
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: false, vertical: true)
    }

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
            .adaptiveGlass(
                isSelected ? .regular.tint(.selectedChip).interactive() : .regular.interactive(),
                in: .capsule
            )
        }
        .buttonStyle(KeyboardKeyButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Text("\(category.symbol) \(category.name)")
        }
    }

    // MARK: - Symbols page

    /// A scrolling page of punctuation and symbols, grouped like the system keyboard's symbol pages.
    private var symbolsGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(KeyboardSymbols.groups) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                            .accessibilityAddTraits(.isHeader)
                        AdaptiveGlassContainer(spacing: spacing) {
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 40, maximum: 64), spacing: spacing)],
                                spacing: spacing
                            ) {
                                ForEach(group.symbols, id: \.self) { symbol in
                                    Button(action: guarded { actions.insertSymbol(symbol) }) {
                                        Text(symbol)
                                            .font(.title3)
                                            .frame(maxWidth: .infinity, minHeight: 40)
                                            // Not interactive glass, for the same reason as the word tiles.
                                            .adaptiveGlass(.regular, in: .rect(cornerRadius: 10))
                                            .contentShape(.rect(cornerRadius: 10))
                                    }
                                    .keyboardKeyStyle(holdDuration: state.settings.holdDuration, cornerRadius: 10, fallback: KeyboardKeyButtonStyle())
                                    .accessibilityLabel(KeyboardSymbols.spokenName(for: symbol))
                                    // VoiceOver treats these like typing keys (touch typing works).
                                    .accessibilityAddTraits(.isKeyboardKey)
                                    .accessibilityShowsLargeContentViewer { Text(symbol) }
                                }
                            }
                            .padding(2)
                        }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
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
                if let category = selectedCategory, !category.words.isEmpty {
                    AdaptiveGlassContainer(spacing: spacing) {
                        LazyVGrid(columns: columns, spacing: spacing) {
                            ForEach(category.words) { word in
                                Button(action: guarded { actions.insertWord(word) }) {
                                    WordTile(word: word, settings: state.settings, isInteractive: false)
                                }
                                .keyboardKeyStyle(holdDuration: state.settings.holdDuration, fallback: KeyboardKeyButtonStyle())
                                .accessibilityAddTraits(.isKeyboardKey)
                                .accessibilityShowsLargeContentViewer { Text(word.text) }
                            }
                        }
                        .padding(2)
                    }
                } else {
                    Text("No words yet. Add some in the Expressive Keyboard app.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
            }
            .scrollIndicators(.hidden)
        }
        .id(selectedCategory?.id) // Reset scroll position when switching categories.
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
                    key("globe", label: "Next keyboard", spokenNames: ["Next keyboard", "Globe"], action: actions.nextKeyboard)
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
            .buttonStyle(KeyButtonStyle())
            .accessibilityLabel("Space")
            .accessibilityAddTraits(.isKeyboardKey)
            .accessibilityShowsLargeContentViewer { Text("space") }

            HStack(spacing: spacing) {
                key("text.bubble.fill", label: "Speak sentence", spokenNames: ["Speak sentence", "Speak"], action: actions.speakText)
                // Holding delete keeps deleting, like the system keyboard.
                key("delete.left", label: "Delete word", spokenNames: ["Delete word", "Delete"], feedback: .delete, action: actions.deleteWord)
                    .buttonRepeatBehavior(.enabled)
                key("return", label: "Return", action: actions.returnKey)
                if state.showsDismissKey {
                    key("keyboard.chevron.compact.down", label: "Hide keyboard", spokenNames: ["Hide keyboard", "Hide"], action: actions.dismissKeyboard)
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
        .buttonStyle(KeyButtonStyle())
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
        action: @escaping () -> Void
    ) -> some View {
        // Delete repeats while held on purpose, so it isn't limited by Ignore Repeated Taps.
        Button(action: feedback == .delete ? action : guarded(action)) {
            Image(systemName: systemImage)
                .frame(minWidth: 22, maxWidth: .infinity, minHeight: Self.keyLabelHeight)
        }
        .buttonStyle(KeyButtonStyle(feedback: feedback))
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

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .adaptiveGlass(.regular.interactive(), in: .rect(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .keyPressFeedback(isPressed: configuration.isPressed, kind: feedback)
            .padding(.top, Self.topHitSlop)
            .contentShape(.rect)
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

/// Plain suggestion slot that shows a soft rounded highlight while pressed, like the system QuickType bar.
private struct SuggestionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0))
            )
            .keyPressFeedback(isPressed: configuration.isPressed)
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

