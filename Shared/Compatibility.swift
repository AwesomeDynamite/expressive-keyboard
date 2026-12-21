//
//  Compatibility.swift
//  Shared between the AAC-Keyboard app and the AACKeyboard extension.
//
//  The app is designed for Liquid Glass (iOS 26 and later) but also runs on iOS 18.
//  These helpers use the iOS 26 APIs when they're available and fall back to the
//  closest iOS 18 look (frosted materials and the standard bordered styles) otherwise.
//

import SwiftUI

// MARK: - Glass

/// A description of a glass surface that works on every supported iOS version.
/// Mirrors the parts of iOS 26's `Glass` the app uses: `.regular`, `.tint(_:)` and `.interactive()`.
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

    @available(iOS 26.0, *)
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
    /// Liquid Glass on iOS 26; a frosted, optionally tinted background on iOS 18.
    @ViewBuilder
    func adaptiveGlass<S: Shape>(_ glass: AdaptiveGlass = .regular, in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(glass.glass, in: shape)
        } else {
            background {
                ZStack {
                    shape.fill(.regularMaterial)
                    if let tint = glass.tint {
                        shape.fill(tint)
                    }
                }
            }
            .overlay {
                // A hairline edge so surfaces stay distinct on the plain iOS 18 background.
                shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
            .clipShape(shape)
        }
    }
}

/// Groups glass shapes so they blend together on iOS 26. On iOS 18 it just shows its content.
struct AdaptiveGlassContainer<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

extension View {
    /// The glass button style on iOS 26; the standard bordered style on iOS 18.
    @ViewBuilder
    func adaptiveGlassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else {
            if prominent {
                buttonStyle(.borderedProminent)
            } else {
                buttonStyle(.bordered)
            }
        }
    }
}

// MARK: - Scroll edges and bars

extension View {
    /// Hides (or shows) the iOS 26 scroll edge effect. iOS 18 has no such effect, so nothing changes there.
    @ViewBuilder
    func adaptiveScrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(hidden, for: edges)
        } else {
            self
        }
    }

    /// Turns on the soft scroll edge effect on iOS 26 (no effect on iOS 18).
    @ViewBuilder
    func adaptiveSoftScrollEdge(for edges: Edge.Set) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(false, for: edges)
                .scrollEdgeEffectStyle(.soft, for: edges)
        } else {
            self
        }
    }

    /// A bar pinned to a vertical edge that content scrolls under. Uses iOS 26's safe-area bar;
    /// on iOS 18 it's a safe-area inset on a bar material so content doesn't show through.
    @ViewBuilder
    func adaptiveSafeAreaBar<Bar: View>(edge: VerticalEdge, @ViewBuilder content: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: edge, content: content)
        } else {
            safeAreaInset(edge: edge) {
                content()
                    .background(.bar)
            }
        }
    }
}

// MARK: - Toolbar spacers

/// Space between toolbar items. On iOS 26 it's a real toolbar spacer (which also splits the
/// glass groups). On iOS 18 a flexible spacer becomes a `Spacer()` item and a fixed one is
/// left out, since iOS 18 toolbars already space their items.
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
        if #available(iOS 26.0, *) {
            ToolbarSpacer(isFlexible ? .flexible : .fixed, placement: placement)
        } else if isFlexible {
            ToolbarItem(placement: placement) {
                Spacer()
            }
        }
    }
}

// MARK: - Sheet buttons

/// The cancel button for sheets: the system X on iOS 26, the word "Cancel" on iOS 18.
struct AdaptiveCancelButton: View {
    var action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .cancel, action: action)
        } else {
            Button("Cancel", role: .cancel, action: action)
        }
    }
}

/// The confirm button for sheets: the system checkmark on iOS 26, a bold "Done" on iOS 18.
struct AdaptiveConfirmButton: View {
    var title: LocalizedStringKey = "Done"
    var action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .confirm, action: action)
        } else {
            Button(title, action: action)
                .fontWeight(.semibold)
        }
    }
}

// MARK: - Bar backgrounds on iOS 18

extension View {
    /// iOS 18 has no scroll edge blur, so a bar pinned over scrolling content (like the
    /// category chips in edit mode) needs its own background or the content shows through.
    /// On iOS 26 the system's Liquid Glass edge effect already handles this, so nothing changes.
    @ViewBuilder
    func legacyBarBackground() -> some View {
        if #available(iOS 26.0, *) {
            self
        } else {
            background(.bar)
        }
    }

    /// Keeps the navigation bar and bottom toolbar backgrounds showing on iOS 18 while `visible`
    /// is true (they're otherwise see-through until content scrolls under them).
    /// iOS 26 bars are Liquid Glass and are left alone.
    @ViewBuilder
    func legacyToolbarBackgrounds(visible: Bool) -> some View {
        if #available(iOS 26.0, *) {
            self
        } else {
            toolbarBackground(visible ? .visible : .automatic, for: .navigationBar, .bottomBar)
        }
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
