//
//  WordTile.swift
//  Shared between the AAC-Keyboard app and the AACKeyboard extension.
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
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        // A fixed height keeps every row the same, so as many tiles fit as before.
        .frame(maxWidth: .infinity)
        .frame(height: settings.tileSize.height)
        .foregroundStyle(.primary)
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
        .adaptiveGlass(glass, in: .rect(cornerRadius: cornerRadius))
        .overlay {
            if settings.colorCoding, isSelected != true {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(word.kind.color.opacity(0.8), lineWidth: 2)
            }
        }
        .contentShape(.rect(cornerRadius: cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(word.text)
        // In the app, also say the word type so the color coding isn't conveyed by color alone.
        // The keyboard leaves it out to keep VoiceOver typing quick.
        .accessibilityValue(announcesKind ? word.kind.displayName : "")
    }
}
