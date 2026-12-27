//
//  KeyboardGuideViews.swift
//  Expressive-Keyboard
//
//  Two pages of the setup guide: a labeled diagram of the keyboard (for iPhone or iPad),
//  and how to get around the app on this device.
//

import SwiftUI

// MARK: - Keyboard diagram

/// The kind of device the app is running on, as far as the keyboard's keys go. The keyboard
/// shows the globe key itself only where iOS doesn't put one below it (iPad and iPhones with
/// a Home button, and iPhone Duo), and a Hide Keyboard key only on iPad. The setup guide's diagram and the
/// Customize preview both use this, so they match the real keyboard on this device.
enum KeyboardGuidePlatform {
    /// An iPhone with Face ID: the globe sits below the keyboard.
    case iPhone
    /// An iPhone with a Home button (like iPhone SE): the globe key is on the keyboard.
    case iPhoneWithHomeButton
    /// iPhone Duo, folded or unfolded: the globe key is on the keyboard.
    case iPhoneDuo
    case iPad

    static var current: Self {
        if UIDevice.current.userInterfaceIdiom == .pad { return .iPad }
        // Remembered by ContentView the first time the app sees the fold. Folded, the Duo's
        // outer screen is still wider (466 pt) than any other iPhone (440 pt at most).
        if UserDefaults.standard.bool(forKey: "deviceHasFoldingDisplay") { return .iPhoneDuo }
        if let screen = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.screen }).first,
           min(screen.bounds.width, screen.bounds.height) >= 460 {
            return .iPhoneDuo
        }
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        // No home indicator at the bottom of the screen means a Home button.
        if let window, window.safeAreaInsets.bottom == 0 { return .iPhoneWithHomeButton }
        return .iPhone
    }

    /// Whether the keyboard has its own globe (next keyboard) key on this device.
    var showsGlobeKey: Bool { self != .iPhone }
    /// Whether the keyboard has a Hide Keyboard key on this device.
    var showsDismissKey: Bool { self == .iPad }

    var name: String {
        switch self {
        case .iPhone, .iPhoneWithHomeButton: "iPhone"
        case .iPhoneDuo: "iPhone Duo"
        case .iPad: "iPad"
        }
    }

    /// The SF Symbol of this device: an iPhone or iPad with or without a Home button, or the
    /// iPhone Duo open or closed (`isUnfolded`). The Duo symbols are new in iOS 27.2; before
    /// that it shows the plain iPhone.
    func symbolName(isUnfolded: Bool) -> String {
        switch self {
        case .iPhone:
            return "iphone"
        case .iPhoneWithHomeButton:
            return "iphone.homebutton"
        case .iPhoneDuo:
            let duo = isUnfolded ? "iphone.duo.open.portrait" : "iphone.duo"
            return UIImage(systemName: duo) != nil ? duo : "iphone"
        case .iPad:
            // No home indicator at the bottom of the screen means a Home button.
            let window = UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }
                .first
            return window?.safeAreaInsets.bottom == 0 ? "ipad.homebutton" : "ipad"
        }
    }
}

/// One numbered part of the keyboard, shown on the diagram and explained below it.
private struct KeyboardPart: Identifiable {
    enum Kind { case suggestions, categories, words, key(String), text(String), space }
    let number: Int
    let kind: Kind
    let title: String
    let text: String
    var id: Int { number }
}

/// "How the Keyboard Works": a drawing of this device's keyboard with numbered badges, then
/// what each numbered part does.
struct KeyboardGuideDiagram: View {
    var platform: KeyboardGuidePlatform = .current
    /// Mentions the Intelligence button where On-Device AI can work.
    var showsIntelligence = false

    private var parts: [KeyboardPart] {
        var parts: [KeyboardPart] = [
            KeyboardPart(number: 1, kind: .suggestions, title: "Suggestions",
                         text: "Words that might come next. Tap one to add it."),
            KeyboardPart(number: 2, kind: .categories, title: "Categories",
                         text: showsIntelligence
                            ? "Favorites, Phrases, and your categories. Swipe sideways for more. The ✨ Intelligence button at the start appears when On-Device AI is on."
                            : "Favorites, Phrases, and your categories. Swipe sideways for more."),
            KeyboardPart(number: 3, kind: .words, title: "Words",
                         text: "Tap a word to type it. If speaking is on, you'll hear it too."),
        ]
        var keys: [(KeyboardPart.Kind, String, String)] = []
        if platform.showsGlobeKey {
            keys.append((.key("globe"), "Next Keyboard", "Switches to your other keyboards."))
        }
        keys += [
            (.text("123"), "Numbers and Symbols", "Shows punctuation, numbers, and symbols. Tap ABC to go back to words."),
            (.key("speaker.wave.2.fill"), "Speaking On or Off", "Turns speaking each word on or off."),
            (.space, "Space", "Adds a space."),
            (.key("text.bubble.fill"), "Speak Sentence", "Says everything you've typed out loud."),
            (.key("delete.left"), "Delete", "Deletes the last word. Hold it to keep deleting."),
            (.key("return"), "Return", "Starts a new line, or sends in some apps."),
        ]
        if platform.showsDismissKey {
            keys.append((.key("keyboard.chevron.compact.down"), "Hide Keyboard", "Puts the keyboard away."))
        }
        for (kind, title, text) in keys {
            parts.append(KeyboardPart(number: parts.count + 1, kind: kind, title: title, text: text))
        }
        return parts
    }

    var body: some View {
        VStack(spacing: 20) {
            drawing
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Diagram of the keyboard on \(platform.name). Each numbered part is explained below.")

            VStack(alignment: .leading, spacing: 16) {
                ForEach(parts) { part in
                    legendRow(part)
                }
            }

            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    /// A note under the legend about what's different on this device.
    private var note: String? {
        switch platform {
        case .iPhone:
            "Switch keyboards with the globe button below the keyboard."
        case .iPhoneWithHomeButton:
            nil
        case .iPhoneDuo:
            "The inner and outer screens can each have their own keyboard height and button size in Customize."
        case .iPad:
            nil
        }
    }

    // MARK: Drawing

    private var drawing: some View {
        VStack(spacing: 8) {
            // 1. Suggestions
            HStack(spacing: 0) {
                ForEach(Array(["I", "want", "help"].enumerated()), id: \.offset) { index, word in
                    if index > 0 { Divider().frame(height: 18) }
                    Text(word)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 6)
            .diagramBadge(1)

            // 2. Categories
            HStack(spacing: 6) {
                chip("⭐", "Favorites", isSelected: true)
                chip("🗣️", "Phrases")
                chip("🍎", "Food")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .diagramBadge(2)

            // 3. Words
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    tile("🙋", "I", .yellow)
                    tile("❤️", "like", .green)
                    tile("🍕", "pizza", .orange)
                    tile("👍", "yes", .pink)
                }
                GridRow {
                    tile("🏃", "go", .green)
                    tile("🏠", "home", .orange)
                    tile("😊", "happy", .blue)
                    tile("❓", "what", .purple)
                }
            }
            .diagramBadge(3)

            // Bottom row
            bottomRow
        }
        .padding(10)
        .background(Color(.systemGray5), in: .rect(cornerRadius: 22, style: .continuous))
        .frame(maxWidth: platform == .iPad ? .infinity : 380)
    }

    private var bottomRow: some View {
        let keyParts = parts.filter {
            switch $0.kind {
            case .key, .text, .space: true
            default: false
            }
        }
        let spaceIndex = keyParts.firstIndex { if case .space = $0.kind { true } else { false } } ?? 0
        return HStack(spacing: 5) {
            ForEach(keyParts) { part in
                keyCap(part)
                    .frame(maxWidth: keyParts.firstIndex { $0.id == part.id } == spaceIndex ? .infinity : nil)
            }
        }
        .padding(.top, 6)
    }

    private func keyCap(_ part: KeyboardPart) -> some View {
        Group {
            switch part.kind {
            case .key(let symbol):
                Image(systemName: symbol)
                    .frame(minWidth: 22)
            case .text(let text):
                Text(text).font(.caption.weight(.semibold))
                    .fixedSize()
            case .space:
                Text("space").font(.caption)
                    .frame(maxWidth: .infinity)
            default:
                EmptyView()
            }
        }
        .font(.footnote)
        .padding(.horizontal, 6)
        .frame(height: 34)
        .background(Color(.systemBackground), in: .rect(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .top) {
            NumberBadge(number: part.number, size: 18)
                .offset(y: -11)
        }
    }

    private func chip(_ emoji: String, _ name: String, isSelected: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(emoji)
            Text(name)
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.systemBackground)), in: .capsule)
    }

    private func tile(_ emoji: String, _ word: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(emoji).font(.title3)
            Text(word).font(.caption2.weight(.medium))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(color.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(color.opacity(0.7), lineWidth: 1.5)
        }
    }

    // MARK: Legend

    private func legendRow(_ part: KeyboardPart) -> some View {
        HStack(alignment: .top, spacing: 14) {
            NumberBadge(number: part.number, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(part.title)
                    .font(.headline)
                Text(part.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A numbered circle that ties a part of the diagram to its explanation.
private struct NumberBadge: View {
    let number: Int
    let size: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        Text("\(number)")
            .font(.system(size: size * 0.55 * min(scale, 1.4), weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size * min(scale, 1.4), height: size * min(scale, 1.4))
            .background(.tint, in: .circle)
            .accessibilityLabel("\(number).")
    }
}

private extension View {
    /// Puts a numbered badge at the leading edge of a diagram row.
    func diagramBadge(_ number: Int) -> some View {
        padding(.leading, 26)
            .overlay(alignment: .leading) {
                NumberBadge(number: number, size: 20)
            }
    }
}

// MARK: - Getting around the app

/// How the app is laid out on this device: tabs along the bottom on iPhone, one sidebar on
/// a full-width iPad (see ContentView).
struct AppNavigationGuide: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var usesSidebar: Bool {
        horizontalSizeClass == .regular && UIDevice.current.userInterfaceIdiom == .pad
    }

    /// Whether this is the iPhone Duo open on its big inner screen (600 pt or more on its short
    /// side, like the keyboard checks; the outer screen is 466 pt). Folding or unfolding
    /// changes the size class, which redraws this page with the other text.
    private var isOpenDuo: Bool {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen }
            .first
        return screen.map { min($0.bounds.width, $0.bounds.height) >= 600 } ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if KeyboardGuidePlatform.current == .iPhoneDuo {
                duoRows
            } else if usesSidebar {
                FeatureRow(symbol: "sidebar.left", title: "The sidebar", text: "Everything is in the sidebar on the left: Customize and Settings at the top, then Favorites, Phrases, and your categories. Tap one to open it on the right.")
                FeatureRow(symbol: "magnifyingglass", title: "Search", text: "Use the search field at the top of the sidebar to find any word. If it's not there, add it right from the search.")
                FeatureRow(symbol: "pencil.circle.fill", title: "Edit", text: "Tap Edit at the top of the sidebar to delete or reorder categories, and to select words. While editing, the words jiggle: drag one to move it.")
                FeatureRow(symbol: "folder.badge.plus", title: "New categories", text: "Tap the folder button at the top of the sidebar to make a category.")
                FeatureRow(symbol: "clock.fill", title: "Recently Added and Deleted", text: "These appear in the sidebar when there's something in them. Recover deleted words from Recently Deleted.")
            } else {
                FeatureRow(symbol: "square.grid.2x2.fill", title: "Word Bank", text: "The first tab at the bottom. Your Favorites, Phrases, and categories. Tap a category to see its words.")
                FeatureRow(symbol: "magnifyingglass", title: "Search", text: "Pull down in Word Bank to search for any word. If it's not there, add it right from the search.")
                FeatureRow(symbol: "pencil.circle.fill", title: "Edit", text: "Tap Edit to select words to move or delete. While editing, the words jiggle: drag one to put it in a new place.")
                FeatureRow(symbol: "keyboard.badge.ellipsis.fill", title: "Customize", text: "The second tab. Button size, pictures, colors, sounds, and the voice, with a live preview.")
                FeatureRow(symbol: "gearshape.fill", title: "Settings", text: "The third tab. On-Device AI, backing up and sharing your words, help, and this guide.")
            }
            FeatureRow(symbol: "hand.tap.fill", title: "Touch and hold", text: "Touch and hold a word for more, like Add to Favorites, Edit, or Move To.")
        }
    }

    /// The iPhone Duo: the tabs run down the side of the screen, and open, the categories
    /// stay beside their words.
    @ViewBuilder
    private var duoRows: some View {
        // Reading the size class redraws this when the Duo is folded or unfolded.
        let isOpen = horizontalSizeClass != nil && isOpenDuo
        let duoSymbol = KeyboardGuidePlatform.iPhoneDuo.symbolName(isUnfolded: isOpen)
        if isOpen {
            FeatureRow(symbol: "rectangle.split.2x1.fill", title: "Side by side", text: "Your Favorites, Phrases, and categories are on the left, and the words of the one you pick are on the right.")
            FeatureRow(symbol: "magnifyingglass", title: "Search", text: "Use the search field at the top of the list on the left to find any word. If it's not there, add it right from the search.")
            FeatureRow(symbol: "pencil.circle.fill", title: "Edit", text: "Tap Edit above the list to delete or reorder categories, and to select words. While editing, the words jiggle: drag one to move it.")
        } else {
            FeatureRow(symbol: "square.grid.2x2.fill", title: "Word Bank", text: "The first tab. Your Favorites, Phrases, and categories. Tap a category to see its words.")
            FeatureRow(symbol: "magnifyingglass", title: "Search", text: "Use the search field at the top of Word Bank to find any word. If it's not there, add it right from the search.")
            FeatureRow(symbol: "pencil.circle.fill", title: "Edit", text: "Tap Edit to delete or reorder categories. In a category, tap Edit to select words. While editing, the words jiggle: drag one to move it.")
        }
        FeatureRow(symbol: "folder.badge.plus", title: "New categories", text: "Tap the folder button next to Edit to make a category.")
        FeatureRow(symbol: duoSymbol, title: "The tabs", text: "Word Bank, Customize, and Settings are in the tabs along the side of the screen. Customize has button size, pictures, colors, sounds, and the voice; Settings has On-Device AI, backups, help, and this guide.")
        FeatureRow(symbol: "clock.fill", title: "Recently Added and Deleted", text: "These appear in the Word Bank list when there's something in them. Recover deleted words from Recently Deleted.")
        if !isOpen {
            FeatureRow(symbol: KeyboardGuidePlatform.iPhoneDuo.symbolName(isUnfolded: true), title: "Open it up", text: "Unfold your iPhone Duo to see your categories and their words side by side.")
        }
    }
}

#Preview("Keyboard Diagram") {
    ScrollView {
        KeyboardGuideDiagram(showsIntelligence: true)
            .padding()
    }
}

#Preview("Getting Around") {
    AppNavigationGuide()
        .padding()
}
