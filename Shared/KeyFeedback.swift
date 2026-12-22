//
//  KeyFeedback.swift
//  Shared between the AAC-Keyboard app and the AACKeyboard extension.
//
//  The click and haptic tap played when a key goes down, like the system keyboard.
//  The keyboard extension supplies the real feedback; the app's preview uses the no-op default.
//

import SwiftUI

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

/// The keyboard's button style for word tiles, phrases, sentences, symbols, and category
/// chips: plays key feedback on press and smoothly swells while held, then settles back.
/// Inside a scroll view a fast tap never shows as "pressed", so a tap that wasn't seen gets
/// one smooth pulse instead, and every tap visibly moves the glass exactly once. With
/// Reduce Motion the key only brightens and dims.
struct KeyboardKeyButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        KeyboardKeyBounce(configuration: configuration)
    }
}

private struct KeyboardKeyBounce: View {
    let configuration: PrimitiveButtonStyleConfiguration
    /// Goes up by one with every tap that wasn't seen as a press, starting the pulse.
    @State private var unseenTaps = 0
    /// Whether this tap showed as pressed, so it already swelled and needs no pulse.
    @State private var sawPress = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // How much the key grows in its pulse (none with Reduce Motion).
        let swell = reduceMotion ? 0.0 : 0.05
        Button {
            if !sawPress { unseenTaps += 1 }
            sawPress = false
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(KeyboardKeyPressStyle(sawPress: $sawPress))
        .keyframeAnimator(initialValue: 0.0, trigger: unseenTaps) { content, pulse in
            content
                .scaleEffect(1 + swell * pulse)
                .brightness(0.08 * pulse)
        } keyframes: { _ in
            SpringKeyframe(1, duration: 0.12, spring: .smooth(duration: 0.12))
            SpringKeyframe(0, duration: 0.3, spring: .smooth(duration: 0.3))
        }
    }
}

/// While a key is held down it swells and brightens like Liquid Glass, then springs back.
/// (The tiles' glass isn't interactive itself; see `WordTile.isInteractive`.)
private struct KeyboardKeyPressStyle: ButtonStyle {
    @Binding var sawPress: Bool

    func makeBody(configuration: Configuration) -> some View {
        KeyboardKeyPressEffect(configuration: configuration, sawPress: $sawPress)
    }
}

private struct KeyboardKeyPressEffect: View {
    let configuration: ButtonStyleConfiguration
    @Binding var sawPress: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPressed = configuration.isPressed
        configuration.label
            .scaleEffect(isPressed && !reduceMotion ? 1.05 : 1)
            .brightness(isPressed ? 0.08 : 0)
            .opacity(isPressed && reduceMotion ? 0.75 : 1)
            // Smooth springs both ways (no overshoot), so it eases out and settles back.
            .animation(
                reduceMotion ? .easeOut(duration: 0.1) : .smooth(duration: isPressed ? 0.18 : 0.32),
                value: isPressed
            )
            .keyPressFeedback(isPressed: isPressed)
            .onChange(of: isPressed) { _, pressed in
                if pressed { sawPress = true }
            }
    }
}

// MARK: - Motor access

/// A key that types only after it's held for `duration` seconds (Customize › Touch ›
/// Hold to Select). A fill rises from the bottom while it's held, so the person can see
/// how long is left. Lifting early, or sliding away (for example to scroll), types nothing.
struct HoldToSelectButtonStyle: PrimitiveButtonStyle {
    var duration: Double
    var cornerRadius: CGFloat = WordTile.cornerRadius

    func makeBody(configuration: Configuration) -> some View {
        HoldToSelectKey(configuration: configuration, duration: duration, cornerRadius: cornerRadius)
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
        fallback: Fallback
    ) -> some View {
        if holdDuration > 0 {
            buttonStyle(HoldToSelectButtonStyle(duration: holdDuration, cornerRadius: cornerRadius))
        } else {
            buttonStyle(fallback)
        }
    }

    /// The same, for keys whose normal style is a primitive one (like `KeyboardKeyButtonStyle`).
    @ViewBuilder
    func keyboardKeyStyle<Fallback: PrimitiveButtonStyle>(
        holdDuration: Double,
        cornerRadius: CGFloat = WordTile.cornerRadius,
        fallback: Fallback
    ) -> some View {
        if holdDuration > 0 {
            buttonStyle(HoldToSelectButtonStyle(duration: holdDuration, cornerRadius: cornerRadius))
        } else {
            buttonStyle(fallback)
        }
    }
}
