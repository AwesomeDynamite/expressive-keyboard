//
//  PictogramView.swift
//  Shared between the Expressive-Keyboard app and the ExpressiveKeyboard extension.
//
//  Shows a word's ARASAAC pictogram, or its emoji when it doesn't have one
//  (for example a custom word the person added).
//

import SwiftUI
import UIKit

/// Finds the pictogram to show for a word. Everything here works offline: pictograms are
/// either bundled with the app or were saved to the shared container when they were chosen.
nonisolated enum Pictograms {
    /// Every pictogram ID that ships in the asset catalog.
    static let bundledIDs = BuiltInPictograms.allIDs

    /// Pictograms loaded from the shared container, kept so scrolling doesn't re-read files.
    /// (NSCache is thread-safe.)
    nonisolated(unsafe) private static let cache = NSCache<NSNumber, UIImage>()

    /// The pictogram ID to show for a word, or `nil` for none.
    /// - Parameters:
    ///   - text: The word, used to find a matching built-in pictogram.
    ///   - chosenID: The word's `pictogramID` (`nil` automatic, `0` none, otherwise a picked one).
    static func resolvedID(text: String, chosenID: Int?) -> Int? {
        switch chosenID {
        case 0:
            return nil
        case let id? where isAvailable(id):
            return id
        default:
            // Automatic, or a picked pictogram whose file hasn't been downloaded on this
            // device yet (e.g. right after importing a backup): use the built-in match.
            return BuiltInPictograms.id(for: text)
        }
    }

    /// Whether an ID is the person's own photo rather than an ARASAAC pictogram.
    /// Photos use negative IDs so they never clash with ARASAAC's and are never downloaded.
    static func isPhoto(_ id: Int) -> Bool {
        id < 0
    }

    /// Whether the pictogram can be shown right now without the internet.
    static func isAvailable(_ id: Int) -> Bool {
        bundledIDs.contains(id) || cache.object(forKey: id as NSNumber) != nil || SharedStorage.hasSavedPictogram(id)
    }

    /// Keeps a pictogram in memory only (it's gone when the keyboard or app closes).
    static func keepTemporarily(_ image: UIImage, for id: Int) {
        cache.setObject(image, forKey: id as NSNumber)
    }

    /// The image for an available pictogram.
    static func image(for id: Int) -> Image? {
        if bundledIDs.contains(id) {
            return Image("arasaac_\(id)")
        }
        if let cached = cache.object(forKey: id as NSNumber) {
            return Image(uiImage: cached)
        }
        guard let uiImage = UIImage(contentsOfFile: SharedStorage.pictogramURL(for: id).path()) else {
            return nil
        }
        cache.setObject(uiImage, forKey: id as NSNumber)
        return Image(uiImage: uiImage)
    }
}

/// A word's picture: its pictogram if it has one, otherwise its emoji.
struct PictogramView: View {
    /// The word or category name, used to find its pictogram.
    let text: String
    /// Shown when there's no pictogram for `text`.
    let fallbackSymbol: String
    /// Height (and width) of the picture.
    let size: CGFloat
    /// The word's chosen pictogram, if any (see `AACWord.pictogramID`).
    var pictogramID: Int? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let id = Pictograms.resolvedID(text: text, chosenID: pictogramID),
           Pictograms.isPhoto(id),
           let image = Pictograms.image(for: id) {
            // The person's own photo fills a rounded square, without the pictograms' white card.
            image
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: size * 0.18, style: .continuous))
                .accessibilityHidden(true)
        } else if let id = Pictograms.resolvedID(text: text, chosenID: pictogramID),
           let image = Pictograms.image(for: id) {
            image
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .padding(colorScheme == .dark ? size * 0.06 : 0)
                .frame(width: size, height: size)
                // Pictograms are drawn for a white page; in Dark Mode a white card keeps
                // their black outlines visible.
                .background {
                    if colorScheme == .dark {
                        RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
                            .fill(.white)
                    }
                }
                .accessibilityHidden(true)
        } else if !fallbackSymbol.isEmpty {
            Text(fallbackSymbol)
                .font(.system(size: size * 0.8))
                .frame(height: size)
                .accessibilityHidden(true)
        }
    }
}

extension PictogramView {
    /// The picture for a word or phrase, honoring a pictogram the person chose.
    init(word: AACWord, size: CGFloat) {
        self.init(text: word.text, fallbackSymbol: word.symbol, size: size, pictogramID: word.pictogramID)
    }
}

nonisolated extension AACWord {
    /// The pictogram this word shows, if any.
    var resolvedPictogramID: Int? {
        Pictograms.resolvedID(text: text, chosenID: pictogramID)
    }

    /// Whether this word has a picture to show (a pictogram or an emoji).
    var hasPicture: Bool {
        resolvedPictogramID != nil || !symbol.isEmpty
    }
}

/// ARASAAC pictures for the keyboard's Prediction Intelligence tiles that aren't bundled with the
/// app. They're downloaded from ARASAAC only while those tiles are on screen, kept in memory,
/// and never saved, so they're gone when the keyboard closes.
nonisolated enum QuickPictures {
    /// No disk cache, cookies, or stored data. Gives up quickly on a bad connection, since
    /// the words wait for their pictures (they show an emoji instead).
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        return URLSession(configuration: configuration)
    }()

    /// Makes pictogram `id` available to show; returns whether it is.
    static func load(_ id: Int) async -> Bool {
        if Pictograms.isAvailable(id) { return true }
        guard let url = URL(string: "https://static.arasaac.org/pictograms/\(id)/\(id)_300.png"),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: data) else { return false }
        // Tiles are small; a smaller copy keeps the keyboard's memory use low.
        let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 150, height: 150)) ?? image
        Pictograms.keepTemporarily(small, for: id)
        return true
    }

    /// ARASAAC's best pictogram for `term` from its online search, skipping ones flagged
    /// sexual or violent (like the bundled keyword list). Only the search word is sent.
    static func searchID(for term: String) async -> Int? {
        // A slash would be read as another path component.
        let term = term.replacing("/", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty,
              let url = URL(string: "https://api.arasaac.org/v1/pictograms/en/search")?.appending(path: term),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let results = try? JSONDecoder().decode([SearchResult].self, from: data) else { return nil }
        return results.first { $0.sex != true && $0.violence != true }?.id
    }

    private struct SearchResult: Decodable {
        let id: Int
        let sex: Bool?
        let violence: Bool?

        private enum CodingKeys: String, CodingKey {
            case id = "_id"
            case sex, violence
        }
    }
}
