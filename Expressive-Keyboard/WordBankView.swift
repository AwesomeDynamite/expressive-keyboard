//
//  WordBankView.swift
//  Expressive-Keyboard
//
//  Lists Favorites, Phrases, and categories in a sidebar and shows the selected words.
//  NavigationSplitView collapses to one pane on compact iPhone (and the
//  iPhone Duo outer display) and shows both panes on iPad and the Duo inner display.
//  Searching finds words in every category, or offers to add a custom word.
//

import SwiftUI

/// A request to open the word editor from anywhere in the Word Bank.
struct WordEditorRequest: Identifiable {
    var target: WordEditorTarget
    var categoryID: AACCategory.ID?
    var initialText = ""

    var id: String { target.id + (categoryID?.uuidString ?? "") + initialText }
}

/// A request to open the phrase builder.
struct PhraseEditorRequest: Identifiable {
    var target: WordEditorTarget
    var initialText = ""

    var id: String { target.id + initialText }
}

struct WordBankView: View {
    /// Sidebar selections for Recently Added and Recently Deleted, alongside the categories.
    static let recentlyAddedID = UUID(uuidString: "5E771165-0000-4000-8000-000000000003")!
    static let recentlyDeletedID = UUID(uuidString: "5E771165-0000-4000-8000-000000000004")!

    @Environment(WordBankStore.self) private var store

    @State private var selectedCategoryID: AACCategory.ID?
    @State private var categoryEditor: CategoryEditorTarget?
    @State private var categoryPendingDeletion: AACCategory?
    @State private var searchText = ""
    @State private var wordEditor: WordEditorRequest?
    @State private var phraseEditor: PhraseEditorRequest?
    @State private var isShowingMoreWords = false
    /// Shared by the category list and the word screens, so edit mode stays on while
    /// moving between Phrases and categories.
    @State private var isEditing = false
    /// Which column shows when the split view is collapsed to one pane (iPhone).
    /// Navigation is driven by this instead of the list's selection, because a List
    /// drops its selection when entering edit mode and won't open rows while editing.
    @State private var preferredColumn: NavigationSplitViewColumn = .sidebar
    /// Whether the category list is showing beside the words (always, on wide screens).
    /// Starts as `.all` rather than `.automatic`: with `.automatic` the system may hide the list
    /// (e.g. iPad portrait) without this value changing, which would leave no Edit button showing.
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var editMode: Binding<EditMode> {
        Binding(
            get: { isEditing ? .active : .inactive },
            set: { isEditing = $0.isEditing }
        )
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        // The tab view stays a compact tab bar (see ContentView), so this split view's
        // category list is the only sidebar, even on the unfolded iPhone Duo and iPad.
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $preferredColumn) {
            List {
                if isSearching {
                    searchResults
                } else {
                    Section {
                        SidebarRow(
                            isSelected: isShowingSelection && selectedCategoryID == WordBank.favoritesCategoryID,
                            showsChevron: horizontalSizeClass == .compact
                        ) {
                            open(WordBank.favoritesCategoryID)
                        } label: {
                            Label {
                                VStack(alignment: .leading) {
                                    Text("Favorites")
                                    Text(store.bank.favorites.count.counted("favorite"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                CategoryIcon(symbol: "⭐")
                            }
                        }

                        SidebarRow(
                            isSelected: isShowingSelection && selectedCategoryID == WordBank.phrasesCategoryID,
                            showsChevron: horizontalSizeClass == .compact
                        ) {
                            open(WordBank.phrasesCategoryID)
                        } label: {
                            Label {
                                VStack(alignment: .leading) {
                                    Text("Phrases")
                                    Text(store.bank.phrases.count.counted("phrase"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                CategoryIcon(symbol: "🗣️")
                            }
                        }

                        // Only shown when they have something in them.
                        if !store.recentlyAdded.isEmpty {
                            recentRow(
                                "Recently Added",
                                systemImage: "clock",
                                count: store.recentlyAdded.count,
                                id: Self.recentlyAddedID
                            )
                        }
                        if !store.recentlyDeleted.isEmpty {
                            recentRow(
                                "Recently Deleted",
                                systemImage: "trash",
                                count: store.recentlyDeleted.count,
                                id: Self.recentlyDeletedID
                            )
                        }
                    } header: {
                        Text("Main").bold()
                    }

                    Section {
                        ForEach(store.bank.categories) { category in
                            categoryRow(category)
                        }
                        .onMove { store.moveCategories(from: $0, to: $1) }
                        .onDelete { offsets in
                            // Ask first, since deleting a category also removes its words.
                            if let index = offsets.first {
                                categoryPendingDeletion = store.bank.categories[index]
                            }
                        }

                        Button {
                            categoryEditor = .new
                        } label: {
                            Label("New Category", systemImage: "plus.circle.fill")
                        }
                        Button {
                            isShowingMoreWords = true
                        } label: {
                            Label("Download More Words", systemImage: "arrow.down.circle.fill")
                        }
                    } header: {
                        Text("Categories").bold()
                    }
                }
            }
            .onAppear {
                // Open on something useful rather than an empty "Choose a Category" screen.
                if horizontalSizeClass == .regular, selectedCategoryID == nil {
                    selectedCategoryID = store.bank.favorites.isEmpty
                        ? WordBank.phrasesCategoryID
                        : WordBank.favoritesCategoryID
                }
            }
            .navigationTitle("Word Bank")
            // One alert for the whole list. Attached to a row, it often didn't appear (or
            // closed at once) because the row's swipe was closing at the same time.
            .alert(
                Text("Delete “\(categoryPendingDeletion?.name ?? "")”?"),
                isPresented: Binding(
                    get: { categoryPendingDeletion != nil },
                    set: { if !$0 { categoryPendingDeletion = nil } }
                ),
                presenting: categoryPendingDeletion
            ) { category in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    if selectedCategoryID == category.id {
                        selectedCategoryID = nil
                        preferredColumn = .sidebar
                    }
                    withAnimation { store.deleteCategory(category.id) }
                }
            } message: { category in
                Text("This removes \(category.name) and its \(category.words.count.counted("word")). Built-in categories can be brought back from Settings › Reset.")
            }
            .environment(\.editMode, editMode)
            // Hide the tab bar while editing so it doesn't cover the list.
            .toolbar(isEditing ? .hidden : .automatic, for: .tabBar)
            .searchable(text: $searchText, placement: .sidebar, prompt: "Find or add a word")
            .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 340)
            // On the unfolded iPhone Duo the list always stays beside the words, like the
            // iPad's sidebar, so there's no button to hide it.
            .toolbar(removing: .sidebarToggle)
            .toolbar {
                // On iPhone, leave these off once a category is open, or they linger as
                // invisible duplicate buttons (VoiceOver still finds them) over the
                // category's own buttons.
                if isListOnScreen {
                    // Keep the text "Edit" button and the add symbol in separate glass groups
                    // so they don't read as one combined control.
                    ToolbarItem(placement: .primaryAction) {
                        if isEditing {
                            AdaptiveConfirmButton { withAnimation { isEditing = false } }
                        } else {
                            Button("Edit") { withAnimation { isEditing = true } }
                        }
                    }
                    AdaptiveToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) {
                        Button("Add Category", systemImage: "folder.badge.plus") {
                            categoryEditor = .new
                        }
                    }
                }
            }
        } detail: {
            if selectedCategoryID == Self.recentlyAddedID {
                RecentlyAddedView()
            } else if selectedCategoryID == Self.recentlyDeletedID {
                RecentlyDeletedView()
            } else if selectedCategoryID == WordBank.favoritesCategoryID {
                FavoritesDetailView(isEditing: $isEditing, selectedCategoryID: $selectedCategoryID, showsEditButton: detailShowsEditButton)
            } else if selectedCategoryID == WordBank.phrasesCategoryID {
                PhrasesDetailView(isEditing: $isEditing, selectedCategoryID: $selectedCategoryID, showsEditButton: detailShowsEditButton)
            } else if let id = selectedCategoryID, store.category(id) != nil {
                CategoryDetailView(categoryID: id, isEditing: $isEditing, selectedCategoryID: $selectedCategoryID, showsEditButton: detailShowsEditButton)
            } else {
                ContentUnavailableView(
                    "Choose a Category",
                    systemImage: "square.grid.2x2",
                    description: Text("Pick a category to see and edit its words.")
                )
            }
        }
        // Keep the sidebar beside the detail instead of floating over it when there's room.
        .navigationSplitViewStyle(.balanced)
        // And keep it showing, even if something tries to hide it.
        .onChange(of: columnVisibility) { _, visibility in
            if horizontalSizeClass == .regular, visibility != .all { columnVisibility = .all }
        }
        .sheet(item: $categoryEditor) { target in
            CategoryEditorView(target: target) { newID in
                open(newID)
            }
        }
        .sheet(item: $wordEditor) { request in
            WordEditorView(
                target: request.target,
                categoryID: request.categoryID,
                initialText: request.initialText
            )
        }
        .sheet(item: $phraseEditor) { request in
            PhraseEditorView(target: request.target, initialText: request.initialText)
        }
        .sheet(isPresented: $isShowingMoreWords) {
            NavigationStack {
                MoreWordsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            AdaptiveConfirmButton { isShowingMoreWords = false }
                        }
                    }
            }
        }
    }

    /// The words screen gets its own Edit/Done button unless the category list is showing
    /// beside it (unfolded iPhone Duo, iPad), whose Edit/Done already covers both.
    /// (The list can't be hidden there, but if the system ever hides it, the button comes back.)
    private var detailShowsEditButton: Bool {
        horizontalSizeClass == .compact || columnVisibility == .detailOnly
    }

    /// Whether the category list is showing: always beside the words on wide screens; on
    /// iPhone only until a category is opened on top of it.
    private var isListOnScreen: Bool {
        horizontalSizeClass == .regular || preferredColumn == .sidebar
    }

    /// Highlight the open category only when the list and the words show side by side.
    private var isShowingSelection: Bool {
        horizontalSizeClass == .regular
    }

    /// Shows a category's (or Phrases') words, pushing them on iPhone.
    private func open(_ id: AACCategory.ID) {
        selectedCategoryID = id
        preferredColumn = .detail
    }

    /// A sidebar row for Recently Added or Recently Deleted.
    private func recentRow(_ title: LocalizedStringKey, systemImage: String, count: Int, id: UUID) -> some View {
        SidebarRow(
            isSelected: isShowingSelection && selectedCategoryID == id,
            showsChevron: horizontalSizeClass == .compact
        ) {
            open(id)
        } label: {
            Label {
                VStack(alignment: .leading) {
                    Text(title)
                    Text(count.counted("item"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                SymbolIcon(systemName: systemImage)
            }
        }
    }

    private func categoryRow(_ category: AACCategory) -> some View {
        SidebarRow(
            isSelected: isShowingSelection && selectedCategoryID == category.id,
            showsChevron: horizontalSizeClass == .compact
        ) {
            open(category.id)
        } label: {
            CategoryRow(category: category)
        }
        .contextMenu {
            Button("Edit Category", systemImage: "pencil") {
                categoryEditor = .edit(category.id)
            }
            Button("Delete Category", systemImage: "trash", role: .destructive) {
                categoryPendingDeletion = category
            }
        }
        .swipeActions(edge: .trailing) {
            // Red, but not `role: .destructive`: in a List that role slides the row away
            // at once, as if it were already gone, before the question below is answered.
            Button("Delete", systemImage: "trash") {
                categoryPendingDeletion = category
            }
            .tint(.red)
            Button("Edit", systemImage: "pencil") {
                categoryEditor = .edit(category.id)
            }
            .tint(.blue)
        }
    }

    // MARK: - Search

    @ViewBuilder
    private var searchResults: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = store.search(query)

        Section {
            Button {
                let preferred = store.category(selectedCategoryID ?? UUID()) == nil ? nil : selectedCategoryID
                wordEditor = WordEditorRequest(target: .new, categoryID: preferred, initialText: query)
            } label: {
                Label("Add “\(query)” as a New Word", systemImage: "plus.circle.fill")
            }
            Button {
                phraseEditor = PhraseEditorRequest(target: .new, initialText: query)
            } label: {
                Label("Save “\(query)” as a Phrase", systemImage: "text.bubble.fill")
            }
        } footer: {
            if results.isEmpty {
                Text("“\(query)” isn't in your word bank yet. Add it as your own word.")
            }
        }

        if !results.isEmpty {
            Section("In Your Word Bank") {
                ForEach(results, id: \.word.id) { result in
                    SearchResultRow(word: result.word, category: result.category) {
                        wordEditor = WordEditorRequest(target: .edit(result.word.id), categoryID: result.category.id)
                    }
                }
            }
        }
    }
}

struct SearchResultRow: View {
    let word: AACWord
    let category: AACCategory
    let onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) {
            Label {
                VStack(alignment: .leading) {
                    Text(word.text)
                    Text(category.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                PictogramView(word: word, size: 28)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit this word")
        .accessibilityIdentifier("searchResult-\(word.text)")
    }
}

/// A sidebar row that opens its category with a plain tap, even in edit mode.
struct SidebarRow<Content: View>: View {
    let isSelected: Bool
    let showsChevron: Bool
    let action: () -> Void
    @ViewBuilder let label: Content

    var body: some View {
        Button(action: action) {
            HStack {
                label
                Spacer(minLength: 0)
                if showsChevron {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // A rounded highlight for the open item, rather than a square block.
        .listRowBackground(
            isSelected
                ? RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.systemFill))
                    .padding(.vertical, 1)
                : nil
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct CategoryRow: View {
    let category: AACCategory

    var body: some View {
        Label {
            VStack(alignment: .leading) {
                Text(category.name)
                Text(category.words.count.counted("word"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            CategoryIcon(symbol: category.symbol)
        }
    }
}

/// A category's emoji, sized for a sidebar row. Categories use emoji rather than
/// pictograms so they're easy to tell apart from the words inside them.
struct CategoryIcon: View {
    let symbol: String
    /// A square that grows with the person's text size, so every emoji gets the same room.
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 32

    var body: some View {
        Text(symbol)
            .font(.title2)
            .lineLimit(1)
            // Wide emoji shrink to fit rather than being cut off or replaced with "…".
            .minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// An SF Symbol in the same square as a category's emoji, so the rows line up.
struct SymbolIcon: View {
    let systemName: String
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 32
    /// About the size the emoji appear at. A fixed point size (scaled with the text size),
    /// because the iPad and iPhone Duo sidebar draws symbols in a Label's icon much larger.
    @ScaledMetric(relativeTo: .title3) private var symbolSize: CGFloat = 19
    /// Raised on a selected sidebar row. From iOS 27 that row is blue, where a blue symbol
    /// would disappear, so the symbol turns white. iOS 26 highlights it in light gray, where
    /// white is hard to see, so there it keeps its color.
    @Environment(\.backgroundProminence) private var backgroundProminence

    private var turnsWhite: Bool {
        guard backgroundProminence == .increased else { return false }
        if #available(iOS 27, *) { return true }
        return false
    }

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: symbolSize, weight: .medium))
            .imageScale(.medium)
            .foregroundStyle(turnsWhite ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Shared word grid

/// An adaptive grid of word tiles used by category and phrases detail views.
private struct WordGrid<MenuContent: View>: View {
    let words: [AACWord]
    /// Phrases: tiles the same width as words, growing taller (a whole row at a time) when
    /// a phrase needs more lines, instead of shrinking its text.
    var growsToFitText = false
    /// When set, the grid is in selection mode and checkmarks show which words are selected.
    var selectedIDs: Set<AACWord.ID>? = nil
    /// What tapping a tile does, for VoiceOver.
    var tapHint: LocalizedStringKey = "Edit"
    /// Set to let the tiles be dragged into a new order while editing (they jiggle, like
    /// apps on the Home Screen). Takes the same offsets as `Array.move(fromOffsets:toOffset:)`.
    var onMove: ((IndexSet, Int) -> Void)? = nil
    let onTap: (AACWord) -> Void
    @ViewBuilder let menu: (AACWord) -> MenuContent

    @Environment(WordBankStore.self) private var store
    /// The tile being dragged to a new place.
    @State private var draggingID: AACWord.ID?
    /// The order shown while a tile is dragged. Tiles move around in this copy as the drag
    /// passes over them, and the word bank is saved once, when the tile is let go. (Saving on
    /// every step wrote the whole word bank to disk each time and froze the app.)
    @State private var dragOrder: [AACWord]?
    /// Where the finger is and where each tile is, updated many times a second. Kept out of
    /// SwiftUI's state so they don't redraw the whole grid; only the lifted copy reads them.
    @State private var drag = TileDrag()
    private let spacing: CGFloat = 10

    /// The tiles in the order shown: the drag's order while dragging.
    private var shownWords: [AACWord] { dragOrder ?? words }

    private var isRearranging: Bool { selectedIDs != nil && onMove != nil }

    var body: some View {
        GeometryReader { proxy in
            // On iPhone Duo, keep an even column count when folded so tiles don't straddle the fold.
            let isFolded = proxy.crossesDisplayDivision
            let count = GridMetrics.columnCount(
                for: proxy.size.width - 32,
                minTileWidth: store.settings.tileSize.minWidth + 8,
                spacing: spacing,
                preferEven: isFolded
            )
            let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)

            ScrollView {
                Group {
                    if isRearranging {
                        // Each tile gets its own glass while rearranging. In a shared
                        // container the grid draws the glass, so a jiggling or dragged tile
                        // would leave its glass behind and move only its border and label.
                        grid(count: count, columns: columns)
                            .onChange(of: count, initial: true) { drag.columns = count }
                    } else {
                        AdaptiveGlassContainer(spacing: spacing) {
                            grid(count: count, columns: columns)
                        }
                    }
                }
                .padding()

                ColorLegend()
                    .padding([.horizontal, .bottom])
            }
            .contentMargins(.bottom, selectedIDs == nil ? 0 : 60, for: .scrollContent)
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
                drag.scrollGeometry = geometry
            }
            // While a tile is held the page doesn't follow the finger; it scrolls by itself
            // near the top and bottom edges instead (see autoScroll).
            .scrollDisabled(draggingID != nil)
            // One touch-and-hold for the whole grid rather than one per tile: a tile's own
            // gesture was cancelled when the tile moved or scrolled away mid-drag, which
            // dropped it while the finger was still down.
            .gesture(HoldToDrag(
                isEnabled: isRearranging,
                drag: drag,
                onBegan: { location in
                    guard let word = shownWords.first(where: { drag.frames[$0.id]?.contains(location) == true })
                    else { return }
                    startDrag(word, at: location, columns: drag.columns)
                    moveDrag(to: location)
                },
                onChanged: moveDrag(to:),
                onEnded: finishDrag
            ))
            .coordinateSpace(.named(TileDrag.space))
            // The lifted tile, following the finger above everything else.
            .overlay(alignment: .topLeading) {
                if let id = draggingID, let word = shownWords.first(where: { $0.id == id }) {
                    LiftedTile(word: word, growsToFitText: growsToFitText, drag: drag)
                }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: draggingID) { _, new in new != nil }
            .task(id: draggingID) {
                guard draggingID != nil else { return }
                await autoScroll()
            }
            .onChange(of: isRearranging) { finishDrag() }
        }
    }

    // MARK: Dragging

    private func startDrag(_ word: AACWord, at location: CGPoint, columns: Int) {
        guard draggingID == nil, let frame = drag.frames[word.id] else { return }
        drag.finger = location
        drag.grabOffset = CGSize(width: location.x - frame.minX, height: location.y - frame.minY)
        drag.liftedSize = frame.size
        drag.captureSlots(for: words, columns: columns, spacing: spacing)
        withAnimation(.snappy) {
            dragOrder = words
            draggingID = word.id
        }
    }

    private func moveDrag(to location: CGPoint) {
        guard draggingID != nil else { return }
        drag.finger = location
        reorderUnderFinger()
    }

    /// Moves the held tile into the slot under the finger, so the others make room. Slots are
    /// the grid's fixed places, not the tiles in them: going by the tiles (which move as the
    /// order changes) swapped the held tile back and forth with its neighbor.
    private func reorderUnderFinger() {
        guard let id = draggingID, var order = dragOrder,
              let target = drag.slot(at: drag.finger, count: order.count),
              let from = order.firstIndex(where: { $0.id == id }),
              target != from else { return }
        withAnimation(.snappy) {
            order.move(fromOffsets: IndexSet(integer: from), toOffset: target > from ? target + 1 : target)
            dragOrder = order
        }
    }

    /// Saves where the held tile ended up (one move from its old place) and ends the drag.
    private func finishDrag() {
        guard let id = draggingID else { return }
        let order = dragOrder
        drag.droppedAt = .now
        // Same update as clearing the drag order, so the tiles don't flash back.
        withAnimation(.snappy) {
            if let order, let onMove,
               let from = words.firstIndex(where: { $0.id == id }),
               let to = order.firstIndex(where: { $0.id == id }),
               from != to {
                onMove(IndexSet(integer: from), to > from ? to + 1 : to)
            }
            draggingID = nil
            dragOrder = nil
        }
    }

    /// While a tile is held near the top or bottom of the page, scrolls that way, faster
    /// the closer it gets to the edge.
    private func autoScroll() async {
        let edge: CGFloat = 90
        // The highest and lowest the finger has been since the tile was picked up. The page
        // only scrolls down once the finger has come down a little from its highest point,
        // and up once it has gone up from its lowest, so picking up a tile near an edge, or
        // carrying it up past the bottom edge, doesn't scroll the wrong way.
        var highest = drag.fingerInScrollView
        var lowest = drag.fingerInScrollView
        while draggingID != nil, !Task.isCancelled {
            highest = min(highest, drag.fingerInScrollView)
            lowest = max(lowest, drag.fingerInScrollView)
            if let scrollView = drag.scrollView {
                // Measured in the scroll view's own frame, inside the bars it runs under.
                let insets = scrollView.adjustedContentInset
                let top = insets.top
                let bottom = scrollView.bounds.height - insets.bottom
                let y = drag.fingerInScrollView
                var step: CGFloat = 0
                if y < top + edge, y < lowest - 24 {
                    step = -14 * min(1, (top + edge - y) / edge)
                } else if y > bottom - edge, y > highest + 24 {
                    step = 14 * min(1, (y - (bottom - edge)) / edge)
                }
                let minOffset = -insets.top
                let maxOffset = max(scrollView.contentSize.height + insets.bottom - scrollView.bounds.height, minOffset)
                let current = scrollView.contentOffset.y
                let target = min(max(current + step, minOffset), maxOffset)
                if step != 0, target != current {
                    // Set directly: SwiftUI's scroll position is ignored while scrolling is
                    // turned off for the drag, but UIKit's offset still moves the page.
                    scrollView.contentOffset.y = target
                    // Tiles slide under the finger as the page moves.
                    reorderUnderFinger()
                }
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    @ViewBuilder
    private func grid(count: Int, columns: [GridItem]) -> some View {
        if growsToFitText {
            // A Grid (not lazy) so every tile in a row takes the row's height,
            // set by its longest phrase.
            Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
                ForEach(rows(of: count), id: \.first?.id) { row in
                    GridRow {
                        ForEach(row) { word in
                            tile(word)
                        }
                        // Keep the last row's tiles the same width as the others.
                        ForEach(row.count..<count, id: \.self) { _ in
                            Color.clear
                                .gridCellUnsizedAxes(.vertical)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        } else {
            LazyVGrid(columns: columns, spacing: spacing) {
                ForEach(shownWords) { word in
                    tile(word)
                }
            }
        }
    }

    /// The words split into rows of `count`.
    private func rows(of count: Int) -> [[AACWord]] {
        let words = shownWords
        return stride(from: 0, to: words.count, by: max(count, 1)).map {
            Array(words[$0..<min($0 + max(count, 1), words.count)])
        }
    }

    private func tile(_ word: AACWord) -> some View {
        Button {
            // Letting go of a dragged tile isn't a tap.
            // Lifting the finger after a drag also counts as a tap on the tile; ignore it.
            guard draggingID == nil, !drag.justDropped else { return }
            onTap(word)
        } label: {
            WordTile(
                word: word,
                settings: store.settings,
                isSelected: selectedIDs.map { $0.contains(word.id) },
                announcesKind: true,
                isFavorite: store.isFavorite(word.id),
                growsToFitText: growsToFitText,
                usesGlass: !isRearranging
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(selectedIDs == nil ? tapHint : "Select")
        .accessibilityAddTraits(selectedIDs?.contains(word.id) == true ? .isSelected : [])
        .modifier(WordTileMenu(isEnabled: selectedIDs == nil, word: word, growsToFitText: growsToFitText) {
            menu(word)
        })
        .modifier(RearrangeableTile(
            isActive: isRearranging,
            word: word,
            words: shownWords,
            isDragging: draggingID == word.id,
            drag: drag,
            onMove: onMove ?? { _, _ in }
        ))
        // When a tile is removed (recovered, deleted), the glass fades out with it instead
        // of the default morph into the tile beside it, which smeared into a blob and left
        // the colored border behind as an empty outline.
        .glassEffectTransition(.materialize)
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }
}

/// The finger and tile positions during a drag, in the grid's visible area. They change
/// many times a second, so only `finger` is observed (by `LiftedTile`, the one view that
/// needs to redraw for it); the rest is ignored by observation so the grid doesn't redraw.
@Observable
private final class TileDrag {
    static let space = "wordGrid"

    /// Where the finger is.
    var finger: CGPoint = .zero
    /// Where the finger touched the tile, from its top-left corner, so the tile doesn't jump.
    @ObservationIgnored var grabOffset: CGSize = .zero
    @ObservationIgnored var liftedSize: CGSize = .zero
    /// Each tile on screen and where it is right now.
    @ObservationIgnored var frames: [AACWord.ID: CGRect] = [:]
    @ObservationIgnored var scrollGeometry: ScrollGeometry?
    /// The page's scroll view, found when the hold starts, for scrolling near the edges.
    @ObservationIgnored weak var scrollView: UIScrollView?
    /// How far down the scroll view's frame the finger is (stays put while the page scrolls).
    @ObservationIgnored var fingerInScrollView: CGFloat = 0

    @ObservationIgnored var columns = 1
    /// When the last drag ended, so the tap that comes with lifting the finger is ignored.
    @ObservationIgnored var droppedAt = Date.distantPast

    var justDropped: Bool { Date.now.timeIntervalSince(droppedAt) < 0.3 }
    /// The grid's places at the start of the drag, in the page's coordinates (so scrolling
    /// doesn't move them): each tile's frame when every tile is on screen (Phrases, whose rows
    /// can differ in height), or else the first place and the step between places (a lazy
    /// grid of same-size word tiles, where tiles off screen aren't built).
    @ObservationIgnored private var slotFrames: [CGRect]?
    @ObservationIgnored private var slotOrigin: CGPoint = .zero
    @ObservationIgnored private var slotStep: CGSize = .zero

    /// How far the page has scrolled. Only differences matter (slots are captured and looked
    /// up with the same offset), so either source works as long as one is used throughout.
    private var scrollOffset: CGFloat {
        scrollView?.contentOffset.y ?? scrollGeometry?.contentOffset.y ?? 0
    }

    func captureSlots(for words: [AACWord], columns: Int, spacing: CGFloat) {
        let offset = scrollOffset
        let known = words.enumerated().compactMap { index, word in
            frames[word.id].map { (index, $0.offsetBy(dx: 0, dy: offset)) }
        }
        if known.count == words.count {
            slotFrames = known.map(\.1)
        } else if let (index, frame) = known.first {
            slotFrames = nil
            let columns = max(columns, 1)
            let row = index / columns, column = index % columns
            // The distance from one place to the next, measured between tiles on screen
            // (centers, so a tile that's pressed or animating doesn't skew it). Going by one
            // tile's size plus the spacing was a point off, which over a long auto-scroll
            // added up to dropping the tile a whole row away from the finger.
            var step = CGSize(width: frame.width + spacing, height: frame.height + spacing)
            if let (otherIndex, other) = known.last(where: { $0.0 / columns != row }) {
                step.height = (other.midY - frame.midY) / CGFloat(otherIndex / columns - row)
            }
            if let (otherIndex, other) = known.first(where: { $0.0 / columns == row && $0.0 != index }) {
                step.width = (other.midX - frame.midX) / CGFloat(otherIndex % columns - column)
            }
            slotStep = step
            // Each place's area runs halfway into the gaps around it, so there's no dead
            // space between tiles.
            slotOrigin = CGPoint(
                x: frame.midX - (CGFloat(column) + 0.5) * step.width,
                y: frame.midY - (CGFloat(row) + 0.5) * step.height
            )
        }
        self.columns = max(columns, 1)
    }

    /// The index of the place under a point in the visible area, if any.
    func slot(at point: CGPoint, count: Int) -> Int? {
        let point = CGPoint(x: point.x, y: point.y + scrollOffset)
        if let slotFrames {
            return slotFrames.firstIndex { $0.contains(point) }
        }
        guard slotStep.width > 0, slotStep.height > 0 else { return nil }
        let column = Int(((point.x - slotOrigin.x) / slotStep.width).rounded(.down))
        let row = Int(((point.y - slotOrigin.y) / slotStep.height).rounded(.down))
        guard (0..<columns).contains(column), row >= 0 else { return nil }
        return min(row * columns + column, count - 1)
    }
}

/// The copy of the held tile under the finger: a little bigger, with a shadow, like a lifted
/// app icon on the Home Screen.
private struct LiftedTile: View {
    let word: AACWord
    let growsToFitText: Bool
    let drag: TileDrag
    @Environment(WordBankStore.self) private var store

    var body: some View {
        WordTile(
            word: word,
            settings: store.settings,
            isFavorite: store.isFavorite(word.id),
            growsToFitText: growsToFitText,
            usesGlass: false
        )
        .frame(width: drag.liftedSize.width, height: drag.liftedSize.height)
        .scaleEffect(1.08)
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        .offset(
            x: drag.finger.x - drag.grabOffset.width,
            y: drag.finger.y - drag.grabOffset.height
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.scale(scale: 0.95).combined(with: .opacity))
    }
}

/// The touch-and-hold menu for a word tile, left off while picking words in edit mode.
private struct WordTileMenu<MenuContent: View>: ViewModifier {
    let isEnabled: Bool
    let word: AACWord
    var growsToFitText = false
    @ViewBuilder let menu: () -> MenuContent

    @Environment(WordBankStore.self) private var store
    /// The tile's size in the grid, so the lifted copy matches it exactly.
    @State private var tileSize: CGSize = .zero

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .onGeometryChange(for: CGSize.self) { $0.size } action: { tileSize = $0 }
                // Round the lifted copy the same as the tile. (It has to come before
                // .contextMenu to take effect.)
                .contentShape(.contextMenuPreview, .rect(cornerRadius: WordTile.cornerRadius))
                .contextMenu {
                    menu()
                } preview: {
                    // The tiles' glass is shared by the whole grid, so the system can't lift
                    // a tile out of it for the menu (it stayed greyed out in place with a
                    // ring around it). Show a same-size copy of the tile on its own instead,
                    // which lifts above the dimmed screen like any other preview.
                    WordTile(
                        word: word,
                        settings: store.settings,
                        isFavorite: store.isFavorite(word.id),
                        growsToFitText: growsToFitText
                    )
                        .frame(width: tileSize.width, height: tileSize.height)
                        .background(Color(.secondarySystemBackground))
                }
        } else {
            content
        }
    }
}

/// While editing: the tile jiggles, can be held and dragged to a new place, and (for
/// VoiceOver and Switch Control) has Move Earlier / Move Later actions. The drag is our own
/// gesture, not the system's drag and drop: that froze the app the first time, and it
/// sometimes started a second drag on whichever tile slid into place, moving the wrong one.
private struct RearrangeableTile: ViewModifier {
    let isActive: Bool
    let word: AACWord
    let words: [AACWord]
    let isDragging: Bool
    let drag: TileDrag
    /// Saves a move right away (Move Earlier / Move Later).
    let onMove: (IndexSet, Int) -> Void

    func body(content: Content) -> some View {
        if isActive {
            content
                // Where the tile is, for finding the tile under the finger.
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(TileDrag.space)) } action: { frame in
                    drag.frames[word.id] = frame
                }
                .onDisappear { drag.frames[word.id] = nil }
                // The tile's place while it's held: an empty slot, like the Home Screen.
                .opacity(isDragging ? 0 : 1)
                .background {
                    if isDragging {
                        RoundedRectangle(cornerRadius: WordTile.cornerRadius, style: .continuous)
                            .fill(.quaternary)
                    }
                }
                .modifier(Jiggle(seed: word.id, isPaused: isDragging))
                .accessibilityAction(named: "Move Earlier") { move(by: -1) }
                .accessibilityAction(named: "Move Later") { move(by: 1) }
        } else {
            content
        }
    }

    private func move(by step: Int) {
        guard let index = words.firstIndex(where: { $0.id == word.id }) else { return }
        let target = index + step
        guard words.indices.contains(target) else { return }
        withAnimation(.snappy) {
            onMove(IndexSet(integer: index), step > 0 ? target + 1 : target)
        }
    }
}

/// Touch and hold a tile briefly, then drag it. A quick tap still selects, and moving the
/// finger before the hold registers scrolls the page as usual.
private struct HoldToDrag: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let drag: TileDrag
    let onBegan: (CGPoint) -> Void
    let onChanged: (CGPoint) -> Void
    let onEnded: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.3
        recognizer.delegate = context.coordinator
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    /// Lets the hold run alongside the tile's own tap, which would otherwise win.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            // Never alongside the page's scrolling, so a swipe still scrolls and a held
            // tile doesn't drag the page with it.
            !(other is UIPanGestureRecognizer)
        }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let location = context.converter.location(in: .named(TileDrag.space))
        if recognizer.state == .began {
            drag.scrollView = Self.scrollView(under: recognizer)
        }
        if let scrollView = drag.scrollView {
            drag.fingerInScrollView = recognizer.location(in: scrollView).y - scrollView.contentOffset.y
        }
        switch recognizer.state {
        case .began: onBegan(location)
        case .changed: onChanged(location)
        case .ended, .cancelled, .failed: onEnded()
        default: break
        }
    }

    /// The scroll view holding the touched tile.
    private static func scrollView(under recognizer: UIGestureRecognizer) -> UIScrollView? {
        guard let window = recognizer.view?.window else { return nil }
        var view = window.hitTest(recognizer.location(in: window), with: nil)
        while let current = view {
            if let scrollView = current as? UIScrollView { return scrollView }
            view = current.superview
        }
        return nil
    }
}

/// A gentle wobble, like apps on the Home Screen while rearranging. It's a smooth sine
/// sway worked out every frame (no back-and-forth animation that stops at each end), and it
/// eases in when editing starts instead of snapping. Each tile gets its own tilt, speed, and
/// starting point from its ID, so they never move in step. Off with Reduce Motion.
private struct Jiggle: ViewModifier {
    let seed: UUID
    var isPaused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When this tile started jiggling, for the ease-in.
    @State private var start = Date()

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            let bytes = seed.uuid
            // Fractions from 0 to 1, from different bytes of the ID.
            let a = Double(bytes.0) / 255
            let b = Double(bytes.5) / 255
            let c = Double(bytes.10) / 255
            let degrees = 1.1 + a * 0.5           // 1.1° to 1.6° each way
            let period = 0.26 + b * 0.06          // one full sway in 0.26 s to 0.32 s
            let offset = c * 2 * .pi              // where in the sway it starts

            TimelineView(.animation(paused: isPaused)) { context in
                let elapsed = context.date.timeIntervalSince(start)
                // Grows from still to full over a quarter second.
                let ramp = isPaused ? 0 : min(1, elapsed / 0.25)
                let angle = sin(elapsed * 2 * .pi / period + offset)
                content
                    .rotationEffect(.degrees(angle * degrees * ramp))
            }
            .onAppear { start = .now }
            // After being dragged, ease back in instead of jumping to mid-sway.
            .onChange(of: isPaused) { start = .now }
        }
    }
}

// MARK: - Category detail

struct CategoryDetailView: View {
    let categoryID: AACCategory.ID
    @Binding var isEditing: Bool
    /// The Word Bank's current category, so the switcher bar can jump to another one while editing.
    @Binding var selectedCategoryID: AACCategory.ID?

    /// False while the category list sits beside this view; its Edit/Done controls edit mode then.
    var showsEditButton = true

    @Environment(WordBankStore.self) private var store
    @State private var wordEditor: WordEditorTarget?
    @State private var phraseEditor: PhraseEditorRequest?
    /// Words picked while editing, to move or delete together.
    @State private var selection: Set<AACWord.ID> = []
    /// Words waiting to move into a category that's being created.
    @State private var wordsForNewCategory: Set<AACWord.ID> = []
    @State private var isCreatingCategoryForMove = false
    @State private var isConfirmingDelete = false

    var body: some View {
        if let category = store.category(categoryID) {
            Group {
                if category.words.isEmpty {
                    ContentUnavailableView {
                        Label("No Words Yet", systemImage: "text.badge.plus")
                    } description: {
                        Text("Add words people use often in this category.")
                    } actions: {
                        Button("Add Word", systemImage: "plus") { wordEditor = .new }
                            .adaptiveGlassButtonStyle(prominent: true)
                    }
                } else {
                    WordGrid(
                        words: category.words,
                        selectedIDs: isEditing ? selection : nil,
                        onMove: { store.moveWords(in: category.id, from: $0, to: $1) }
                    ) { word in
                        if isEditing {
                            selection.formSymmetricDifference([word.id])
                        } else {
                            wordEditor = .edit(word.id)
                        }
                    } menu: { word in
                        wordMenu(word, in: category)
                    }
                }
            }
            .navigationTitle(selectionTitle(for: category))
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                if isEditing {
                    CategorySwitcherBar(selectedCategoryID: $selectedCategoryID)
                }
            }
            .toolbar {
                if isEditing {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Add Word", systemImage: "plus") {
                            wordEditor = .new
                        }
                    }
                    if showsEditButton {
                        AdaptiveToolbarSpacer(.fixed, placement: .primaryAction)
                        ToolbarItem(placement: .primaryAction) {
                            AdaptiveConfirmButton { finishEditing() }
                        }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        selectAllButton(ids: Set(category.words.map(\.id)), selection: $selection)
                    }
                    AdaptiveToolbarSpacer(.flexible, placement: .bottomBar)
                    ToolbarItem(placement: .bottomBar) {
                        moveMenu(for: selection, from: category) {
                            Label("Move To", systemImage: "folder")
                        }
                        .disabled(selection.isEmpty)
                    }
                    AdaptiveToolbarSpacer(.fixed, placement: .bottomBar)
                    ToolbarItem(placement: .bottomBar) {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            isConfirmingDelete = true
                        }
                        .disabled(selection.isEmpty)
                        // Attached to the button so it points at it on iPad and iPhone Duo.
                        .confirmationDialog(
                            Text("Delete \(selection.count.counted("word"))?"),
                            isPresented: $isConfirmingDelete,
                            titleVisibility: .visible
                        ) {
                            Button("Delete", role: .destructive) {
                                store.deleteWords(selection, from: category.id)
                                selection = []
                            }
                        }
                    }
                } else {
                    if showsEditButton {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Edit") { withAnimation { isEditing = true } }
                        }
                        AdaptiveToolbarSpacer(.fixed, placement: .primaryAction)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Add Word", systemImage: "plus") {
                            wordEditor = .new
                        }
                    }
                }
            }
            // Hide the tab bar while editing so the Move and Delete buttons aren't stuck behind it.
            .toolbar(isEditing ? .hidden : .automatic, for: .tabBar)
            // A selection only makes sense within one category.
            .onChange(of: categoryID) { selection = [] }
            .onChange(of: isEditing) { selection = [] }
            .sheet(isPresented: $isCreatingCategoryForMove) {
                CategoryEditorView(target: .new) { newID in
                    store.moveWords(wordsForNewCategory, from: categoryID, to: newID)
                    wordsForNewCategory = []
                }
            }
            .sheet(item: $wordEditor) { target in
                WordEditorView(target: target, categoryID: categoryID)
            }
            .sheet(item: $phraseEditor) { request in
                PhraseEditorView(target: request.target, initialText: request.initialText)
            }
        }
    }

    @ViewBuilder
    private func wordMenu(_ word: AACWord, in category: AACCategory) -> some View {
        Button("Start a Phrase", systemImage: "text.bubble") {
            let text = word.text.prefix(1).uppercased() + word.text.dropFirst()
            phraseEditor = PhraseEditorRequest(target: .new, initialText: text)
        }
        Button("Edit", systemImage: "pencil") {
            wordEditor = .edit(word.id)
        }
        FavoriteMenuButton(wordID: word.id)
        moveMenu(for: [word.id], from: category) {
            Label("Move To", systemImage: "folder")
        }
        Button("Delete", systemImage: "trash", role: .destructive) {
            withAnimation(.snappy) { store.deleteWord(word.id, from: category.id) }
        }
    }

    private func selectionTitle(for category: AACCategory) -> String {
        guard isEditing, !selection.isEmpty else { return category.name }
        return "\(selection.count) Selected"
    }

    private func finishEditing() {
        withAnimation { isEditing = false }
    }

    /// Lists the other categories to move words into, plus an option to make a new one.
    private func moveMenu<Label: View>(
        for wordIDs: Set<AACWord.ID>,
        from category: AACCategory,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Menu {
            Button("New Category…", systemImage: "folder.badge.plus") {
                wordsForNewCategory = wordIDs
                isCreatingCategoryForMove = true
                selection = []
            }
            Divider()
            ForEach(store.bank.categories.filter { $0.id != category.id }) { other in
                Button("\(other.symbol) \(other.name)") {
                    store.moveWords(wordIDs, from: category.id, to: other.id)
                    selection = []
                }
            }
        } label: {
            label()
        }
    }
}

/// Toggles between selecting every item and none.
@MainActor
private func selectAllButton(ids: Set<AACWord.ID>, selection: Binding<Set<AACWord.ID>>) -> some View {
    let allSelected = !ids.isEmpty && selection.wrappedValue == ids
    return Button(allSelected ? "Deselect All" : "Select All") {
        selection.wrappedValue = allSelected ? [] : ids
    }
    .disabled(ids.isEmpty)
}

/// A row of chips for jumping between Favorites, Phrases, and each category without leaving edit mode.
private struct CategorySwitcherBar: View {
    @Binding var selectedCategoryID: AACCategory.ID?

    @Environment(WordBankStore.self) private var store

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                AdaptiveGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        chip(id: WordBank.favoritesCategoryID, title: "Favorites", symbol: "⭐")
                        chip(id: WordBank.phrasesCategoryID, title: "Phrases", symbol: "🗣️")
                        ForEach(store.bank.categories) { category in
                            chip(id: category.id, title: category.name, symbol: category.symbol)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                }
            }
            .scrollIndicators(.hidden)
            // Keep the current category's chip in view. `.task` runs after the first layout,
            // which `onAppear` can beat, leaving the row scrolled to the start.
            .task {
                if let selectedCategoryID {
                    proxy.scrollTo(selectedCategoryID, anchor: .center)
                }
            }
            .onChange(of: selectedCategoryID) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func chip(id: AACCategory.ID, title: String, symbol: String) -> some View {
        let isSelected = id == selectedCategoryID
        return Button {
            selectedCategoryID = id
        } label: {
            HStack(spacing: 6) {
                Text(symbol)
                    // Never truncated; the chip grows to fit it.
                    .fixedSize()
                    .accessibilityHidden(true)
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.leading, 7)
            .padding(.trailing, 12)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .adaptiveGlass(
                isSelected ? .regular.tint(.selectedChip).interactive() : .regular.interactive(),
                in: .capsule
            )
        }
        .buttonStyle(.plain)
        .id(id)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Favorites

/// Adds a word or phrase to Favorites, or removes it.
private struct FavoriteMenuButton: View {
    let wordID: AACWord.ID
    @Environment(WordBankStore.self) private var store

    var body: some View {
        if store.isFavorite(wordID) {
            Button("Remove from Favorites", systemImage: "star.slash") {
                store.setFavorite(wordID, false)
            }
        } else {
            Button("Add to Favorites", systemImage: "star") {
                store.setFavorite(wordID, true)
            }
        }
    }
}

struct FavoritesDetailView: View {
    @Binding var isEditing: Bool
    @Binding var selectedCategoryID: AACCategory.ID?

    /// False while the category list sits beside this view; its Edit/Done controls edit mode then.
    var showsEditButton = true

    @Environment(WordBankStore.self) private var store
    @State private var wordEditor: WordEditorRequest?
    @State private var phraseEditor: PhraseEditorRequest?
    /// Favorites picked while editing, to remove together.
    @State private var selection: Set<AACWord.ID> = []

    var body: some View {
        let favorites = store.bank.favorites

        Group {
            if favorites.isEmpty {
                ContentUnavailableView {
                    Label("No Favorites Yet", systemImage: "star")
                } description: {
                    Text("Touch and hold a word or phrase and choose Add to Favorites. Favorites appear first on the keyboard.")
                }
            } else {
                WordGrid(
                    words: favorites,
                    selectedIDs: isEditing ? selection : nil,
                    onMove: { store.moveFavorites(from: $0, to: $1) }
                ) { word in
                    if isEditing {
                        selection.formSymmetricDifference([word.id])
                    } else {
                        edit(word)
                    }
                } menu: { word in
                    Button("Edit", systemImage: "pencil") {
                        edit(word)
                    }
                    FavoriteMenuButton(wordID: word.id)
                }
            }
        }
        .navigationTitle(isEditing && !selection.isEmpty ? "\(selection.count) Selected" : "Favorites")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            if isEditing {
                CategorySwitcherBar(selectedCategoryID: $selectedCategoryID)
            }
        }
        .toolbar {
            if isEditing {
                if showsEditButton {
                    ToolbarItem(placement: .primaryAction) {
                        AdaptiveConfirmButton { withAnimation { isEditing = false } }
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    selectAllButton(ids: Set(favorites.map(\.id)), selection: $selection)
                }
                AdaptiveToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    // Removing only unstars; the words stay in their categories.
                    Button("Remove from Favorites", systemImage: "star.slash") {
                        store.removeFavorites(selection)
                        selection = []
                    }
                    .disabled(selection.isEmpty)
                }
            } else {
                if showsEditButton {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit") { withAnimation { isEditing = true } }
                            .disabled(favorites.isEmpty)
                    }
                }
            }
        }
        .toolbar(isEditing ? .hidden : .automatic, for: .tabBar)
        .onChange(of: isEditing) { selection = [] }
        .sheet(item: $wordEditor) { request in
            WordEditorView(target: request.target, categoryID: request.categoryID)
        }
        .sheet(item: $phraseEditor) { request in
            PhraseEditorView(target: request.target)
        }
    }

    /// Opens the word editor for words, or the phrase builder for phrases.
    private func edit(_ word: AACWord) {
        if let categoryID = store.categoryID(containing: word.id) {
            wordEditor = WordEditorRequest(target: .edit(word.id), categoryID: categoryID)
        } else {
            phraseEditor = PhraseEditorRequest(target: .edit(word.id))
        }
    }
}

// MARK: - Phrases

struct PhrasesDetailView: View {
    @Binding var isEditing: Bool
    @Binding var selectedCategoryID: AACCategory.ID?

    /// False while the category list sits beside this view; its Edit/Done controls edit mode then.
    var showsEditButton = true

    @Environment(WordBankStore.self) private var store
    @State private var phraseEditor: PhraseEditorRequest?
    @State private var isShowingPlayground = false
    /// Phrases picked while editing, to delete together.
    @State private var selection: Set<AACWord.ID> = []
    @State private var isConfirmingDelete = false

    var body: some View {
        let phrases = store.bank.phrases

        Group {
            if phrases.isEmpty {
                ContentUnavailableView {
                    Label("No Phrases Yet", systemImage: "text.bubble")
                } description: {
                    Text("Save phrases you say often so you can say them with one tap. Phrases appear first on the keyboard.")
                } actions: {
                    NewPhraseButton(
                        onCreate: { phraseEditor = PhraseEditorRequest(target: .new) },
                        onPlayground: { isShowingPlayground = true },
                        isProminent: true
                    )
                }
            } else {
                WordGrid(
                    words: phrases,
                    growsToFitText: true,
                    selectedIDs: isEditing ? selection : nil,
                    onMove: { store.movePhrases(from: $0, to: $1) }
                ) { phrase in
                    if isEditing {
                        selection.formSymmetricDifference([phrase.id])
                    } else {
                        phraseEditor = PhraseEditorRequest(target: .edit(phrase.id))
                    }
                } menu: { phrase in
                    Button("Edit", systemImage: "pencil") {
                        phraseEditor = PhraseEditorRequest(target: .edit(phrase.id))
                    }
                    FavoriteMenuButton(wordID: phrase.id)
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        withAnimation(.snappy) { store.deletePhrase(phrase.id) }
                    }
                }
            }
        }
        .navigationTitle(selectionTitle)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            if isEditing {
                CategorySwitcherBar(selectedCategoryID: $selectedCategoryID)
            }
        }
        .toolbar {
            if isEditing {
                ToolbarItem(placement: .primaryAction) {
                    NewPhraseButton(
                        onCreate: { phraseEditor = PhraseEditorRequest(target: .new) },
                        onPlayground: { isShowingPlayground = true }
                    )
                }
                if showsEditButton {
                    AdaptiveToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) {
                        AdaptiveConfirmButton { withAnimation { isEditing = false } }
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    selectAllButton(ids: Set(phrases.map(\.id)), selection: $selection)
                }
                AdaptiveToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        isConfirmingDelete = true
                    }
                    .disabled(selection.isEmpty)
                    // Attached to the button so it points at it on iPad and iPhone Duo.
                    .confirmationDialog(
                        Text("Delete \(selection.count.counted("phrase"))?"),
                        isPresented: $isConfirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Delete", role: .destructive) {
                            store.deletePhrases(selection)
                            selection = []
                        }
                    }
                }
            } else {
                if showsEditButton {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit") { withAnimation { isEditing = true } }
                    }
                    AdaptiveToolbarSpacer(.fixed, placement: .primaryAction)
                }
                ToolbarItem(placement: .primaryAction) {
                    NewPhraseButton(
                        onCreate: { phraseEditor = PhraseEditorRequest(target: .new) },
                        onPlayground: { isShowingPlayground = true }
                    )
                }
            }
        }
        .toolbar(isEditing ? .hidden : .automatic, for: .tabBar)
        .onChange(of: isEditing) { selection = [] }
        .sheet(item: $phraseEditor) { request in
            PhraseEditorView(target: request.target, initialText: request.initialText)
        }
        .fullScreenCover(isPresented: $isShowingPlayground) {
            PhrasePlaygroundView()
        }
    }
}

extension PhrasesDetailView {
    private var selectionTitle: String {
        guard isEditing, !selection.isEmpty else { return "Phrases" }
        return "\(selection.count) Selected"
    }
}

/// Explains what each tile color means.
private struct ColorLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Color Key")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(WordKind.allCases) { kind in
                    Label {
                        Text(kind.displayName)
                            .font(.subheadline)
                    } icon: {
                        Circle()
                            .fill(kind.color)
                            .frame(width: 12, height: 12)
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(.regular, in: .rect(cornerRadius: 20))
    }
}

// MARK: - Recently Added

/// Words and phrases added in the last week (downloaded, made, or saved from Phrase
/// Playground), newest first.
struct RecentlyAddedView: View {
    @Environment(WordBankStore.self) private var store
    @State private var wordEditor: WordEditorRequest?
    @State private var phraseEditor: PhraseEditorRequest?
    @State private var isConfirmingClear = false

    var body: some View {
        let words = store.recentlyAdded

        Group {
            if words.isEmpty {
                ContentUnavailableView {
                    Label("Nothing Added Recently", systemImage: "clock")
                } description: {
                    Text("Words you download or add, and phrases you save, show here for a week.")
                }
            } else {
                WordGrid(words: words) { word in
                    edit(word)
                } menu: { word in
                    Button("Edit", systemImage: "pencil") {
                        edit(word)
                    }
                    FavoriteMenuButton(wordID: word.id)
                    // Like everywhere else, this moves it to Recently Deleted.
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        withAnimation(.snappy) { delete(word) }
                    }
                }
            }
        }
        .navigationTitle("Recently Added")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Clear") { isConfirmingClear = true }
                    .disabled(words.isEmpty)
                    .confirmationDialog(
                        Text("Clear Recently Added?"),
                        isPresented: $isConfirmingClear,
                        titleVisibility: .visible
                    ) {
                        Button("Clear Recently Added") {
                            withAnimation(.snappy) { store.clearRecentlyAdded() }
                        }
                    } message: {
                        Text("The words and phrases stay in your word bank.")
                    }
            }
        }
        .sheet(item: $wordEditor) { request in
            WordEditorView(target: request.target, categoryID: request.categoryID)
        }
        .sheet(item: $phraseEditor) { request in
            PhraseEditorView(target: request.target)
        }
    }

    /// Opens the word editor for words, or the phrase builder for phrases.
    private func edit(_ word: AACWord) {
        if let categoryID = store.categoryID(containing: word.id) {
            wordEditor = WordEditorRequest(target: .edit(word.id), categoryID: categoryID)
        } else {
            phraseEditor = PhraseEditorRequest(target: .edit(word.id))
        }
    }

    /// Deletes a word from its category, or a phrase.
    private func delete(_ word: AACWord) {
        if let categoryID = store.categoryID(containing: word.id) {
            store.deleteWord(word.id, from: categoryID)
        } else {
            store.deletePhrase(word.id)
        }
    }
}

// MARK: - Recently Deleted

/// Deleted words and phrases from the last 30 days. Tap one to choose whether to recover
/// it or delete it for good.
struct RecentlyDeletedView: View {
    @Environment(WordBankStore.self) private var store
    @State private var isConfirmingDeleteAll = false
    @State private var pendingPermanentDelete: DeletedWord?
    /// The item whose Recover / Delete Now sheet is showing.
    @State private var chosenItem: DeletedWord?
    /// What the sheet's button chose, done once the sheet has slid away so the tile then
    /// animates out of the grid instead of vanishing under the closing sheet.
    @State private var actionAfterSheet: (() -> Void)?

    var body: some View {
        let items = store.recentlyDeleted

        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Nothing Deleted Recently", systemImage: "trash")
                } description: {
                    Text("Words and phrases you delete stay here for \(WordBankStore.recentDays) days, so you can get them back.")
                }
            } else {
                WordGrid(words: items.map(\.word), tapHint: "Shows options to recover or delete") { word in
                    chosenItem = items.first { $0.id == word.id }
                } menu: { word in
                    if let item = items.first(where: { $0.id == word.id }) {
                        Button("Recover to \(item.placeName)", systemImage: "arrow.uturn.backward") {
                            withAnimation(.snappy) { store.recoverDeleted([item.id]) }
                        }
                        Button("Delete Now", systemImage: "trash", role: .destructive) {
                            pendingPermanentDelete = item
                        }
                    }
                }
                .safeAreaInset(edge: .top) {
                    Text("Tap an item to recover or delete it. Items are deleted permanently after \(WordBankStore.recentDays) days.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal)
                        .padding(.top, 8)
                }
            }
        }
        .navigationTitle("Recently Deleted")
        .navigationBarTitleDisplayMode(.inline)
        // Shows the tapped item's picture, so you can see what you're getting back.
        .sheet(item: $chosenItem, onDismiss: {
            guard let action = actionAfterSheet else { return }
            actionAfterSheet = nil
            withAnimation(.snappy) { action() }
        }) { item in
            DeletedItemSheet(item: item) {
                actionAfterSheet = { store.recoverDeleted([item.id]) }
                chosenItem = nil
            } deleteNow: {
                actionAfterSheet = { store.deletePermanently([item.id]) }
                chosenItem = nil
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Recover All", systemImage: "arrow.uturn.backward") {
                        withAnimation(.snappy) { store.recoverDeleted(Set(items.map(\.id))) }
                    }
                    Button("Delete All", systemImage: "trash", role: .destructive) {
                        isConfirmingDeleteAll = true
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .disabled(items.isEmpty)
                .confirmationDialog(
                    Text("Delete \(items.count.counted("item")) permanently?"),
                    isPresented: $isConfirmingDeleteAll,
                    titleVisibility: .visible
                ) {
                    Button("Delete All", role: .destructive) {
                        withAnimation(.snappy) { store.deletePermanently(Set(items.map(\.id))) }
                    }
                } message: {
                    Text("This can't be undone.")
                }
            }
        }
        // From the long-press menu's Delete Now: an alert in the middle of the screen.
        .alert(
            Text("Delete “\(pendingPermanentDelete?.word.text ?? "")” permanently?"),
            isPresented: Binding(
                get: { pendingPermanentDelete != nil },
                set: { if !$0 { pendingPermanentDelete = nil } }
            )
        ) {
            Button("Delete Now", role: .destructive) {
                if let item = pendingPermanentDelete {
                    withAnimation(.snappy) { store.deletePermanently([item.id]) }
                }
                pendingPermanentDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingPermanentDelete = nil
            }
        } message: {
            Text("This can't be undone.")
        }
    }
}

/// What you see when you tap something in Recently Deleted: its tile, where it came from,
/// how long it has left, and Recover / Delete Now.
private struct DeletedItemSheet: View {
    let item: DeletedWord
    let recover: () -> Void
    let deleteNow: () -> Void

    @Environment(WordBankStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var tileWidth: CGFloat = 140

    private var daysLeft: Int {
        let expires = item.deletedAt.addingTimeInterval(Double(WordBankStore.recentDays) * 86_400)
        return max(1, Int((expires.timeIntervalSinceNow / 86_400).rounded(.up)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    WordTile(word: item.word, settings: store.settings, announcesKind: true, growsToFitText: true)
                        .frame(width: tileWidth)
                        .allowsHitTesting(false)

                    VStack(spacing: 4) {
                        Text("From \(item.placeName)")
                            .font(.subheadline)
                        Text("Deleted permanently in \(daysLeft.counted("day")).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .accessibilityElement(children: .combine)

                    VStack(spacing: 10) {
                        Button(action: recover) {
                            Label("Recover", systemImage: "arrow.uturn.backward")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("recoverDeletedItem")
                        Button(role: .destructive, action: deleteNow) {
                            Label("Delete Now", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("deleteDeletedItemNow")
                    }
                    .controlSize(.large)

                    Text("Deleting now can't be undone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle(item.word.text)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    WordBankView()
        .environment(WordBankStore())
}

#Preview("Deleted Item") {
    let store = WordBankStore()
    let category = store.bank.categories[0]
    Text("Recently Deleted")
        .sheet(isPresented: .constant(true)) {
            DeletedItemSheet(
                item: DeletedWord(
                    word: category.words[0],
                    categoryID: category.id,
                    categoryName: category.name,
                    categorySymbol: category.symbol,
                    deletedAt: .now.addingTimeInterval(-3 * 86_400)
                ),
                recover: {},
                deleteNow: {}
            )
        }
        .environment(store)
}
