//
//  KeyFeedback.swift
//  Shared between the Expressive-Keyboard app and the ExpressiveKeyboard extension.
//
//  The click and haptic tap played when a key goes down, like the system keyboard.
//  The keyboard extension supplies the real feedback; the app's preview uses the no-op default.
//

import SwiftUI
import UIKit

/// What to play when a key is pressed.
struct KeyFeedback {
    /// The kinds of key the system keyboard gives different taps to.
    enum Kind {
        /// Word tiles, symbols, predictions, and category chips: the light "letter" tap.
        case standard
        /// Space and the other bottom-row keys (globe, 123, speak, return): a fuller tap.
        case space
        /// Delete: a crisp, sharper tap.
        case delete
    }

    var play: @MainActor (Kind) -> Void = { _ in }
}

extension EnvironmentValues {
    @Entry var keyFeedback = KeyFeedback()
}

/// Plays key feedback the moment a button is pressed down (not when it's released),
/// which is when the system keyboard clicks.
private struct KeyPressFeedbackModifier: ViewModifier {
    var isPressed: Bool
    var kind: KeyFeedback.Kind
    @Environment(\.keyFeedback) private var feedback

    func body(content: Content) -> some View {
        content
            .onChange(of: isPressed) { _, pressed in
                if pressed {
                    feedback.play(kind)
                }
            }
    }
}

extension View {
    /// Plays the keyboard's click and haptic when `isPressed` turns true.
    func keyPressFeedback(isPressed: Bool, kind: KeyFeedback.Kind = .standard) -> some View {
        modifier(KeyPressFeedbackModifier(isPressed: isPressed, kind: kind))
    }
}

/// The keyboard's button style for word tiles, phrases, sentences, and symbols, like the
/// system keyboard: the key shades the moment a finger is on it, and every tap, however
/// quick, plays one short grow-and-settle with the shade. Holding a key only shades it (it
/// doesn't grow too), so a long press and a quick tap end the same way, with one motion.
/// With Reduce Motion the key only shades.
struct KeyboardKeyButtonStyle: PrimitiveButtonStyle {
    /// The key's corner radius, so the shade matches its shape.
    var cornerRadius: CGFloat = WordTile.cornerRadius
    /// How far past the visible key a touch still counts (see `KeyHitArea`).
    var hitOutset = EdgeInsets()

    func makeBody(configuration: Configuration) -> some View {
        KeyboardKeyBounce(configuration: configuration, cornerRadius: cornerRadius, hitOutset: hitOutset)
    }
}

/// A key's touch area: its frame grown by `outset`. Like the system keyboard, the gaps
/// between keys (and the margin at the keyboard's edges) belong to the nearest key, so a
/// touch that just misses a key still presses it instead of doing nothing.
struct KeyHitArea: Shape {
    var outset: EdgeInsets

    func path(in rect: CGRect) -> Path {
        Path(CGRect(
            x: rect.minX - outset.leading,
            y: rect.minY - outset.top,
            width: rect.width + outset.leading + outset.trailing,
            height: rect.height + outset.top + outset.bottom
        ))
    }

    /// The outset for a key in a grid: half the gap on each side, so neighbors split the gap
    /// between them, and the whole margin on a side that faces the keyboard's edge.
    static func grid(column: Int, of columns: Int, gap: CGFloat, edgeMargin: CGFloat) -> EdgeInsets {
        EdgeInsets(
            top: gap / 2,
            leading: column == 0 ? edgeMargin : gap / 2,
            bottom: gap / 2,
            trailing: column == columns - 1 ? edgeMargin : gap / 2
        )
    }
}

/// The system keyboard's key shade: darker in light mode and lighter in dark mode.
/// `amount` runs from 0 (none) to 1 (full).
private struct KeyFlash: ViewModifier {
    var amount: Double
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.primary.opacity(0.14 * amount))
                .allowsHitTesting(false)
        }
    }
}

private struct KeyboardKeyBounce: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let cornerRadius: CGFloat
    let hitOutset: EdgeInsets
    /// Goes up by one with every tap, playing the tap animation. Nothing else decides
    /// whether it plays, so no tap can be missed.
    @State private var taps = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // How much the key grows (none with Reduce Motion).
        let swell = reduceMotion ? 0.0 : 0.06
        Button {
            taps += 1
            configuration.trigger()
        } label: {
            // The whole key is the touch area, whatever is under the finger (picture, words,
            // or empty glass), plus the gaps around it.
            configuration.label
                .contentShape(KeyHitArea(outset: hitOutset))
        }
        .buttonStyle(KeyboardKeyPressStyle(cornerRadius: cornerRadius))
        .contentShape(KeyHitArea(outset: hitOutset))
        .keyframeAnimator(initialValue: 0.0, trigger: taps) { content, pulse in
            content
                .modifier(KeyFlash(amount: pulse, cornerRadius: cornerRadius))
                .scaleEffect(1 + swell * pulse)
        } keyframes: { _ in
            // Up fast so it shows right away, then eases back without overshooting. A tap
            // during the animation starts it again from where it is.
            CubicKeyframe(1, duration: 0.06)
            SpringKeyframe(0, duration: 0.26, spring: .smooth(duration: 0.26))
        }
    }
}

/// While a finger is on a key it shades, like the system keyboard.
/// (The tiles' glass isn't interactive itself; see `WordTile.isInteractive`.)
private struct KeyboardKeyPressStyle: ButtonStyle {
    let cornerRadius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(KeyFlash(amount: configuration.isPressed ? 1 : 0, cornerRadius: cornerRadius))
            .keyPressFeedback(isPressed: configuration.isPressed)
    }
}

/// The category bar's chips: their own interactive Liquid Glass does the press animation,
/// so this only plays the key click and haptic.
struct KeyboardChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .keyPressFeedback(isPressed: configuration.isPressed)
    }
}

// MARK: - Motor access

/// A key that types only after it's held for `duration` seconds (Customize › Touch ›
/// Hold to Select). A fill rises from the bottom while it's held, so the person can see
/// how long is left. Lifting early, or sliding away (for example to scroll), types nothing.
struct HoldToSelectButtonStyle: PrimitiveButtonStyle {
    var duration: Double
    var cornerRadius: CGFloat = WordTile.cornerRadius
    var hitOutset = EdgeInsets()

    func makeBody(configuration: Configuration) -> some View {
        HoldToSelectKey(configuration: configuration, duration: duration, cornerRadius: cornerRadius)
            .contentShape(KeyHitArea(outset: hitOutset))
    }
}

private struct HoldToSelectKey: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let duration: Double
    let cornerRadius: CGFloat

    @State private var progress: CGFloat = 0
    @State private var isPressing = false
    /// Goes up by one with every use, so the key bounces like a tapped one.
    @State private var uses = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.keyFeedback) private var feedback

    var body: some View {
        let swell = reduceMotion ? 0.0 : 0.05
        configuration.label
            .overlay {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.4))
                        .frame(height: proxy.size.height * progress)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .clipShape(.rect(cornerRadius: cornerRadius))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .opacity(isPressing ? 0.85 : 1)
            .keyframeAnimator(initialValue: 0.0, trigger: uses) { content, pulse in
                content
                    .scaleEffect(1 + swell * pulse)
                    .brightness(0.1 * pulse)
            } keyframes: { _ in
                SpringKeyframe(1, duration: 0.12, spring: .smooth(duration: 0.12))
                SpringKeyframe(0, duration: 0.3, spring: .smooth(duration: 0.3))
            }
            .onLongPressGesture(minimumDuration: duration, maximumDistance: 12) {
                feedback.play(.standard)
                uses += 1
                configuration.trigger()
            } onPressingChanged: { pressing in
                isPressing = pressing
                if pressing {
                    progress = 0
                    withAnimation(.linear(duration: duration)) { progress = 1 }
                } else {
                    withAnimation(.easeOut(duration: 0.15)) { progress = 0 }
                }
            }
            // VoiceOver, Switch Control, and Voice Control activate the key straight away;
            // they have their own ways of avoiding accidental presses.
            .accessibilityAction { configuration.trigger() }
    }
}

extension View {
    /// The keyboard's style for word, suggestion, and symbol keys: hold-to-select when the
    /// person turned it on, otherwise `fallback` (a normal tap).
    @ViewBuilder
    func keyboardKeyStyle<Fallback: ButtonStyle>(
        holdDuration: Double,
        cornerRadius: CGFloat = WordTile.cornerRadius,
        hitOutset: EdgeInsets = EdgeInsets(),
        fallback: Fallback
    ) -> some View {
        if holdDuration > 0 {
            buttonStyle(HoldToSelectButtonStyle(duration: holdDuration, cornerRadius: cornerRadius, hitOutset: hitOutset))
        } else {
            buttonStyle(fallback)
        }
    }

    /// The same, for keys whose normal style is a primitive one (like `KeyboardKeyButtonStyle`).
    @ViewBuilder
    func keyboardKeyStyle<Fallback: PrimitiveButtonStyle>(
        holdDuration: Double,
        cornerRadius: CGFloat = WordTile.cornerRadius,
        hitOutset: EdgeInsets = EdgeInsets(),
        fallback: Fallback
    ) -> some View {
        if holdDuration > 0 {
            buttonStyle(HoldToSelectButtonStyle(duration: holdDuration, cornerRadius: cornerRadius, hitOutset: hitOutset))
        } else {
            buttonStyle(fallback)
        }
    }
}

// MARK: - Immediate touches

/// Placed inside a keyboard ScrollView, this turns off the scroll view's touch delay. By
/// default a scroll view holds back a touch for about 0.15 s to see whether it's a scroll,
/// so a quick tap never showed the key as pressed and keys felt slow. Like the system
/// keyboard, keys now react the moment a finger lands; dragging still scrolls, because the
/// scroll view still cancels the key press when the finger moves.
struct ImmediateKeyTouches: UIViewRepresentable {
    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: FinderView, context: Context) {
        uiView.updateScrollView()
    }

    final class FinderView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            updateScrollView()
        }

        /// Finds the scroll view this sits in and stops it delaying touches.
        func updateScrollView() {
            var view = superview
            while let current = view {
                if let scrollView = current as? UIScrollView {
                    scrollView.delaysContentTouches = false
                    return
                }
                view = current.superview
            }
        }
    }
}

