//
//  WordTile.swift
//  Shared between the Expressive-Keyboard app and the ExpressiveKeyboard extension.
//

import SwiftUI

/// A single AAC word tile: a symbol and label on Liquid Glass, tinted by word type.
struct WordTile: View {
    let word: AACWord
    let settings: KeyboardSettings
    /// When set, the tile is being picked in the app's edit mode: shows a checkmark circle
    /// and, if selected, an accent border. `nil` (the keyboard) shows neither.
    var isSelected: Bool? = nil
    /// Whether VoiceOver also reads the word type (on in the app, off in the keyboard).
    var announcesKind = false
    /// Whether the glass reacts to touches itself. The keyboard turns this off: interactive
    /// glass responds anywhere in the tile's frame, even the part scrolled out of view behind
    /// the bottom row, so pressing a key there lit up the tile too.
    var isInteractive = true
    /// Shows a small star in the corner (the app marks favorites this way; the keyboard doesn't).
    var isFavorite = false
    /// Instead of shrinking long text to fit, the tile grows taller to show all of it, never
    /// shorter than a word tile. The app's Phrases use this, so phrases are laid out like
    /// words with the same widths and gaps. The keyboard keeps every tile the same height.
    var growsToFitText = false
    /// Off while the app's tiles jiggle to be rearranged: Liquid Glass doesn't turn with a
    /// rotated tile (it smeared into a blurry double outline), so a solid fill stands in.
    /// The keyboard always uses glass.
    var usesGlass = true

    static let cornerRadius: CGFloat = 14
    private var cornerRadius: CGFloat { Self.cornerRadius }

    private var showsLabel: Bool {
        // Always show the label if there's no symbol to look at.
        settings.showLabels || !settings.showSymbols || !word.hasPicture
    }

    private var glass: AdaptiveGlass {
        var glass = AdaptiveGlass.regular
        if settings.colorCoding {
            glass = glass.tint(word.kind.color.opacity(0.35))
        }
        glass.isInteractive = isInteractive
        return glass
    }

    var body: some View {
        content
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .modifier(TileHeight(height: settings.tileSize.height, growsToFitText: growsToFitText))
            .foregroundStyle(.primary)
            .overlay(alignment: .topLeading) {
                if isFavorite {
                    Image(systemName: "star.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.yellow)
                        .shadow(color: .black.opacity(0.35), radius: 1)
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
            .tileDecorations(
                word: word,
                settings: settings,
                isSelected: isSelected,
                glass: usesGlass ? glass : nil,
                cornerRadius: cornerRadius
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(word.text)
            // In the app, also say the word type so the color coding isn't conveyed by color alone.
            // The keyboard leaves it out to keep VoiceOver typing quick.
            .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        var parts: [String] = []
        if isFavorite { parts.append(String(localized: "Favorite")) }
        if announcesKind { parts.append(word.kind.displayName) }
        return parts.joined(separator: ", ")
    }

    /// The picture and label.
    @ViewBuilder
    private var content: some View {
        if growsToFitText {
            VStack(spacing: 1) {
                if settings.showSymbols, word.hasPicture {
                    // The same size every time, so long phrases don't change the picture.
                    let size = settings.tileSize.height * 0.6
                    PictogramView(word: word, size: size)
                        .frame(height: size)
                }
                if showsLabel {
                    Text(word.text)
                        .font(settings.tileSize.labelFont.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            fixedContent
        }
    }

    private var fixedContent: some View {
        VStack(spacing: 1) {
            if settings.showSymbols, word.hasPicture {
                // The picture takes all the room the label leaves, so it's as big as the tile
                // allows without the tile growing (which would mean fewer tiles on screen).
                GeometryReader { proxy in
                    PictogramView(word: word, size: min(proxy.size.width, proxy.size.height))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            if showsLabel {
                Text(word.text)
                    .font(settings.tileSize.labelFont.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center)
                    // The label is sized first; the picture fills what's left.
                    .layoutPriority(1)
            }
        }
    }
}

/// A word tile's height: fixed, so every row is the same and as many tiles fit as before,
/// or (when growing to fit its text) at least that tall and as tall as its row.
private struct TileHeight: ViewModifier {
    let height: CGFloat
    let growsToFitText: Bool

    func body(content: Content) -> some View {
        if growsToFitText {
            content
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
        } else {
            content
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
    }
}

private extension View {
    /// The checkmark, selection border, glass, and color-coding border.
    func tileDecorations(
        word: AACWord,
        settings: KeyboardSettings,
        isSelected: Bool?,
        glass: AdaptiveGlass?,
        cornerRadius: CGFloat
    ) -> some View {
        self
            // The checkmark sits inside the glass so the glass doesn't wash it out.
            .overlay(alignment: .topTrailing) {
                if let isSelected {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white : Color.secondary, Color.accentColor)
                        .background(Circle().fill(isSelected ? Color.white : Color.clear).padding(3))
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if isSelected == true {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
            .modifier(TileBackground(word: word, settings: settings, glass: glass, cornerRadius: cornerRadius))
            .overlay {
                if settings.colorCoding, isSelected != true {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(word.kind.color.opacity(0.8), lineWidth: 2)
                }
            }
            .contentShape(.rect(cornerRadius: cornerRadius))
    }
}

/// The tile's glass, or (when `glass` is nil) a solid fill in the same colors.
private struct TileBackground: ViewModifier {
    let word: AACWord
    let settings: KeyboardSettings
    let glass: AdaptiveGlass?
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if let glass {
            content.adaptiveGlass(glass, in: .rect(cornerRadius: cornerRadius))
        } else {
            content.background {
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                shape
                    .fill(Color(.secondarySystemGroupedBackground))
                    .overlay {
                        if settings.colorCoding {
                            shape.fill(word.kind.color.opacity(0.3))
                        }
                    }
                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
            }
        }
    }
}
