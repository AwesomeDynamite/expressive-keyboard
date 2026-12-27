# Expressive Keyboard

An AAC (augmentative and alternative communication) app and custom keyboard for iPhone and iPad. Expressive Keyboard lets people talk by tapping words and pictures. Each tap types a word, and the keyboard can say it out loud. It works in any app and offline.

## Features

- **Words with pictures.** Nearly 2,000 everyday words with [ARASAAC](https://arasaac.org) pictograms, sorted into color-coded categories (Core, People, Actions, Feelings, and more).
- **Speaks out loud.** Hear each word as you tap it, or the whole sentence at once.
- **Favorites and phrases.** Keep the words and sentences you use most right at the front.
- **Word predictions.** Grammatically correct next-word suggestions that learn how you talk, on your device. Uses Apple Intelligence on supported devices and a built-in engine everywhere else.
- **Your own words.** Add words and pick a picture by searching all of ARASAAC, with search suggestions as you type.
- **Download More Words.** Add thousands more pictograms by topic.
- **Customize.** Change button size, pictures, labels, colors, haptics, and the speaking voice, with a live preview.
- **Back up and share.** Save your word bank to Files or send it to a family member, teacher, or therapist.
- **Works offline.** Everything built in works without the internet.
- **Private.** Nothing you type leaves your device. See the [privacy policy](PRIVACY.md).
- **Native design.** Built with SwiftUI and Liquid Glass, and support for VoiceOver and Dynamic Type.

## Requirements

- iOS 26 or later, on iPhone and iPad
- Xcode 26 or later to build

## Project layout

| Folder | What's in it |
| --- | --- |
| `Expressive-Keyboard/` | The app: Word Bank, Customize, Settings, setup guide, and pictogram search |
| `ExpressiveKeyboard/` | The keyboard extension |
| `Shared/` | Code and data used by both: the word bank, keyboard view, word tiles, predictions, settings, and bundled pictograms |
| `Expressive-KeyboardTests/` | Unit tests (Swift Testing) |
| `Expressive-KeyboardUITests/` | UI tests (XCUIAutomation) |

## Building

1. Open `Expressive-Keyboard.xcodeproj` in Xcode.
2. For both the **Expressive-Keyboard** and **ExpressiveKeyboard** targets, choose your team under **Signing & Capabilities**. If you change the bundle identifiers, also update the App Group (used to share the word bank between the app and the keyboard) in both targets and in `Shared/SharedStorage.swift`.
3. Choose the **Expressive-Keyboard** scheme and run it on a simulator or device.
4. Follow the setup guide in the app to add the keyboard in **Settings › General › Keyboard › Keyboards**. Turn on **Allow Full Access** for speech and haptics.

## Privacy

Expressive Keyboard doesn't collect, store, or share personal information, and it has no analytics, ads, or tracking. Read the full [privacy policy](https://awesomedynamite.github.io/expressive-keyboard/PRIVACY.html).

## Feedback

Use **Request a Feature** or **Report a Bug** in the app's Settings, or [open an issue](https://github.com/AwesomeDynamite/expressive-keyboard/issues).

## Credits and license

Made by Alexander Bindas with the help of Claude Code and now Codex.
Made for Absegami High School

Pictographic symbols are the property of the Government of Aragón and were created by Sergio Palao for [ARASAAC](https://arasaac.org), which distributes them under the [Creative Commons BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) license. Because of this, Expressive Keyboard is non-commercial, and any use of the pictograms must give the same credit and share under the same license.

