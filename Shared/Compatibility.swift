//
//  Compatibility.swift
//  Shared between the Expressive-Keyboard app and the ExpressiveKeyboard extension.
//
//  Small wrappers around the Liquid Glass APIs (iOS 26 and later) the app uses everywhere,
//  so call sites stay short and consistent.
//

import SwiftUI

// MARK: - Glass

/// A glass surface description: `.regular`, `.tint(_:)` and `.interactive()`, like `Glass`.
struct AdaptiveGlass {
    var tint: Color?
    var isInteractive = false

    static var regular: AdaptiveGlass { AdaptiveGlass() }

    func tint(_ color: Color) -> AdaptiveGlass {
        var copy = self
        copy.tint = color
        return copy
    }

    func interactive() -> AdaptiveGlass {
        var copy = self
        copy.isInteractive = true
        return copy
    }

    var glass: Glass {
        var glass = Glass.regular
        if let tint {
            glass = glass.tint(tint)
        }
        if isInteractive {
            glass = glass.interactive()
        }
        return glass
    }
}

extension View {
    /// Liquid Glass in the given shape.
    func adaptiveGlass<S: Shape>(_ glass: AdaptiveGlass = .regular, in shape: S) -> some View {
        glassEffect(glass.glass, in: shape)
    }
}

/// Groups glass shapes so they blend together.
struct AdaptiveGlassContainer<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            content
        }
    }
}

extension View {
    /// The glass button style, or the prominent (tinted) glass style.
    @ViewBuilder
    func adaptiveGlassButtonStyle(prominent: Bool = false) -> some View {
        if prominent {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.glass)
        }
    }
}

// MARK: - Scroll edges and bars

extension View {
    /// Hides (or shows) the scroll edge effect.
    func adaptiveScrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View {
        scrollEdgeEffectHidden(hidden, for: edges)
    }

    /// Turns on the soft scroll edge effect.
    func adaptiveSoftScrollEdge(for edges: Edge.Set) -> some View {
        scrollEdgeEffectHidden(false, for: edges)
            .scrollEdgeEffectStyle(.soft, for: edges)
    }

    /// A bar pinned to a vertical edge that content scrolls under.
    func adaptiveSafeAreaBar<Bar: View>(edge: VerticalEdge, @ViewBuilder content: () -> Bar) -> some View {
        safeAreaBar(edge: edge, content: content)
    }
}

// MARK: - Toolbar spacers

/// Space between toolbar items (which also splits the glass groups).
struct AdaptiveToolbarSpacer: ToolbarContent {
    var isFlexible: Bool
    var placement: ToolbarItemPlacement

    init(_ sizing: Sizing, placement: ToolbarItemPlacement) {
        self.isFlexible = sizing == .flexible
        self.placement = placement
    }

    enum Sizing {
        case fixed, flexible
    }

    var body: some ToolbarContent {
        ToolbarSpacer(isFlexible ? .flexible : .fixed, placement: placement)
    }
}

// MARK: - Sheet buttons

/// The cancel button for sheets: the system X.
struct AdaptiveCancelButton: View {
    var action: () -> Void

    var body: some View {
        Button(role: .cancel, action: action)
    }
}

/// The confirm button for sheets: the system checkmark.
struct AdaptiveConfirmButton: View {
    /// Kept so existing call sites compile; the system checkmark has its own label.
    var title: LocalizedStringKey = "Done"
    var action: () -> Void

    var body: some View {
        Button(role: .confirm, action: action)
    }
}

// MARK: - Counts

extension Int {
    /// "1 word", "3 words". Built as plain text so it reads correctly everywhere, including
    /// alert and confirmation titles, which show `^[…](inflect: true)` markup as-is.
    nonisolated func counted(_ singular: String, plural: String? = nil) -> String {
        let noun = self == 1 ? singular : (plural ?? singular + "s")
        return "\(formatted()) \(noun)"
    }
}

extension Color {
    /// The selected chip's tint: the accent color darkened enough that its white text has
    /// at least 4.5:1 contrast (the plain accent blue is only about 3:1).
    static var selectedChip: Color {
        Color.accentColor.mix(with: .black, by: 0.3)
    }
}
