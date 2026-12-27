//
//  PictogramSearch.swift
//  Expressive-Keyboard
//
//  Searching ARASAAC (arasaac.org) for a pictogram to use on a custom word or phrase.
//  Searching needs the internet; a chosen pictogram is saved to the shared container,
//  so after that it shows offline and in the keyboard.
//
//  Pictograms by Sergio Palao. Origin: ARASAAC (https://arasaac.org).
//  License: CC BY-NC-SA 4.0. Owner: Government of Aragón (Spain).
//

import SwiftUI
import UIKit
import PhotosUI

// MARK: - ARASAAC service

nonisolated enum ARASAAC {
    /// One search result.
    struct Pictogram: Decodable, Identifiable, Hashable {
        let id: Int
        /// Every keyword ARASAAC gives the pictogram, most important first.
        let keywords: [String]

        /// The pictogram's main keyword, used as its name.
        var keyword: String { keywords.first ?? "" }

        private enum CodingKeys: String, CodingKey {
            case id = "_id"
            case keywords
        }

        private struct Keyword: Decodable {
            let keyword: String
        }

        init(id: Int, keywords: [String]) {
            self.id = id
            self.keywords = keywords.filter { !$0.isEmpty }
        }

        init(id: Int, keyword: String) {
            self.init(id: id, keywords: [keyword])
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(Int.self, forKey: .id)
            let keywords = (try? container.decode([Keyword].self, forKey: .keywords)) ?? []
            self.keywords = keywords.map(\.keyword).filter { !$0.isEmpty }
        }

        /// How well this pictogram matches a search, best first: 0 = a keyword is exactly
        /// the search, 1 = a keyword starts with it, 2 = a word in a keyword starts with it,
        /// 3 = a keyword contains it, 4 = ARASAAC matched it some other way.
        func relevance(to query: String) -> Int {
            keywords.map { Self.relevance(of: $0, to: query) }.min() ?? 4
        }

        /// The keyword that best matches the search, so the label explains why it's here.
        func label(for query: String) -> String {
            keywords.min { Self.relevance(of: $0, to: query) < Self.relevance(of: $1, to: query) } ?? ""
        }

        private static func relevance(of keyword: String, to query: String) -> Int {
            let keyword = keyword.lowercased()
            let query = query.lowercased()
            if keyword == query { return 0 }
            if keyword.hasPrefix(query) { return 1 }
            if keyword.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(query) }) { return 2 }
            if keyword.contains(query) { return 3 }
            return 4
        }
    }

    enum Failure: Error {
        case badResponse
        case badImage
    }

    /// Size the saved pictograms are scaled to: matches the bundled ones and keeps the
    /// keyboard well within its memory limit.
    static let savedSize: CGFloat = 150

    static func imageURL(for id: Int) -> URL {
        URL(string: "https://static.arasaac.org/pictograms/\(id)/\(id)_300.png")!
    }

    /// Searches English pictograms. Returns an empty list when nothing matches.
    static func search(_ query: String) async throws -> [Pictogram] {
        // A slash would be read as another path component.
        let term = query
            .replacing("/", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }

        let url = URL(string: "https://api.arasaac.org/v1/pictograms/en/search")!
            .appending(path: term)
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw Failure.badResponse }
        // ARASAAC answers "no matches" with a 404.
        if http.statusCode == 404 { return [] }
        guard (200..<300).contains(http.statusCode) else { throw Failure.badResponse }
        return try JSONDecoder().decode([Pictogram].self, from: data)
    }

    /// Every English keyword ARASAAC has, for search suggestions. The list is saved after the
    /// first download so suggestions keep working offline, and refreshed once a month.
    /// Returns an empty list if it has never been downloaded and the internet isn't available.
    @concurrent static func allKeywords() async -> [String] {
        let file = URL.cachesDirectory.appending(path: "ARASAACKeywords-en.json")
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String].self, from: $0) }
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let saved, let modified, modified.timeIntervalSinceNow > -30 * 24 * 60 * 60 {
            return saved
        }

        struct Response: Decodable { let words: [String] }
        let url = URL(string: "https://api.arasaac.org/v1/keywords/en")!
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let words = try? JSONDecoder().decode(Response.self, from: data).words
        else { return saved ?? [] }

        // Tidy the list once here so filtering while typing stays quick.
        var seen = Set<String>()
        let tidy = words
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        if let encoded = try? JSONEncoder().encode(tidy) {
            try? encoded.write(to: file, options: .atomic)
        }
        return tidy
    }

    /// Makes a pictogram available offline (and to the keyboard) by saving a small copy
    /// to the shared container. Does nothing if it's bundled or already saved.
    @concurrent static func save(_ id: Int) async throws {
        guard !Pictograms.isAvailable(id) else { return }
        let (data, response) = try await URLSession.shared.data(from: imageURL(for: id))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw Failure.badResponse
        }
        guard let image = UIImage(data: data) else { throw Failure.badImage }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: savedSize, height: savedSize)
        let small = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        try SharedStorage.savePictogram(small, id: id)
    }

    /// Downloads any chosen pictograms this device doesn't have yet, such as after
    /// importing a backup made on another device. Quietly skips them when offline.
    static func saveMissing(in bank: WordBank) async {
        let words = bank.categories.flatMap(\.words) + bank.phrases
        let missing = Set(words.compactMap(\.pictogramID).filter { $0 > 0 && !Pictograms.isAvailable($0) })
        for id in missing {
            try? await save(id)
        }
    }
}

// MARK: - Pictograms the app already knows

/// Every pictogram the app knows a word for without the internet: the built-in word bank's
/// (bundled, so they show offline) and the Download More catalog's. Searching these is
/// instant, so results appear while the person is still typing.
enum LocalPictogramIndex {
    static let all: [ARASAAC.Pictogram] = {
        var keywordsByID: [Int: [String]] = [:]
        var order: [Int] = []
        func add(_ text: String, _ id: Int) {
            if keywordsByID[id] == nil { order.append(id) }
            if keywordsByID[id, default: []].contains(text) == false {
                keywordsByID[id, default: []].append(text)
            }
        }
        for (text, id) in BuiltInPictograms.ids.sorted(by: { $0.key < $1.key }) {
            add(text, id)
        }
        for pack in MorePictogramPack.all {
            for entry in pack.words {
                add(entry.text.lowercased(), entry.pictogramID)
            }
        }
        return order.map { ARASAAC.Pictogram(id: $0, keywords: keywordsByID[$0] ?? []) }
    }()

    /// Matches for a search: only pictograms with a keyword containing it, best first.
    static func search(_ query: String, limit: Int = 300) -> [ARASAAC.Pictogram] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return [] }
        return all
            .lazy
            .map { ($0, $0.relevance(to: query)) }
            .filter { $0.1 < 4 }
            .sorted { $0.1 < $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    /// Search completions for what the person has typed so far: known keywords that start
    /// with it (or have a word that does), shortest first.
    /// `online` adds keywords from ARASAAC that the app doesn't have built in.
    static func suggestions(for query: String, online: [String] = [], limit: Int = 6) -> [String] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return [] }
        func rank(_ keyword: String) -> Int {
            (keyword.hasPrefix(query) ? 0 : 2) + (everydayWords.contains(keyword) ? 0 : 1)
        }
        var seen = Set<String>()
        let local = localKeywords.filter { keyword in
            keyword != query && (keyword.hasPrefix(query)
                || keyword.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0.hasPrefix(query) })
        }
        // ARASAAC's list is long, so only check how each keyword starts to keep typing quick.
        let fromOnline = online.filter { $0 != query && $0.hasPrefix(query) }
        return (local + fromOnline)
            .filter { seen.insert($0).inserted }
            // Everyday words from the built-in word bank first, then the shortest.
            .sorted { (rank($0), $0.count, $0) < (rank($1), $1.count, $1) }
            .prefix(limit)
            .map { $0 }
    }

    private static let localKeywords = all.flatMap(\.keywords).map { $0.lowercased() }

    /// The built-in word bank's words, which people are most likely to want.
    private static let everydayWords = Set(BuiltInPictograms.ids.keys.map { $0.lowercased() })

    /// Common words to try before the person types anything. Only ones that show offline.
    static let starterSuggestions: [String] = {
        let known = Set(all.flatMap(\.keywords).map { $0.lowercased() })
        return ["happy", "eat", "drink", "play", "help", "home", "friend", "dog"].filter(known.contains)
    }()
}

// MARK: - Search sheet

/// Lets the person search for a pictogram and pick one. Follows the Human Interface
/// Guidelines for search: results start as soon as the person types (pictograms the app
/// already knows show instantly, ARASAAC's follow), the best matches come first and are
/// grouped, recent searches are offered before typing, and the placeholder says what to type.
struct PictogramPickerView: View {
    /// Starts the search with this text (usually the word being edited).
    let initialQuery: String
    /// The pictogram the word uses now, marked in the results.
    var currentID: Int? = nil
    /// Called with the chosen pictogram's ID once it has been saved.
    var onPick: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    private enum OnlinePhase: Equatable {
        case idle, loading, loaded, failed
    }

    @State private var query = ""
    @State private var onlineResults: [ARASAAC.Pictogram] = []
    @State private var onlinePhase: OnlinePhase = .idle
    /// The search the online results belong to, so old results aren't shown for new text.
    @State private var onlineQuery = ""
    /// ARASAAC's keywords, for suggestions beyond the pictograms the app knows.
    @State private var onlineKeywords: [String] = []
    @State private var savingID: Int?
    @State private var showsSaveError = false
    @State private var hasLoaded = false
    /// Bumped by Try Again to rerun the same search.
    @State private var retryCount = 0
    /// Searches that led to a pick, newest first, one per line.
    @AppStorage("recentPictogramSearches") private var recentSearchesText = ""

    private struct SearchKey: Equatable {
        var query: String
        var retry: Int
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var recentSearches: [String] {
        recentSearchesText.split(separator: "\n").map(String.init)
    }

    /// Everything that matches, best first, without repeats. Pictograms that need the
    /// internet are left out when it isn't available.
    private var results: [ARASAAC.Pictogram] {
        let term = trimmedQuery
        guard !term.isEmpty else { return [] }
        let online = onlineQuery == term ? onlineResults : []
        var seen = Set<Int>()
        let merged = (LocalPictogramIndex.search(term) + online).filter { seen.insert($0.id).inserted }
        let usable = onlinePhase == .failed ? merged.filter { Pictograms.isAvailable($0.id) } : merged
        // A stable sort keeps the order within each level of relevance.
        return usable.enumerated()
            .sorted { ($0.element.relevance(to: term), $0.offset) < ($1.element.relevance(to: term), $1.offset) }
            .map(\.element)
    }

    /// Completions for the search field: the app's own pictograms, ARASAAC's keyword list,
    /// and keywords from the online results for this search.
    private var suggestions: [String] {
        let term = trimmedQuery
        let fromResults = onlineQuery == term ? onlineResults.flatMap(\.keywords).map { $0.lowercased() } : []
        return LocalPictogramIndex.suggestions(for: term, online: onlineKeywords + fromResults)
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .adaptiveSafeAreaBar(edge: .bottom) { attribution }
                .navigationTitle("Choose Pictogram")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Words like “dog” or “happy”"
                )
                .searchSuggestions {
                    // Completions from the app's pictograms and ARASAAC's, so the person can
                    // finish a word with one tap (Human Interface Guidelines: suggestions).
                    ForEach(suggestions, id: \.self) { suggestion in
                        Label(suggestion, systemImage: "magnifyingglass")
                            .searchCompletion(suggestion)
                    }
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        AdaptiveCancelButton { dismiss() }
                    }
                }
                .task {
                    onlineKeywords = await ARASAAC.allKeywords()
                }
                .task(id: SearchKey(query: trimmedQuery, retry: retryCount)) {
                    await runOnlineSearch()
                }
                .alert("Couldn't Save Pictogram", isPresented: $showsSaveError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Check your internet connection and try again.")
                }
                .onAppear {
                    guard !hasLoaded else { return }
                    hasLoaded = true
                    query = initialQuery
                }
        }
    }

    /// The license notice, pinned to the bottom so it's always visible while searching.
    private var attribution: some View {
        Text("Pictograms by Sergio Palao, ARASAAC (arasaac.org), CC BY-NC-SA.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
            .padding(.vertical, 8)
    }

    @ViewBuilder
    private var content: some View {
        let results = results
        if trimmedQuery.isEmpty {
            suggestedSearchesList
        } else if results.isEmpty {
            switch onlinePhase {
            case .failed:
                ContentUnavailableView {
                    Label("No Internet Connection", systemImage: "wifi.slash")
                } description: {
                    Text("Nothing on this device matches “\(trimmedQuery)”. Connect to the internet to search all of ARASAAC.")
                } actions: {
                    Button("Try Again") { retryCount += 1 }
                        .buttonStyle(.bordered)
                }
            case .loaded:
                ContentUnavailableView.search(text: trimmedQuery)
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            resultsGrid(results)
        }
    }

    /// Recent and suggested searches, shown before the person types (Human Interface
    /// Guidelines: consider showing suggested search terms).
    private var suggestedSearchesList: some View {
        List {
            if !recentSearches.isEmpty {
                recentSearchesSection
            }
            Section("Suggestions") {
                ForEach(LocalPictogramIndex.starterSuggestions, id: \.self) { term in
                    Button {
                        query = term
                    } label: {
                        Label(term, systemImage: "magnifyingglass")
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    private var recentSearchesSection: some View {
        Section {
                ForEach(recentSearches, id: \.self) { term in
                    Button {
                        query = term
                    } label: {
                        Label(term, systemImage: "clock.arrow.circlepath")
                            .foregroundStyle(.primary)
                    }
                }
            } header: {
                HStack {
                    Text("Recent Searches")
                    Spacer()
                    Button("Clear") { recentSearchesText = "" }
                        .font(.subheadline)
                        .textCase(nil)
                }
            }
    }

    private func resultsGrid(_ results: [ARASAAC.Pictogram]) -> some View {
        let term = trimmedQuery
        let best = results.filter { $0.relevance(to: term) <= 1 }
        let more = results.filter { $0.relevance(to: term) > 1 }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if !best.isEmpty {
                    resultSection(best.count == results.count ? "Results" : "Best Matches", best)
                }
                if !more.isEmpty {
                    resultSection(best.isEmpty ? "Results" : "More Results", more)
                }
                status
            }
            .padding()
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func resultSection(_ title: LocalizedStringKey, _ pictograms: [ARASAAC.Pictogram]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
                ForEach(pictograms) { pictogram in
                    let label = pictogram.label(for: trimmedQuery)
                    let isCurrent = pictogram.id == currentID
                    Button {
                        choose(pictogram)
                    } label: {
                        ResultCell(
                            pictogram: pictogram,
                            label: label,
                            isCurrent: isCurrent,
                            isSaving: savingID == pictogram.id
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(savingID != nil)
                    .accessibilityLabel(label.isEmpty ? "Pictogram" : label)
                    .accessibilityValue(isCurrent ? "Current picture" : "")
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    .accessibilityHint("Uses this picture")
                }
            }
        }
    }

    /// Below the results: searching ARASAAC, or why only some pictograms are shown.
    @ViewBuilder
    private var status: some View {
        switch onlinePhase {
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Searching all of ARASAAC…")
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
            .frame(maxWidth: .infinity)
        case .failed:
            VStack(spacing: 6) {
                Label("Showing pictograms on this device. Connect to the internet to see more.", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Try Again") { retryCount += 1 }
                    .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
        case .idle, .loaded:
            EmptyView()
        }
    }

    private func runOnlineSearch() async {
        let term = trimmedQuery
        guard !term.isEmpty else {
            onlineResults = []
            onlineQuery = ""
            onlinePhase = .idle
            return
        }
        // Local matches already show; wait for a pause in typing before asking ARASAAC.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        onlinePhase = .loading
        do {
            let found = try await ARASAAC.search(term)
            guard !Task.isCancelled else { return }
            onlineResults = found
            onlineQuery = term
            onlinePhase = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            onlineResults = []
            onlineQuery = term
            onlinePhase = .failed
        }
    }

    private func choose(_ pictogram: ARASAAC.Pictogram) {
        savingID = pictogram.id
        Task {
            do {
                try await ARASAAC.save(pictogram.id)
                rememberSearch(trimmedQuery)
                onPick(pictogram.id)
                dismiss()
            } catch {
                showsSaveError = true
            }
            savingID = nil
        }
    }

    /// Keeps the last 8 searches that led to a pick, newest first.
    private func rememberSearch(_ term: String) {
        let term = term.lowercased()
        guard !term.isEmpty else { return }
        let recents = [term] + recentSearches.filter { $0 != term }
        recentSearchesText = recents.prefix(8).joined(separator: "\n")
    }
}

/// One pictogram in the search results.
private struct ResultCell: View {
    let pictogram: ARASAAC.Pictogram
    let label: String
    let isCurrent: Bool
    let isSaving: Bool

    var body: some View {
        VStack(spacing: 6) {
            image
                .padding(6)
                .frame(width: 88, height: 88)
                // Pictograms are drawn for a white page, so keep it white in Dark Mode too.
                .background(.white, in: .rect(cornerRadius: 14))
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isCurrent {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(4)
                    }
                }
                .overlay {
                    if isSaving {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(.black.opacity(0.3))
                        ProgressView()
                            .tint(.white)
                    }
                }

            Text(label)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    /// Pictograms already on the device show straight away, even offline.
    @ViewBuilder
    private var image: some View {
        if let local = Pictograms.image(for: pictogram.id) {
            local
                .resizable()
                .scaledToFit()
        } else {
            AsyncImage(url: ARASAAC.imageURL(for: pictogram.id)) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                } else if phase.error != nil {
                    Image(systemName: "photo")
                        .font(.title)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
        }
    }
}

// MARK: - Editor section

/// The "Picture" section of the word and phrase editors: choose a pictogram, use your own
/// photo, go back to the automatic pictogram, or use an emoji instead.
struct PictureSection: View {
    /// The word or phrase text, used for the automatic pictogram and to start the search.
    let text: String
    @Binding var symbol: String
    @Binding var pictogramID: Int?

    @State private var showsPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showsCamera = false
    @State private var showsPhotoError = false

    private var showsPhoto: Bool {
        pictogramID.map(Pictograms.isPhoto) == true && showsPictogram
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var showsPictogram: Bool {
        Pictograms.resolvedID(text: trimmedText, chosenID: pictogramID) != nil
    }

    private var hasAutomaticPictogram: Bool {
        BuiltInPictograms.id(for: trimmedText) != nil
    }

    var body: some View {
        Section {
            Button(
                showsPictogram ? "Change Pictogram…" : "Choose Pictogram…",
                systemImage: "photo.on.rectangle"
            ) {
                showsPicker = true
            }
            .sheet(isPresented: $showsPicker) {
                PictogramPickerView(
                    initialQuery: trimmedText,
                    currentID: Pictograms.resolvedID(text: trimmedText, chosenID: pictogramID)
                ) { id in
                    pictogramID = id
                }
            }

            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(showsPhoto ? "Choose Another Photo…" : "Choose Photo…", systemImage: "photo")
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    usePhoto(data.flatMap(UIImage.init(data:)))
                    photoItem = nil
                }
            }

            if CameraPicker.isAvailable {
                Button("Take Photo…", systemImage: "camera") {
                    showsCamera = true
                }
                .fullScreenCover(isPresented: $showsCamera) {
                    CameraPicker { image in
                        usePhoto(image)
                    }
                    .ignoresSafeArea()
                }
            }

            if showsPhoto {
                // Red with an X, like other remove actions in iOS.
                Button("Remove Photo", systemImage: "xmark", role: .destructive) {
                    pictogramID = nil
                }
            }

            if showsPictogram {
                Button("Use Emoji Instead", systemImage: "face.smiling") {
                    pictogramID = 0
                }
            } else if pictogramID == 0, hasAutomaticPictogram {
                Button("Use Matching Pictogram", systemImage: "arrow.uturn.backward") {
                    pictogramID = nil
                }
            }

            TextField("Emoji", text: $symbol)
                .onChange(of: symbol) { _, newValue in
                    // Keep a single emoji/character as the symbol.
                    if newValue.count > 1, let last = newValue.last {
                        symbol = String(last)
                    }
                }
        } header: {
            Text("Picture")
        } footer: {
            Text("Search thousands of pictograms (needs the internet), or use your own photo of a person, pet, or place. Pictures you choose are saved on this device, so they work offline. The emoji shows when there's no picture.")
        }
        .alert("Couldn't Use Photo", isPresented: $showsPhotoError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try choosing the photo again.")
        }
    }

    private func usePhoto(_ image: UIImage?) {
        guard let image, let id = try? WordPhotos.save(image) else {
            showsPhotoError = true
            return
        }
        pictogramID = id
    }
}

#Preview("Search") {
    PictogramPickerView(initialQuery: "grandma") { _ in }
}
