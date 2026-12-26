//
//  WordBankView.swift
//  AAC-Keyboard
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
    /// Whether the category list is showing beside the words (on wide screens, until hidden).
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

                        recentRow(
                            "Recently Added",
                            systemImage: "clock",
                            count: store.recentlyAdded.count,
                            id: Self.recentlyAddedID
                        )
                        recentRow(
                            "Recently Deleted",
                            systemImage: "trash",
                            count: store.recentlyDeleted.count,
                            id: Self.recentlyDeletedID
                        )
                    }

                    Section("Categories") {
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
    /// If the person hides the list, the button comes back.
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

private struct SearchResultRow: View {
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
private struct SidebarRow<Content: View>: View {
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
        .listRowBackground(isSelected ? Color(.systemFill) : nil)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct CategoryRow: View {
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
private struct CategoryIcon: View {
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
private struct SymbolIcon: View {
    let systemName: String
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 32

    var body: some View {
        Image(systemName: systemName)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.tint)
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
    let onTap: (AACWord) -> Void
    @ViewBuilder let menu: (AACWord) -> MenuContent

    @Environment(WordBankStore.self) private var store
    private let spacing: CGFloat = 10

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
                AdaptiveGlassContainer(spacing: spacing) {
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
                            ForEach(words) { word in
                                tile(word)
                            }
                        }
                    }
                }
                .padding()

                ColorLegend()
                    .padding([.horizontal, .bottom])
            }
            .contentMargins(.bottom, selectedIDs == nil ? 0 : 60, for: .scrollContent)
        }
    }

    /// The words split into rows of `count`.
    private func rows(of count: Int) -> [[AACWord]] {
        stride(from: 0, to: words.count, by: max(count, 1)).map {
            Array(words[$0..<min($0 + max(count, 1), words.count)])
        }
    }

    private func tile(_ word: AACWord) -> some View {
        Button {
            onTap(word)
        } label: {
            WordTile(
                word: word,
                settings: store.settings,
                isSelected: selectedIDs.map { $0.contains(word.id) },
                announcesKind: true,
                isFavorite: store.isFavorite(word.id),
                growsToFitText: growsToFitText
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(selectedIDs == nil ? tapHint : "Select")
        .accessibilityAddTraits(selectedIDs?.contains(word.id) == true ? .isSelected : [])
        .modifier(WordTileMenu(isEnabled: selectedIDs == nil, word: word, growsToFitText: growsToFitText) {
            menu(word)
        })
        // When a tile is removed (recovered, deleted), the glass fades out with it instead
        // of the default morph into the tile beside it, which smeared into a blob and left
        // the colored border behind as an empty outline.
        .glassEffectTransition(.materialize)
        .transition(.scale(scale: 0.85).combined(with: .opacity))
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
    @State private var isReordering = false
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
                    WordGrid(words: category.words, selectedIDs: isEditing ? selection : nil) { word in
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
                        Button("Reorder Words", systemImage: "arrow.up.arrow.down") {
                            isReordering = true
                        }
                        .disabled(category.words.count < 2)
                    }
                    AdaptiveToolbarSpacer(.fixed, placement: .primaryAction)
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
            .sheet(isPresented: $isReordering) {
                ReorderWordsView(categoryID: categoryID)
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
    @State private var isReordering = false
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
                WordGrid(words: favorites, selectedIDs: isEditing ? selection : nil) { word in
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
                    AdaptiveToolbarSpacer(.fixed, placement: .primaryAction)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Reorder Favorites", systemImage: "arrow.up.arrow.down") {
                        isReordering = true
                    }
                    .disabled(favorites.count < 2)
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
        .sheet(isPresented: $isReordering) {
            ReorderFavoritesView()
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

struct ReorderFavoritesView: View {
    @Environment(WordBankStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.bank.favorites) { word in
                    Label {
                        Text(word.text)
                    } icon: {
                        PictogramView(word: word, size: 28)
                    }
                }
                .onMove { store.moveFavorites(from: $0, to: $1) }
                .onDelete { store.removeFavorites(at: $0) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    AdaptiveConfirmButton { dismiss() }
                }
            }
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
    @State private var isReordering = false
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
                WordGrid(words: phrases, growsToFitText: true, selectedIDs: isEditing ? selection : nil) { phrase in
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
                    Button("Reorder Phrases", systemImage: "arrow.up.arrow.down") {
                        isReordering = true
                    }
                    .disabled(phrases.count < 2)
                }
                AdaptiveToolbarSpacer(.fixed, placement: .primaryAction)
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
        .sheet(isPresented: $isReordering) {
            ReorderPhrasesView()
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

struct ReorderPhrasesView: View {
    @Environment(WordBankStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.bank.phrases) { phrase in
                    Label {
                        Text(phrase.text)
                    } icon: {
                        // The picture is decoration; VoiceOver reads just the phrase.
                        PictogramView(word: phrase, size: 28)
                    }
                }
                .onMove { store.movePhrases(from: $0, to: $1) }
                .onDelete { store.deletePhrases(at: $0) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder Phrases")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    AdaptiveConfirmButton { dismiss() }
                }
            }
        }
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
                    Text("Tap an item to recover or delete it. Items are deleted for good after \(WordBankStore.recentDays) days.")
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
                    Text("Delete \(items.count.counted("item")) for good?"),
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
        .confirmationDialog(
            Text("Delete “\(pendingPermanentDelete?.word.text ?? "")” for good?"),
            isPresented: Binding(
                get: { pendingPermanentDelete != nil },
                set: { if !$0 { pendingPermanentDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Now", role: .destructive) {
                if let item = pendingPermanentDelete {
                    withAnimation(.snappy) { store.deletePermanently([item.id]) }
                }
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
                        Text("Deleted for good in \(daysLeft.counted("day")).")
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

// MARK: - Reorder

struct ReorderWordsView: View {
    let categoryID: AACCategory.ID

    @Environment(WordBankStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.category(categoryID)?.words ?? []) { word in
                    Label {
                        Text(word.text)
                    } icon: {
                        // The picture is decoration; VoiceOver reads just the word.
                        PictogramView(word: word, size: 28)
                    }
                }
                .onMove { store.moveWords(in: categoryID, from: $0, to: $1) }
                .onDelete { store.deleteWords(in: categoryID, at: $0) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder Words")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    AdaptiveConfirmButton { dismiss() }
                }
            }
        }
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
