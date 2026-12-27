//
//  EditorViews.swift
//  Expressive-Keyboard
//
//  Sheets for adding and editing words and categories.
//

import SwiftUI

enum WordEditorTarget: Identifiable, Hashable {
    case new
    case edit(AACWord.ID)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let id): id.uuidString
        }
    }
}

enum CategoryEditorTarget: Identifiable, Hashable {
    case new
    case edit(AACCategory.ID)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let id): id.uuidString
        }
    }
}

// MARK: - Word editor

struct WordEditorView: View {
    let target: WordEditorTarget
    /// The category the word currently lives in (or will be added to). `nil` lets the
    /// person choose, defaulting to the first category.
    let categoryID: AACCategory.ID?
    /// Text to start a new word with, such as a search that found nothing.
    var initialText = ""

    @Environment(WordBankStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var symbol = ""
    @State private var pictogramID: Int?
    @State private var isFavorite = false
    @State private var kind: WordKind = .noun
    @State private var destinationCategoryID: AACCategory.ID?
    @State private var hasLoaded = false
    @State private var isConfirmingDelete = false
    @State private var isShowingPlayground = false
    /// What the fields held when the editor opened, to tell whether anything changed.
    @State private var initialState: [AnyHashable] = []

    private var currentState: [AnyHashable] {
        [text, symbol, pictogramID, isFavorite, kind, destinationCategoryID]
    }

    private var hasChanges: Bool {
        hasLoaded && currentState != initialState
    }

    private var isEditing: Bool {
        if case .edit = target { return true }
        return false
    }

    private var editingWordID: AACWord.ID? {
        if case .edit(let id) = target { return id }
        return nil
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var previewWord: AACWord {
        AACWord(text: trimmedText.isEmpty ? "word" : trimmedText, symbol: symbol, kind: kind, pictogramID: pictogramID)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WordTile(word: previewWord, settings: store.settings)
                        .frame(maxWidth: 160)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }

                Section {
                    TextField("For example: I want", text: $text)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("wordTextField")
                } header: {
                    Text("Word or Phrase")
                } footer: {
                    if !isEditing, store.containsWord(trimmedText) {
                        Text("“\(trimmedText)” is already in your word bank.")
                    }
                }

                PictureSection(text: text, symbol: $symbol, pictogramID: $pictogramID)

                if !isEditing, !trimmedText.isEmpty, PhrasePlaygroundView.isAvailable(in: store) {
                    Section {
                        Button {
                            isShowingPlayground = true
                        } label: {
                            Label {
                                AppleIntelligenceText("Phrase Playground")
                            } icon: {
                                Image(systemName: "sparkles")
                            }
                        }
                        .accessibilityIdentifier("wordPhrasePlayground")
                    } footer: {
                        Text("Make phrases with “\(trimmedText)” using On-Device AI.")
                    }
                }

                Section {
                    Toggle(isOn: $isFavorite) {
                        Label("Favorite", systemImage: "star")
                    }
                } footer: {
                    Text("Favorites appear first on the keyboard.")
                }

                Section("Word Type") {
                    Picker("Word Type", selection: $kind) {
                        ForEach(WordKind.allCases) { kind in
                            Label {
                                Text(kind.displayName)
                            } icon: {
                                Circle().fill(kind.color).frame(width: 14, height: 14)
                            }
                            .tag(kind)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Category") {
                    Picker("Category", selection: $destinationCategoryID) {
                        ForEach(store.bank.categories) { category in
                            Text("\(category.symbol) \(category.name)")
                                .accessibilityLabel(category.name)
                                .tag(Optional(category.id))
                        }
                    }
                }

                if let wordID = editingWordID {
                    Section {
                        // Deleting can't be undone, so ask first (Human Interface Guidelines).
                        Button("Delete Word", systemImage: "trash", role: .destructive) {
                            isConfirmingDelete = true
                        }
                        .accessibilityIdentifier("deleteWordButton")
                        .confirmationDialog(
                            Text("Delete “\(text)”?"),
                            isPresented: $isConfirmingDelete,
                            titleVisibility: .visible
                        ) {
                            Button("Delete Word", role: .destructive) {
                                if let categoryID {
                                    store.deleteWord(wordID, from: categoryID)
                                }
                                dismiss()
                            }
                            .accessibilityIdentifier("confirmDelete")
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Word" : "New Word")
            .fullScreenCover(isPresented: $isShowingPlayground) {
                PhrasePlaygroundView(initialPrompt: trimmedText)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardableCancelButton(hasChanges: hasChanges) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    AdaptiveConfirmButton(title: "Save") { save() }
                        .disabled(trimmedText.isEmpty)
                        .accessibilityIdentifier("saveButton")
                }
            }
            .onAppear(perform: loadIfNeeded)
            // Swiping the sheet away would lose the changes, so it waits for Save or Cancel.
            .interactiveDismissDisabled(hasChanges)
        }
    }

    private func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        defer { initialState = currentState }
        destinationCategoryID = categoryID ?? store.bank.categories.first?.id
        if let wordID = editingWordID,
           let categoryID,
           let word = store.category(categoryID)?.words.first(where: { $0.id == wordID }) {
            text = word.text
            symbol = word.symbol
            pictogramID = word.pictogramID
            isFavorite = store.isFavorite(word.id)
            kind = word.kind
        } else {
            text = initialText
        }
    }

    private func save() {
        let destination = store.categoryForNewWord(preferred: destinationCategoryID ?? categoryID)
        let word = AACWord(
            id: editingWordID ?? UUID(),
            text: trimmedText,
            symbol: symbol,
            kind: kind,
            pictogramID: pictogramID
        )
        if editingWordID != nil, let categoryID {
            store.updateWord(word, from: categoryID, to: destination)
        } else {
            store.addWord(word, to: destination)
        }
        store.setFavorite(word.id, isFavorite)
        dismiss()
    }
}

// MARK: - Phrase editor

/// Builds a phrase by tapping words from the word bank (or typing), so the whole
/// phrase can be inserted and spoken with one tap on the keyboard.
struct PhraseEditorView: View {
    let target: WordEditorTarget
    /// Text to start a new phrase with.
    var initialText = ""

    @Environment(WordBankStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var symbol = "🗣️"
    @State private var pictogramID: Int?
    @State private var isFavorite = false
    @State private var kind: WordKind = .social
    @State private var pickerCategoryID: AACCategory.ID?
    @State private var hasLoaded = false
    @State private var isConfirmingDelete = false
    /// What the fields held when the editor opened, to tell whether anything changed.
    @State private var initialState: [AnyHashable] = []

    private var currentState: [AnyHashable] {
        [text, symbol, pictogramID, isFavorite, kind]
    }

    private var hasChanges: Bool {
        hasLoaded && currentState != initialState
    }

    private var editingPhraseID: AACWord.ID? {
        if case .edit(let id) = target { return id }
        return nil
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var pickerCategory: AACCategory? {
        store.bank.categories.first { $0.id == pickerCategoryID } ?? store.bank.categories.first
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WordTile(
                        word: AACWord(
                            text: trimmedText.isEmpty ? "Your phrase" : trimmedText,
                            symbol: symbol,
                            kind: kind,
                            pictogramID: pictogramID
                        ),
                        settings: store.settings
                    )
                    .frame(maxWidth: 240)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("For example: I want to go outside", text: $text, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                    if !trimmedText.isEmpty {
                        HStack {
                            Button("Remove Last Word", systemImage: "delete.left") {
                                removeLastWord()
                            }
                            Spacer()
                            Button("Clear", role: .destructive) {
                                text = ""
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                } header: {
                    Text("Phrase")
                } footer: {
                    if editingPhraseID == nil, store.containsPhrase(trimmedText) {
                        Text("You already have this phrase.")
                    } else {
                        Text("Type the phrase, or tap words below to add them one at a time.")
                    }
                }

                Section("Add Words") {
                    wordPicker
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }

                PictureSection(text: text, symbol: $symbol, pictogramID: $pictogramID)

                Section {
                    Toggle(isOn: $isFavorite) {
                        Label("Favorite", systemImage: "star")
                    }
                } footer: {
                    Text("Favorites appear first on the keyboard.")
                }

                Section {
                    Picker("Color", selection: $kind) {
                        ForEach(WordKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                }

                if let phraseID = editingPhraseID {
                    Section {
                        // Deleting can't be undone, so ask first (Human Interface Guidelines).
                        Button("Delete Phrase", systemImage: "trash", role: .destructive) {
                            isConfirmingDelete = true
                        }
                        .confirmationDialog(
                            Text("Delete this phrase?"),
                            isPresented: $isConfirmingDelete,
                            titleVisibility: .visible
                        ) {
                            Button("Delete Phrase", role: .destructive) {
                                store.deletePhrase(phraseID)
                                dismiss()
                            }
                            .accessibilityIdentifier("confirmDelete")
                        } message: {
                            Text(text)
                        }
                    }
                }
            }
            .navigationTitle(editingPhraseID == nil ? "New Phrase" : "Edit Phrase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardableCancelButton(hasChanges: hasChanges) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    AdaptiveConfirmButton(title: "Save") { save() }
                        .disabled(trimmedText.isEmpty)
                        .accessibilityIdentifier("saveButton")
                }
            }
            .onAppear(perform: loadIfNeeded)
            // Swiping the sheet away would lose the changes, so it waits for Save or Cancel.
            .interactiveDismissDisabled(hasChanges)
        }
    }

    /// Category chips plus a grid of that category's words; tapping a word appends it.
    private var wordPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(store.bank.categories) { category in
                        let isSelected = category.id == pickerCategory?.id
                        Button("\(category.symbol) \(category.name)") {
                            pickerCategoryID = category.id
                        }
                        .buttonStyle(.bordered)
                        // .primary, not .secondary: gray text on the gray fill was too faint.
                        .tint(isSelected ? .accentColor : .primary)
                        // VoiceOver reads the name, not the emoji's description.
                        .accessibilityLabel(category.name)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            .adaptiveScrollEdgeEffectHidden()

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], spacing: 6) {
                    ForEach(pickerCategory?.words ?? []) { word in
                        Button {
                            append(word.text)
                        } label: {
                            WordTile(word: word, settings: compactTileSettings)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Adds this word to the phrase")
                    }
                }
                .padding(2)
            }
            .frame(height: 220)
            .adaptiveScrollEdgeEffectHidden()
        }
    }

    /// Small tiles so plenty of words fit inside the form.
    private var compactTileSettings: KeyboardSettings {
        var settings = store.settings
        settings.tileSize = .small
        return settings
    }

    private func append(_ word: String) {
        let current = trimmedText
        if current.isEmpty, let first = word.first {
            // Start the phrase with a capital letter.
            text = first.uppercased() + word.dropFirst()
        } else {
            text = current + " " + word
        }
    }

    private func removeLastWord() {
        var words = trimmedText.split(separator: " ")
        guard !words.isEmpty else { return }
        words.removeLast()
        text = words.joined(separator: " ")
    }

    private func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        defer { initialState = currentState }
        if let id = editingPhraseID, let phrase = store.phrase(id) {
            text = phrase.text
            symbol = phrase.symbol
            pictogramID = phrase.pictogramID
            isFavorite = store.isFavorite(phrase.id)
            kind = phrase.kind
        } else {
            text = initialText
        }
    }

    private func save() {
        let phrase = AACWord(
            id: editingPhraseID ?? UUID(),
            text: trimmedText,
            symbol: symbol,
            kind: kind,
            pictogramID: pictogramID
        )
        if editingPhraseID != nil {
            store.updatePhrase(phrase)
        } else {
            store.addPhrase(phrase)
        }
        store.setFavorite(phrase.id, isFavorite)
        dismiss()
    }
}

// MARK: - Category editor

struct CategoryEditorView: View {
    let target: CategoryEditorTarget
    /// Called with the new category's ID after creating one.
    var onCreate: (AACCategory.ID) -> Void = { _ in }

    @Environment(WordBankStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var symbol = "📁"
    @State private var hasLoaded = false
    /// What the fields held when the editor opened, to tell whether anything changed.
    @State private var initialState: [AnyHashable] = []

    private var currentState: [AnyHashable] {
        [name, symbol]
    }

    private var hasChanges: Bool {
        hasLoaded && currentState != initialState
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("For example: School", text: $name)
                }
                Section {
                    TextField("Emoji", text: $symbol)
                        .onChange(of: symbol) { _, newValue in
                            if newValue.count > 1, let last = newValue.last {
                                symbol = String(last)
                            }
                        }
                } header: {
                    Text("Symbol")
                } footer: {
                    Text("Shown next to the category name on the keyboard.")
                }
            }
            .navigationTitle(target == .new ? "New Category" : "Edit Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardableCancelButton(hasChanges: hasChanges) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    AdaptiveConfirmButton(title: "Save") { save() }
                        .disabled(trimmedName.isEmpty)
                }
            }
            .onAppear(perform: loadIfNeeded)
            // Swiping the sheet away would lose the changes, so it waits for Save or Cancel.
            .interactiveDismissDisabled(hasChanges)
        }
        .presentationDetents([.medium, .large])
    }

    private func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        defer { initialState = currentState }
        if case .edit(let id) = target, let category = store.category(id) {
            name = category.name
            symbol = category.symbol
        }
    }

    private func save() {
        switch target {
        case .new:
            let id = store.addCategory(name: trimmedName, symbol: symbol)
            onCreate(id)
        case .edit(let id):
            store.updateCategory(id, name: trimmedName, symbol: symbol)
        }
        dismiss()
    }
}

/// The editors' Cancel button. With unsaved changes it asks first, as the Human Interface
/// Guidelines ask for when closing a sheet would lose someone's work.
private struct DiscardableCancelButton: View {
    let hasChanges: Bool
    let onCancel: () -> Void

    @State private var isConfirming = false

    var body: some View {
        AdaptiveCancelButton {
            if hasChanges {
                isConfirming = true
            } else {
                onCancel()
            }
        }
        .accessibilityIdentifier("cancelButton")
        .confirmationDialog("Discard your changes?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive, action: onCancel)
                .accessibilityIdentifier("discardChanges")
            Button("Keep Editing", role: .cancel) {}
        }
    }
}
