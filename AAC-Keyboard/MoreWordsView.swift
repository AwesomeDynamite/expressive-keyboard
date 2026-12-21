//
//  MoreWordsView.swift
//  AAC-Keyboard
//
//  "Download More Words": the rest of the ARASAAC pictograms that aren't built in,
//  grouped into packs that match the word bank's categories. Downloading needs the
//  internet once; the pictograms are then saved for offline use and the keyboard.
//
//  The list of packs ships with the app (MorePictograms.json), so it can be browsed offline.
//

import SwiftUI

// MARK: - Packs

/// A group of downloadable words, usually matching one of the word bank's categories.
nonisolated struct MorePictogramPack: Decodable, Identifiable {
    /// One downloadable word. Stored in the JSON as `[text, pictogramID, kind]` to keep it small.
    struct Entry: Decodable, Hashable, Identifiable, Sendable {
        let text: String
        let pictogramID: Int
        let kind: WordKind

        var id: Int { pictogramID }

        init(from decoder: Decoder) throws {
            var container = try decoder.unkeyedContainer()
            text = try container.decode(String.self)
            pictogramID = try container.decode(Int.self)
            kind = WordKind(rawValue: try container.decode(String.self)) ?? .noun
        }
    }

    let name: String
    let symbol: String
    let words: [Entry]

    var id: String { name }

    /// Rough download size, from the size of the saved pictograms (about 10 KB each).
    static func estimatedSize(of count: Int) -> String {
        Measurement(value: Double(count) * 10, unit: UnitInformationStorage.kilobytes)
            .converted(to: count >= 100 ? .megabytes : .kilobytes)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static let all: [MorePictogramPack] = {
        guard let url = Bundle.main.url(forResource: "MorePictograms", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let packs = try? JSONDecoder().decode([MorePictogramPack].self, from: data) else {
            assertionFailure("MorePictograms.json is missing or invalid")
            return []
        }
        return packs
    }()
}

extension WordBank {
    /// What's already in the bank, for checking which download words are added. A word
    /// counts as added if its pictogram is in the bank, or the same word is already in the
    /// category it would go to. The same word in another category doesn't count: words can
    /// mean different things in different places (fish to eat, fish the animal).
    struct DownloadedIndex {
        fileprivate var pictogramIDs: Set<Int> = []
        fileprivate var textsByCategory: [String: Set<String>] = [:]

        func contains(_ entry: MorePictogramPack.Entry, inPackNamed packName: String) -> Bool {
            pictogramIDs.contains(entry.pictogramID)
                || textsByCategory[packName.lowercased()]?.contains(entry.text.lowercased()) == true
        }
    }

    var downloadedIndex: DownloadedIndex {
        var index = DownloadedIndex()
        for category in categories {
            index.textsByCategory[category.name.lowercased(), default: []]
                .formUnion(category.words.map { $0.text.lowercased() })
            for word in category.words {
                if let id = Pictograms.resolvedID(text: word.text, chosenID: word.pictogramID) {
                    index.pictogramIDs.insert(id)
                }
            }
        }
        return index
    }
}

// MARK: - Downloader

/// Downloads packs in the background of the app, adding words to the word bank as their
/// pictograms arrive. Lives on the store so a download keeps going when you leave the screen.
@MainActor
@Observable
final class PictogramPackDownloader {
    private(set) var isRunning = false
    private(set) var completed = 0
    private(set) var total = 0
    /// What the current download is adding, for the progress row.
    private(set) var title = ""
    /// A message about the last download that didn't fully finish.
    var problem: String?

    private var task: Task<Void, Never>?

    /// How many pictograms are fetched at the same time.
    private static let concurrentDownloads = 6
    /// Words are added to the bank in batches, so it isn't saved after every single word.
    private static let batchSize = 100

    var fractionCompleted: Double {
        total == 0 ? 0 : Double(completed) / Double(total)
    }

    /// Downloads every word in `packs` that isn't in the word bank yet.
    func download(_ packs: [MorePictogramPack], title: String, into store: WordBankStore) {
        let existing = store.bank.downloadedIndex
        let work = packs.flatMap { pack in
            pack.words
                .filter { !existing.contains($0, inPackNamed: pack.name) }
                .map { (pack: pack, entry: $0) }
        }
        start(work, title: title, store: store)
    }

    /// Downloads a single word from a pack.
    func download(_ entry: MorePictogramPack.Entry, from pack: MorePictogramPack, into store: WordBankStore) {
        start([(pack, entry)], title: entry.text, store: store)
    }

    func cancel() {
        task?.cancel()
    }

    private func start(_ work: [(pack: MorePictogramPack, entry: MorePictogramPack.Entry)], title: String, store: WordBankStore) {
        guard !isRunning, !work.isEmpty else { return }
        isRunning = true
        completed = 0
        total = work.count
        self.title = title
        problem = nil

        task = Task {
            var pending: [(pack: MorePictogramPack, entry: MorePictogramPack.Entry)] = []
            var failures = 0
            var iterator = work.makeIterator()

            @MainActor func flush() {
                // Group by pack so each batch lands in the right category.
                for (packName, items) in Dictionary(grouping: pending, by: { $0.pack.name }) {
                    guard let pack = items.first?.pack else { continue }
                    store.addDownloadedWords(items.map(\.entry), toCategoryNamed: packName, symbol: pack.symbol)
                }
                pending.removeAll()
            }

            await withTaskGroup(of: ((pack: MorePictogramPack, entry: MorePictogramPack.Entry), Bool).self) { group in
                for _ in 0..<Self.concurrentDownloads {
                    guard let item = iterator.next() else { break }
                    group.addTask { (item, await Self.fetch(item.entry.pictogramID)) }
                }
                while let (item, succeeded) = await group.next() {
                    completed += 1
                    if succeeded {
                        pending.append(item)
                    } else {
                        failures += 1
                    }
                    if pending.count >= Self.batchSize { flush() }

                    // Stop early if nothing at all is coming through (probably offline).
                    if failures >= 12, failures == completed {
                        group.cancelAll()
                        break
                    }
                    if Task.isCancelled {
                        group.cancelAll()
                        break
                    }
                    if let next = iterator.next() {
                        group.addTask { (next, await Self.fetch(next.entry.pictogramID)) }
                    }
                }
            }
            flush()

            if failures > 0, failures == completed {
                problem = "Couldn't download pictograms. Check your internet connection and try again."
            } else if failures > 0 {
                problem = "\(failures) pictograms couldn't be downloaded. Try again to get the rest."
            }
            isRunning = false
            task = nil
        }
    }

    private nonisolated static func fetch(_ id: Int) async -> Bool {
        do {
            try await ARASAAC.save(id)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Screens

/// Lists the packs, with an option to download everything.
struct MoreWordsView: View {
    @Environment(WordBankStore.self) private var store
    @State private var isConfirmingEverything = false

    private var downloader: PictogramPackDownloader { store.packDownloader }

    var body: some View {
        let existing = store.bank.downloadedIndex
        let remaining = MorePictogramPack.all.map { pack in
            (pack: pack, count: pack.words.count { !existing.contains($0, inPackNamed: pack.name) })
        }
        let totalRemaining = remaining.reduce(0) { $0 + $1.count }

        List {
            Section {
                if downloader.isRunning {
                    DownloadProgressRow(downloader: downloader)
                } else {
                    Button {
                        isConfirmingEverything = true
                    } label: {
                        Label("Download Everything", systemImage: "arrow.down.circle")
                    }
                    .disabled(totalRemaining == 0)
                    // Attached to the button so it points at it on iPad and iPhone Duo.
                    .confirmationDialog(
                        Text("Download \(totalRemaining.counted("word"))?"),
                        isPresented: $isConfirmingEverything,
                        titleVisibility: .visible
                    ) {
                        Button("Download Everything") {
                            downloader.download(MorePictogramPack.all, title: "Everything", into: store)
                        }
                    } message: {
                        Text("This uses about \(MorePictogramPack.estimatedSize(of: totalRemaining)) and can take a while. You can keep using the app while it downloads. Each pack's words are added to its category.")
                    }
                }
                if let problem = downloader.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text(totalRemaining == 0
                     ? "You've added every pictogram."
                     : "\(totalRemaining.formatted()) more words with pictograms from ARASAAC. Downloading needs the internet; after that they work offline and in the keyboard.")
            }

            Section("Packs") {
                ForEach(remaining, id: \.pack.id) { item in
                    NavigationLink {
                        MoreWordsPackView(pack: item.pack)
                    } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text(item.pack.name)
                                (item.count == 0
                                    ? Text("All added")
                                    : Text(item.count.counted("new word")))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Text(item.pack.symbol)
                                .font(.title2)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    ARASAACLogo()
                    Text("Pictograms by Sergio Palao, ARASAAC (arasaac.org), licensed CC BY-NC-SA.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Download More Words")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One pack's words: add them all, or tap a word to add just that one.
struct MoreWordsPackView: View {
    let pack: MorePictogramPack

    @Environment(WordBankStore.self) private var store
    @State private var searchText = ""

    private var downloader: PictogramPackDownloader { store.packDownloader }

    var body: some View {
        let existing = store.bank.downloadedIndex
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = query.isEmpty ? pack.words : pack.words.filter { $0.text.localizedStandardContains(query) }
        let remaining = pack.words.count { !existing.contains($0, inPackNamed: pack.name) }

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if downloader.isRunning {
                    DownloadProgressRow(downloader: downloader)
                        .padding()
                        .adaptiveGlass(.regular, in: .rect(cornerRadius: 16))
                } else if let problem = downloader.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Text(remaining == 0
                     ? "Every word in this pack is in your word bank."
                     : "Tap a word to add it to \(pack.name), or add the whole pack. Pictures need the internet to show here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                    ForEach(words) { entry in
                        let isAdded = existing.contains(entry, inPackNamed: pack.name)
                        Button {
                            downloader.download(entry, from: pack, into: store)
                        } label: {
                            MoreWordCell(entry: entry, isAdded: isAdded)
                        }
                        .buttonStyle(.plain)
                        .disabled(isAdded || downloader.isRunning)
                        .accessibilityLabel(entry.text)
                        .accessibilityValue(isAdded ? "Added" : "")
                        .accessibilityHint(isAdded ? "" : "Adds this word")
                    }
                }
            }
            .padding()
        }
        .navigationTitle(pack.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search \(pack.name)")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add All") {
                    downloader.download([pack], title: pack.name, into: store)
                }
                .disabled(remaining == 0 || downloader.isRunning)
            }
        }
    }
}

/// A word in a pack, with its pictogram loaded from ARASAAC.
private struct MoreWordCell: View {
    let entry: MorePictogramPack.Entry
    let isAdded: Bool

    var body: some View {
        VStack(spacing: 6) {
            AsyncImage(url: ARASAAC.imageURL(for: entry.pictogramID)) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                } else if phase.error != nil {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .padding(6)
            .frame(width: 80, height: 80)
            // Pictograms are drawn for a white page, so keep it white in Dark Mode too.
            .background(.white, in: .rect(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if isAdded {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, .green)
                        .padding(4)
                }
            }
            .opacity(isAdded ? 0.6 : 1)

            Text(entry.text)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }
}

/// Progress of the current download, with a Stop button.
private struct DownloadProgressRow: View {
    let downloader: PictogramPackDownloader

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Downloading \(downloader.title)…")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Stop", role: .cancel) {
                    downloader.cancel()
                }
                .buttonStyle(.borderless)
            }
            ProgressView(value: downloader.fractionCompleted)
                .accessibilityLabel("Download progress")
                .accessibilityValue("\(downloader.completed.formatted()) of \(downloader.total.formatted())")
            Text("\(downloader.completed.formatted()) of \(downloader.total.formatted())")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                // The progress bar already says this.
                .accessibilityHidden(true)
        }
        // Not combined into one element, so VoiceOver can still reach the Stop button.
    }
}

#Preview {
    NavigationStack {
        MoreWordsView()
    }
    .environment(WordBankStore())
}
