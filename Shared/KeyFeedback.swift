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
            .opacity(configuration.isPressed ? 0.85 : 1)
            .keyPressFeedback(isPressed: configuration.isPressed)
    }
}
