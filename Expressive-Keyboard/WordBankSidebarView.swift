//
//  WordBankSidebarView.swift
//  Expressive-Keyboard
//
//  The app on a full-width iPad: one sidebar for everything, always showing, like Music.
//  A search field across the top of the sidebar, then Customize and Settings, a "Main"
//  section (Favorites, Phrases, Recently Added, Recently Deleted), and every category.
//  It's a plain list rather than an adaptable tab view, so it never folds into a top tab bar.
//  iPhone (and the iPhone Duo) keep the bottom tab bar and WordBankView (see ContentView).
//

import SwiftUI

struct WordBankSidebarView: View {
    /// Everything the sidebar can open. Favorites, Phrases, and the Recently lists use their
    /// fixed IDs, so they share `category` with the real categories.
    enum Destination: Hashable {
        case customize
        case settings
        case category(UUID)
    }

    @Environment(WordBankStore.self) private var store
    @State private var selection: Destination = .category(WordBank.phrasesCategoryID)
    @State private var isEditing = false
    @State private var searchText = ""
    @State private var wordEditor: WordEditorRequest?
    @State private var phraseEditor: PhraseEditorRequest?
    @State private var categoryEditor: CategoryEditorTarget?
    @State private var categoryPendingDeletion: AACCategory?
    @State private var isShowingMoreWords = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    /// The sidebar's Edit/Done covers both the category list (drag into order, delete) and
    /// the open page's words (jiggle to rearrange, tap to select), so there's one button.
    private var editMode: Binding<EditMode> {
        Binding(
            get: { isEditing ? .active : .inactive },
            set: { isEditing = $0.isEditing }
        )
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: listSelection) {
                let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                if query.isEmpty {
                    sidebarItems
                } else {
                    searchResults(for: query)
                }
            }
            .listStyle(.sidebar)
            .environment(\.editMode, editMode)
            .navigationTitle("Expressive Keyboard")
            .toolbar(removing: .title)
            // Always showing, so no button to hide it.
            .toolbar(removing: .sidebarToggle)
            .searchable(text: $searchText, placement: .sidebar, prompt: "Find or add a word")
            .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 400)
            .toolbar {
                // Separate glass groups, so the text button and the symbol don't read as one.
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
        } detail: {
            // Picking from the list's own selection gives each item a fresh page, so a screen
            // pushed in one (like Settings › Reset) doesn't stay on top of the next.
            detail
        }
        .navigationSplitViewStyle(.balanced)
        // Keep the sidebar even if something tries to hide it (e.g. portrait).
        .onChange(of: columnVisibility) { _, visibility in
            if visibility != .all { columnVisibility = .all }
        }
        .onAppear {
            // Open on something useful: Favorites once there are some, otherwise Phrases.
            if !store.bank.favorites.isEmpty, selection == .category(WordBank.phrasesCategoryID) {
                selection = .category(WordBank.favoritesCategoryID)
            }
        }
        // If the open page leaves the sidebar (a deleted category, or a Recently list that
        // emptied out), fall back to Phrases rather than pointing at nothing.
        .onChange(of: pageStillExists) { _, exists in
            if !exists {
                selection = .category(WordBank.phrasesCategoryID)
            }
        }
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
                withAnimation { store.deleteCategory(category.id) }
            }
        } message: { category in
            Text("This removes \(category.name) and its \(category.words.count.counted("word")). Built-in categories can be brought back from Settings › Reset.")
        }
        .sheet(item: $categoryEditor) { target in
            CategoryEditorView(target: target) { newID in
                selection = .category(newID)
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

    // MARK: - Sidebar

    @ViewBuilder
    private var sidebarItems: some View {
        Section {
            row(.customize) {
                Label { Text("Customize") } icon: { SymbolIcon(systemName: "keyboard") }
            }
            row(.settings) {
                Label { Text("Settings") } icon: { SymbolIcon(systemName: "gearshape") }
            }
        }

        Section {
            row(.category(WordBank.favoritesCategoryID)) {
                Label { Text("Favorites") } icon: { CategoryIcon(symbol: "⭐") }
            }
            row(.category(WordBank.phrasesCategoryID)) {
                Label { Text("Phrases") } icon: { CategoryIcon(symbol: "🗣️") }
            }
            // Only shown when they have something in them.
            if !store.recentlyAdded.isEmpty {
                row(.category(WordBankView.recentlyAddedID)) {
                    Label { Text("Recently Added") } icon: { SymbolIcon(systemName: "clock") }
                }
            }
            if !store.recentlyDeleted.isEmpty {
                row(.category(WordBankView.recentlyDeletedID)) {
                    Label { Text("Recently Deleted") } icon: { SymbolIcon(systemName: "trash") }
                }
            }
        } header: {
            Text("Main").bold()
        }

        Section {
            ForEach(store.bank.categories) { category in
                row(.category(category.id)) {
                    Label { Text(category.name) } icon: { CategoryIcon(symbol: category.symbol) }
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
                    // Red, but not `role: .destructive`, which slides the row away before
                    // the question is answered.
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

    /// One sidebar row, picked through the list's selection.
    private func row<Content: View>(_ destination: Destination, @ViewBuilder label: () -> Content) -> some View {
        label()
            .tag(destination)
            .accessibilityIdentifier("sidebar-\(destination)")
    }

    /// The list's selection. It can't be cleared, so there's always a page open.
    private var listSelection: Binding<Destination?> {
        Binding(
            get: { selection },
            set: { if let new = $0 { selection = new } }
        )
    }

    @ViewBuilder
    private func searchResults(for query: String) -> some View {
        let results = store.search(query)

        Section {
            Button {
                wordEditor = WordEditorRequest(target: .new, categoryID: openCategoryID, initialText: query)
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

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .customize:
            CustomizeView()
        case .settings:
            SettingsView()
        case .category(let id):
            NavigationStack {
                if id == WordBankView.recentlyAddedID {
                    RecentlyAddedView()
                } else if id == WordBankView.recentlyDeletedID {
                    RecentlyDeletedView()
                } else if id == WordBank.favoritesCategoryID {
                    FavoritesDetailView(isEditing: $isEditing, selectedCategoryID: selectedCategoryID, showsEditButton: false)
                } else if id == WordBank.phrasesCategoryID {
                    PhrasesDetailView(isEditing: $isEditing, selectedCategoryID: selectedCategoryID, showsEditButton: false)
                } else if store.category(id) != nil {
                    CategoryDetailView(categoryID: id, isEditing: $isEditing, selectedCategoryID: selectedCategoryID, showsEditButton: false)
                } else {
                    ContentUnavailableView(
                        "Choose a Category",
                        systemImage: "square.grid.2x2",
                        description: Text("Pick a category to see and edit its words.")
                    )
                }
            }
        }
    }

    /// The open real category, if any, so a new word from search goes there.
    private var openCategoryID: AACCategory.ID? {
        guard case .category(let id) = selection, store.category(id) != nil else { return nil }
        return id
    }

    /// Whether the open page is still in the sidebar.
    private var pageStillExists: Bool {
        guard case .category(let id) = selection else { return true }
        switch id {
        case WordBank.favoritesCategoryID, WordBank.phrasesCategoryID:
            return true
        case WordBankView.recentlyAddedID:
            return !store.recentlyAdded.isEmpty
        case WordBankView.recentlyDeletedID:
            return !store.recentlyDeleted.isEmpty
        default:
            return store.category(id) != nil
        }
    }

    /// The open category, for the switcher bar the word screens show while editing.
    private var selectedCategoryID: Binding<AACCategory.ID?> {
        Binding(
            get: {
                if case .category(let id) = selection { return id }
                return nil
            },
            set: { id in
                selection = .category(id ?? WordBank.phrasesCategoryID)
            }
        )
    }
}

#Preview {
    WordBankSidebarView()
        .environment(WordBankStore())
}
