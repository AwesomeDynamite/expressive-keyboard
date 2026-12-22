//
//  AppleIntelligenceText.swift
//  Shared between the AAC-Keyboard app and the AACKeyboard extension.
//
//  Text in the Apple Intelligence style: Apple's orange, pink, purple, and blue slowly
//  shimmering across the letters. Used for Apple Intelligence feature names in Settings
//  (shimmering the whole time) and for Apple Intelligence suggestions on the keyboard and
//  in the app (shimmering for 2 seconds, then turning into normal text).
//

import SwiftUI

struct AppleIntelligenceText: View {
    let text: Text
    /// How long to shimmer before turning into normal text, or nil to shimmer the whole time.
    var shimmerDuration: Duration?
    /// Seconds for the colors to cross the text once. Lower is faster.
    var cycle: Double = 4.5

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShimmering = true

    init(_ key: LocalizedStringKey, shimmerDuration: Duration? = nil, cycle: Double = 4.5) {
        self.text = Text(key)
        self.shimmerDuration = shimmerDuration
        self.cycle = cycle
    }

    /// Any text, such as a symbol: `Text(Image(systemName: "sparkles"))`.
    init(text: Text, shimmerDuration: Duration? = nil, cycle: Double = 4.5) {
        self.text = text
        self.shimmerDuration = shimmerDuration
        self.cycle = cycle
    }

    /// For text that isn't translated, like a generated suggestion.
    init(verbatim string: String, shimmerDuration: Duration? = nil) {
        self.text = Text(verbatim: string)
        self.shimmerDuration = shimmerDuration
    }

    /// Apple Intelligence's orange, pink, purple, and blue: darker in light mode and lighter
    /// in dark mode so the text stays readable.
    static let colors: [Color] = [
        Color(light: (0.85, 0.36, 0.05), dark: (1.0, 0.62, 0.35)),  // orange
        Color(light: (0.84, 0.17, 0.45), dark: (1.0, 0.5, 0.72)),   // pink
        Color(light: (0.55, 0.25, 0.85), dark: (0.76, 0.6, 1.0)),   // purple
        Color(light: (0.15, 0.42, 0.9), dark: (0.45, 0.7, 1.0)),    // blue
    ]

    var body: some View {
        text
            // The text keeps its layout; the colors are drawn over it and clipped to the letters.
            .foregroundStyle(isShimmering ? AnyShapeStyle(.clear) : AnyShapeStyle(.primary))
            .overlay {
                if isShimmering {
                    // With Reduce Motion the colors stay still (the clock is paused).
                    TimelineView(.animation(paused: reduceMotion)) { timeline in
                        let phase = reduceMotion ? 0 : CGFloat(
                            timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle) / cycle
                        )
                        GeometryReader { proxy in
                            // Two copies of the colors side by side, slid one width to the left
                            // and repeated, so the shimmer loops without a jump.
                            LinearGradient(
                                colors: Self.colors + Self.colors + [Self.colors[0]],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: proxy.size.width * 2)
                            .offset(x: -proxy.size.width * phase)
                        }
                    }
                    .mask(text)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .task {
                // Suggestions shimmer briefly to show they came from Apple Intelligence,
                // then settle into normal text that's easy to read.
                guard let shimmerDuration else { return }
                try? await Task.sleep(for: shimmerDuration)
                withAnimation(.easeOut(duration: 0.4)) { isShimmering = false }
            }
    }
}

/// One calm panel that stands in for something Apple Intelligence is generating: the
/// rainbow colors glowing around its edge and shimmering "Generating…" in the middle.
/// Still with Reduce Motion.
struct IntelligenceGeneratingPanel: View {
    var cornerRadius: CGFloat = 14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let gradient = AngularGradient(
                colors: AppleIntelligenceText.colors + [AppleIntelligenceText.colors[0]],
                center: .center,
                angle: .degrees(time.truncatingRemainder(dividingBy: 3) / 3 * 360)
            )
            HStack(spacing: 6) {
                AppleIntelligenceText(text: Text(Image(systemName: "sparkles")))
                AppleIntelligenceText("Generating…")
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: shape)
            .overlay {
                ZStack {
                    // A soft glow just inside the edge, and a thin bright rim.
                    shape.strokeBorder(gradient, lineWidth: 8).blur(radius: 6).clipShape(shape)
                    shape.strokeBorder(gradient, lineWidth: 2)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("On-Device AI is generating")
    }
}

/// A small "BETA" tag for Apple Intelligence features that are still in beta.
struct BetaBadge: View {
    var body: some View {
        Text("BETA")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(.secondary, lineWidth: 1))
            .accessibilityLabel("Beta")
    }
}

/// A white bubble that stands in for something Apple Intelligence is still making: a
/// shimmering picture placeholder (optional) and shimmering "Thinking…" text, with the
/// rainbow colors circling its edge. Still with Reduce Motion.
struct IntelligenceThinkingBubble: View {
    /// Whether to show a picture placeholder above the text (for word tiles and phrases).
    var showsImage = true
    var cornerRadius: CGFloat = 14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            // The edge colors turn once every 3 seconds; the picture breathes every 1.6.
            let angle = Angle.degrees(time.truncatingRemainder(dividingBy: 3) / 3 * 360)
            let pulse = reduceMotion ? 0.5 : (sin(time / 1.6 * 2 * .pi) + 1) / 2
            VStack(spacing: 6) {
                if showsImage {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AngularGradient(
                            colors: AppleIntelligenceText.colors + [AppleIntelligenceText.colors[0]],
                            center: .center,
                            angle: angle
                        ))
                        .opacity(0.25 + 0.3 * pulse)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 44, maxHeight: 44)
                }
                AppleIntelligenceText("Thinking…")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.strokeBorder(
                    AngularGradient(
                        colors: AppleIntelligenceText.colors + [AppleIntelligenceText.colors[0]],
                        center: .center,
                        angle: angle
                    ),
                    lineWidth: 2
                )
                .opacity(0.6 + 0.4 * pulse)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("On-Device AI is thinking")
    }
}

/// The Apple Intelligence glow: the rainbow colors circling the edge of a shape, with a soft
/// glow just inside it, like Siri's edge light. Still (but still colorful) with Reduce Motion.
struct AppleIntelligenceGlow<S: InsettableShape>: ViewModifier {
    let shape: S
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if isActive {
                TimelineView(.animation(paused: reduceMotion)) { timeline in
                    // One full turn every 3 seconds.
                    let turns = timeline.date.timeIntervalSinceReferenceDate / 3
                    let angle = Angle.degrees(turns.truncatingRemainder(dividingBy: 1) * 360)
                    let gradient = AngularGradient(
                        colors: AppleIntelligenceText.colors + [AppleIntelligenceText.colors[0]],
                        center: .center,
                        angle: angle
                    )
                    ZStack {
                        // A rainbow wash across the whole bubble, a bright glow inside the
                        // edge (kept inside, so scrolling rows don't clip it), and a bold rim.
                        shape.fill(gradient).opacity(0.6)
                        shape.strokeBorder(gradient, lineWidth: 18)
                            .blur(radius: 5)
                            .clipShape(shape)
                        shape.strokeBorder(gradient, lineWidth: 4)
                    }
                }
                .allowsHitTesting(false)
                .transition(.opacity)
                .accessibilityHidden(true)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: isActive)
    }
}

extension View {
    /// Adds the Apple Intelligence glow around this view while `isActive` is true.
    func appleIntelligenceGlow<S: InsettableShape>(_ isActive: Bool, in shape: S) -> some View {
        modifier(AppleIntelligenceGlow(shape: shape, isActive: isActive))
    }
}

extension Color {
    /// A color with different RGB values in light and dark mode.
    init(light: (Double, Double, Double), dark: (Double, Double, Double)) {
        self.init(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}
