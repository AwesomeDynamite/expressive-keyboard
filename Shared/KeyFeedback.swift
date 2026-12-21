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

/// A plain button style (no highlight of its own) that plays key feedback on press.
/// Used for keyboard buttons that draw their own look, like word tiles and category chips.
struct KeyboardKeyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // A pressed key dims and shrinks slightly, so it's clear which one is down.
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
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
    @Environment(\.keyFeedback) private var feedback

    var body: some View {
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
            .onLongPressGesture(minimumDuration: duration, maximumDistance: 12) {
                feedback.play(.standard)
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
}
