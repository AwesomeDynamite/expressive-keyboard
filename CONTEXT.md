# Expressive Keyboard: Context for AI Assistants

Hand-off notes for any AI coding assistant working on this project. Read this before changing anything.

## What this is

Expressive Keyboard is an AAC (augmentative and alternative communication) app plus a custom iOS keyboard. People talk by tapping word tiles with ARASAAC pictograms. Each tap types the word, and the keyboard can speak it.

- **Platforms:** iOS 18 or later. Supports iPhone, iPad, and the iPhone Duo (foldable), folded and unfolded.
- **Design:** native SwiftUI, following Apple's Human Interface Guidelines. Use Liquid Glass on iOS 26 and later (the default look), with fallbacks for iOS 18.
- **Offline first:** everything built in must work without the internet.
- **Repo:** https://github.com/AwesomeDynamite/expressive-keyboard (public, view-only license)
- **Privacy policy:** https://awesomedynamite.github.io/expressive-keyboard/PRIVACY.html (GitHub Pages, from `PRIVACY.md` on `main`)

## Rules from the owner (important)

1. **Follow Apple's Human Interface Guidelines everywhere.** Don't ignore them. Prefer system components (TabView, NavigationStack, List, searchable, confirmationDialog, toolbars) over custom ones.
2. **Don't change the keyboard extension without asking first.** That includes `AACKeyboard/KeyboardViewController.swift` and `Shared/AACKeyboardView.swift`.
3. **Don't change the pictograms or how they behave without asking**, unless the request is specifically about them.
4. **Limit changes to what was asked.** No unrelated refactors.
5. **Commit or push only when asked.**
6. **Tab layout:**
   - Normal iPhones use the bottom tab bar.
   - The iPhone Duo (folded and unfolded) uses the same TabView. The system moves it to the side, so don't override that.
   - **Only iPad** uses the sidebar (split view) layout.
7. The only email address in the app is the feedback address `ajbindas0514@gmail.com`, which the owner approved. Don't add other personal information.
8. ARASAAC pictograms are **CC BY-NC-SA 4.0**. Keep the attribution wherever pictograms are credited, and keep the app non-commercial.

## Project layout

The Xcode project file is `AAC-Keyboard.xcodeproj` (JSON-format `project.xcproj`, with synchronized folders). New files placed in a target's folder are added to that target automatically.

| Folder | Target | Contents |
| --- | --- | --- |
| `AAC-Keyboard/` | App | `ContentView` (tabs/sidebar), `WordBankView` (categories, word grid, edit mode, reorder lists, search), `EditorViews` (word/phrase/category editors), `CustomizeView` (live preview), `SettingsView` (backup, import, reset, feedback, attribution), `OnboardingView` (setup guide), `MoreWordsView` (Download More Words), `PictogramSearch` (ARASAAC search and picker), `WordBankStore` (@Observable store), `WordBankSharing` (backup file) |
| `AACKeyboard/` | Keyboard extension | `KeyboardViewController`, `Info.plist`, `PrivacyInfo.xcprivacy` |
| `Shared/` | Both | `WordBank` model, `AACKeyboardView`, `WordTile`, `PictogramView`, `WordPredictor`, `KeyboardSettings`, `KeyFeedback`, `SharedStorage` (App Group), `Compatibility` (iOS 18/26 helpers), bundled pictograms |
| `AAC-KeyboardTests/` | Unit tests | Swift Testing |
| `AAC-KeyboardUITests/` | UI tests | XCUIAutomation, class `MainScreensUITests` |

- **App Group:** `group.Alexander-Bindas.AAC-Keyboard`. The word bank and settings are shared through `SharedStorage`.
- **Default actor isolation** is MainActor.

## Helpers to reuse (in `Shared/Compatibility.swift`)

- `adaptiveGlass(...)`, `AdaptiveGlassContainer`, `adaptiveGlassButtonStyle(prominent:)`: Liquid Glass on iOS 26, material or bordered styles on iOS 18.
- `adaptiveSafeAreaBar(edge:)`: uses `safeAreaBar` on iOS 26, and `safeAreaInset` with `.bar` otherwise.
- `AdaptiveConfirmButton` and `AdaptiveCancelButton`: system checkmark and xmark buttons (`Button(role: .confirm/.cancel)` on iOS 26). Done buttons must be the blue checkmark.
- `Int.counted("word")` gives "1 word" or "3 words". **Use this in confirmationDialog and alert titles.** Those titles don't render `^[...](inflect: true)` markup and would show the raw string.

## Decisions and gotchas

- **Confirmation dialogs** go on the button or row that triggers them, so on iPad and the Duo they appear as popovers pointing at that control. "Reset Everything" is an alert.
- **Context-menu previews on word tiles** (`WordTileMenu` in `WordBankView`):
  - `.contentShape(.contextMenuPreview, ...)` must come **before** `.contextMenu`.
  - The preview is a `WordTile` sized to the measured tile.
- **Editors** track `hasChanges`. Cancel then asks "Discard your changes?", and swipe-to-dismiss is disabled while there are changes.
- **Pictogram search** (`PictogramPickerView`):
  - Local results (built-in and Download More catalog) appear instantly. ARASAAC online results follow after a 350 ms debounce.
  - Results are grouped as Best Matches and More Results.
  - Recent searches are kept, and a Suggestions list shows before typing.
  - `.searchSuggestions` completions come from local keywords plus ARASAAC's full keyword list. The list is downloaded from `https://api.arasaac.org/v1/keywords/en`, cached in Caches, and refreshed monthly.
  - The attribution line is pinned to the bottom.
- **Setup guide** (`OnboardingView`):
  - A NavigationStack with pushed pages, so it gets the system Back button and swipe-back.
  - One pinned Continue / Get Started button. No page dots.
  - Skip is in the toolbar.
  - UI test identifiers: `onboardingContinue`, `onboardingSkip`, `onboardingTestField`.
- **Category emoji** are shown in a fixed, scaled square with `minimumScaleFactor`, so wide emoji aren't clipped.
- **ARASAAC logo** (`ARASAACLogo` view in `SettingsView.swift`, asset `ARASAACLogo`) appears small above the attribution in Settings and Download More Words. It's hidden from VoiceOver.
- **App icon image** for the setup guide is the `AppIconImage` asset. It was exported from `KeyboardAppIcon.icon` with Icon Composer's `ictool`.
- **Privacy manifests:** both the app and the keyboard have `PrivacyInfo.xcprivacy`.
  - Both declare UserDefaults reasons CA92.1 and 1C8F.1.
  - The app also declares file timestamp reason C617.1.
  - Both declare no tracking and no collected data.

- **Keyboard tiles and symbol keys use non-interactive glass** (`WordTile(isInteractive: false)`). Interactive glass reacts to touches anywhere in its frame, including the part scrolled behind the bottom row, which made tiles light up when 123 or the speaker key was pressed.
- **Touch settings** (Customize › Touch): `holdDuration` uses `HoldToSelectButtonStyle` (in `KeyFeedback.swift`), and `ignoreRepeatDuration` uses `guarded(_:)` in `AACKeyboardView`. Delete is never guarded, because it repeats while held. There is also an XXL tile size.
- **The prediction bar keeps its space** whenever predictions are on, so tiles never move (AAC users rely on muscle memory).
- **Own photos:** stored like chosen pictograms in the shared container, with negative IDs (`Pictograms.isPhoto`). Saved by `WordPhotos.save` as a 300 px square. They aren't included in backups.
- **Keyboard accessibility:**
  - Dynamic Type is capped at `.xxxLarge`, with the Large Content Viewer on keys.
  - Voice Control input labels are set on the bottom keys.
  - The selected chip uses `Color.selectedChip` (accent darkened 30%) so white text passes 4.5:1.
- Settings › Other has a Privacy Policy link with the standard `hand.raised` symbol.
- **First launch:** `PrivacyAgreementView` (summary, policy link, Agree) shows before the setup guide, once. Stored in `@AppStorage("hasAgreedToPrivacyPolicy")`. `-skipOnboarding` also skips it.
- **Prediction engine** (all on device):
  - `WordPredictor`: n-grams learned from taps, plus `learnSentence` at `. ? !`, Return, or when the field empties (message sent). Skips password, email, URL, number and phone fields (`canLearnSentences` in `KeyboardViewController`) and non-word tokens.
  - `PredictionGrammar`: rules for subject–verb agreement ("he wants", "I am"), plain verbs after to/can, nouns after a/the, a/an. Makes -s verb forms that keep the base word's picture.
  - Knowledge: more built-in patterns, time-of-day greetings and meals, common words outside the bank, and iOS's supplementary lexicon (contact names, text replacements; memory only).
  - `PredictionRanker`: optional Apple Intelligence (FoundationModels, iOS 26+) reorders the top 12 candidates. Applied only if it answers within 0.7 s and the text hasn't changed. `PredictionRanker.status` checks device support; Settings › Apple Intelligence Features shows the Prediction Intelligence toggle (`useAppleIntelligence`, rainbow title), title uses `AppleIntelligenceText` (orange-to-blue rainbow shimmer, still with Reduce Motion). Unsupported hardware shows only "Apple Intelligence: Unsupported"; supported hardware on iOS 18–25 (detected by model identifier) shows only an update note. Turned off / not ready shows the disabled toggle with an explanation. Devices without it use the built-in engine.

## Testing

- **UI tests:**
  - Launch arguments: `-resetForUITests` (fresh state, shows the privacy agreement then the guide) and `-skipOnboarding` (skips both).
  - Tests cover the setup guide, adding, editing, discarding edits, deleting, resetting, and Customize.
  - Run them on a **simulator**. The test targets have no signing team, so a physical device fails to build them.
- **Unit tests** include pictogram search ranking and offline local search.

## Known open items

- Check that white text on accent-tinted glass has enough contrast, using Accessibility Inspector.
- The keyboard extension and `Shared/WordTile.swift` haven't had a full HIG or accessibility audit, because the owner must approve keyboard changes.
- The owner reported some category icons looking cut off. A fix was made (see above) but couldn't be reproduced in previews. Ask for a screenshot if it comes back.

## Licensing

- There's no license file yet; the owner removed the draft view-only license. Ask before adding one.
- The ARASAAC pictograms stay under CC BY-NC-SA 4.0.
- `PRIVACY.md` is written in the first person: the app is made by one person, not a team.
