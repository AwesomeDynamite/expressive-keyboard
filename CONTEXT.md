# Expressive Keyboard: Context for AI Assistants

Hand-off notes for any AI coding assistant working on this project. Read this before changing anything.

## What this is

Expressive Keyboard is an AAC (augmentative and alternative communication) app plus a custom iOS keyboard. People talk by tapping word tiles with ARASAAC pictograms. Each tap types the word, and the keyboard can speak it.

- **Platforms:** iOS 26 or later (iOS 18 support was dropped). Supports iPhone, iPad, and the iPhone Duo (foldable), folded and unfolded.
- **Design:** native SwiftUI, following Apple's Human Interface Guidelines. Liquid Glass throughout; there are no iOS 18 fallback looks.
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
   - **iPad** uses the same three tabs (Word Bank, Customize, Settings), shown as iPadOS's floating tab bar at the top (the owner chose this on Dec 25, 2026, replacing the Customize/Settings buttons pinned under the sidebar). The Word Bank tab keeps its category sidebar (split view) on iPad and the unfolded Duo.
7. The only email address in the app is the feedback address `ajbindas0514@gmail.com`, which the owner approved. Don't add other personal information.
8. ARASAAC pictograms are **CC BY-NC-SA 4.0**. Keep the attribution wherever pictograms are credited, and keep the app non-commercial.

## Project layout

The Xcode project file is `AAC-Keyboard.xcodeproj` (JSON-format `project.xcproj`, with synchronized folders). New files placed in a target's folder are added to that target automatically.

| Folder | Target | Contents |
| --- | --- | --- |
| `AAC-Keyboard/` | App | `ContentView` (tabs, toast), `WordBankView` (categories, word grid, edit mode, reorder lists, search), `EditorViews` (word/phrase/category editors), `CustomizeView` (live preview), `SettingsView` (backup, import, On-Device AI and Reset subpages, support links incl. GitHub, attribution), `OnboardingView` (setup guide), `MoreWordsView` (Download More Words), `PictogramSearch` (ARASAAC search and picker), `WordBankStore` (@Observable store), `WordBankSharing` (backup file) |
| `AACKeyboard/` | Keyboard extension | `KeyboardViewController`, `Info.plist`, `PrivacyInfo.xcprivacy` |
| `Shared/` | Both | `WordBank` model, `AACKeyboardView`, `WordTile`, `PictogramView`, `WordPredictor`, `KeyboardSettings`, `KeyFeedback`, `SharedStorage` (App Group), `Compatibility` (Liquid Glass helpers), bundled pictograms |
| `AAC-KeyboardTests/` | Unit tests | Swift Testing |
| `AAC-KeyboardUITests/` | UI tests | XCUIAutomation, class `MainScreensUITests` |

- **App Group:** `group.Alexander-Bindas.AAC-Keyboard`. The word bank and settings are shared through `SharedStorage`.
- **Default actor isolation** is MainActor.

## Helpers to reuse (in `Shared/Compatibility.swift`)

- `adaptiveGlass(...)`, `AdaptiveGlassContainer`, `adaptiveGlassButtonStyle(prominent:)`: thin wrappers around `glassEffect`, `GlassEffectContainer`, and the glass button styles (the names are kept from when iOS 18 was supported).
- `adaptiveSafeAreaBar(edge:)`: `safeAreaBar`.
- `AdaptiveConfirmButton` and `AdaptiveCancelButton`: system checkmark and xmark buttons (`Button(role: .confirm/.cancel)`). Done buttons must be the blue checkmark.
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
- **Settings layout** (reorganized Dec 25, 2026 to match Customize): inline title, every row is a `SettingsRow` (tinted icon, title in `Color.primary`, optional gray value, ↗ arrow for rows that leave the app). Sections:
  - **Keyboard:** Keyboard Setup Guide, On-Device AI (a subpage, `OnDeviceAISettingsView`, with value "N On"/"Off"/"Unavailable"/"Unsupported"; its sparkles icon uses the onboarding `GlowingSymbol` gradient glow), Language. Footer: "More languages coming soon!"
  - **Word Bank:** Back Up or Share, Import, Download More Words.
  - **Support:** Request a Feature, Report a Bug, Source Code on GitHub (`SettingsView.sourceCodeURL`, https://github.com/AwesomeDynamite/expressive-keyboard), Privacy Policy (`hand.raised`).
  - **Reset:** a subpage (`ResetSettingsView`, link id `resetLink`) with each reset, then Reset Everything in its own section. The footer holds the ARASAAC logo and attribution.
- **First launch:** `PrivacyAgreementView` (summary, policy link, Agree) shows before the setup guide, once. Stored in `@AppStorage("hasAgreedToPrivacyPolicy")`. `-skipOnboarding` also skips it.
- **Prediction engine** (all on device):
  - `WordPredictor`: n-grams learned from taps, plus `learnSentence` at `. ? !`, Return, or when the field empties (message sent). Skips password, email, URL, number and phone fields (`canLearnSentences` in `KeyboardViewController`) and non-word tokens.
  - `PredictionGrammar`: rules for subject–verb agreement ("he wants", "I am"), plain verbs after to/can, nouns after a/the, a/an. Makes -s verb forms that keep the base word's picture.
  - Knowledge: more built-in patterns, time-of-day greetings and meals, common words outside the bank, and iOS's supplementary lexicon (contact names, text replacements; memory only).
  - `PredictionRanker`: optional Apple Intelligence (FoundationModels) reorders the top 12 candidates. The bar waits up to 1.2 s for it (showing a loading shimmer), then shows the words once. For speed and accuracy, `PredictionRanker.prepare()` makes and prewarms the next `LanguageModelSession` ahead of time (when the keyboard appears and after each ranking), the instructions have rules and worked examples, and the prompt includes the earlier text before the current sentence as context. `PredictionRanker.status` checks device support; Settings › On-Device AI shows the Prediction Intelligence toggle (`useAppleIntelligence`, rainbow title), title uses `AppleIntelligenceText` (orange-to-blue rainbow shimmer, still with Reduce Motion). Unsupported hardware shows only "On-Device AI: Unsupported"; supported hardware on iOS 18–25 (detected by model identifier) shows only an update note. Turned off / not ready shows the disabled toggles with an explanation.
- **On-Device AI features** (shown to people as "On-Device AI", never "Apple Intelligence" as a feature name, per App Store rules; only described as "powered by on-device models via Apple Intelligence". No beta labels anywhere: the features are no longer in beta (the unused `BetaBadge` view was removed). Onboarding says "Some features may generate unexpected results." `Shared/IntelligenceFeatures.swift`, all on device, only when `PredictionRanker.isSupported`):
  - Support: `PredictionRanker.status` returns `.notSupported` for any iPhone/iPad whose hardware lacks Apple Intelligence, even on iOS 26 (the simulator reports the Mac's model as available for every simulated device).
  - Keyboard: an Intelligence chip (sparkle plus the word "Intelligence", for a bigger, clearer target; VoiceOver label "Intelligence") at the start of the category bar (`showsIntelligenceButton`, shown when Prediction Intelligence or Sentence Intelligence is on) opens the On-Device AI page (`isShowingIntelligence`): a disclaimer at the top on a soft background ("On-Device AI can make mistakes. Check suggestions before you send them."), then Phrase Intelligence (header, then `intelligentWords` tiles), then the Sentence Intelligence section at the bottom. Every tile has a picture: bank pictogram, else `BuiltInPictograms.suggestionID` (bundled IDs plus `predictionIDs`, trying base forms and dropping filler words), else ARASAAC's pictogram from the bundled keyword index `ARASAACKeywords.json` (`onlineID`), downloaded by `QuickPictures` with Full Access while the page is open and kept in memory only, else an emoji (`suggestionEmoji`, 💬 last). While Apple Intelligence works, one `IntelligenceGeneratingPanel` (glowing edge, shimmering "Generating…") stands in for each section (`isThinkingSentences`, `isRankingSuggestions`). The chip glows (`appleIntelligenceGlow`) only while sentences are ready, if Glow When Ready (`showsIntelligenceGlow`, a sub-setting of Sentence Intelligence) is on. The suggestion bar shows only predicted words (one loading shimmer while Prediction Intelligence ranks, never a reshuffle; `rankedCache`).
  - *Sentence Intelligence* (`useQuickWording`): after a 1 s pause with 2+ words, up to 3 polished sentences with no periods or commas (`withoutPeriodsOrCommas`; ? and ! stay), preferring the wording in `WordPredictor.recentSentences` (last 15 sent sentences, stored in the keyboard's UserDefaults, cleared by Reset Predictions or Reset Sentence Intelligence). The prompt includes few-shot examples, rules (use every key word, keep point of view, questions stay questions), and the earlier text before the current sentence as context. It thinks in two steps: `Model.sentences` returns `SentenceOptions`, whose `meaning` field (what the person most likely wants to say) is generated before the 4 draft sentences; then `Model.review` proofreads them with greedy sampling (`SentenceReview`: each sentence corrected for grammar, with `makesSense`), dropping nonsense (6 s + 5 s time limits; if the review times out the drafts are used). Local checks then drop doubled words (`hasRepeatedWord`) and sentences that lost the typed words (`usesKeyWords`: other forms allowed, one reworded word only with 4+ key words), and add a missing question mark (`withQuestionMark`). Tested on the real on-device model on the Mac (about 3–5 s per request). Tapping replaces the current sentence; tapping another right after replaces the whole earlier choice (`lastInsertedSentence`).
  - Reply suggestions were removed.
  - *Phrase Playground* (`usePhrasePlayground`, `PhrasePlayground.swift`): an Image Playground–style full-screen view (`PhrasePlaygroundView`). Opened from the Phrases (+) menu (`NewPhraseButton`: Create a Phrase / Phrase Playground) and from the new word editor (seeded with the word). Generate Ideas makes 8 ideas (`PhraseIdea` text + emoji). While they're made, each idea has its own placeholder card (`PhrasePlaceholderCard`: Liquid Glass with a purple On-Device AI tint so the page's colors show through, a glowing white "Generating" and a shimmering sparkles icon via `symbolEffect(.variableColor)`; no per-frame redraw; `placeholderCount`), and soft On-Device AI colors fill the whole page background (`IntelligenceBackgroundGlow(isActive:)`: one blurred cloud per color, each flattened once and drifting between spots at its own pace while the whole glow turns every 9 s; it's always in the view and fades in over 0.8 s and out over 1.8 s instead of appearing and vanishing; still with Reduce Motion). Then each placeholder slowly fades (0.7 s) into its idea in the same place, about 0.28 s apart (`revealedCount`; placeholders are identified by position so the rest stay put). Every prompt sent (or Generate Ideas) is a new topic like a new chat (`startNewTopic`): earlier ideas are cleared except the ones already picked, which carry over to the top of the new list still picked, the field empties, the list scrolls to the top, and an "Ideas for “…”" heading shows. More ideas on the same topic come only from the More Ideas button at the end, whose label shimmers the whole time (`AppleIntelligenceText(cycle: 2.2)`; `cycle` sets the shimmer speed, default 4.5 s). Each batch passes its number within the topic (`topicBatch`) as `round` to `IntelligenceFeatures.phraseIdeas`, which steers it toward a different kind of phrase about the same topic (`phraseAngles`: questions, feelings, requests, opinions, polite talk, news, plans), tells the model what was already suggested and saved (up to 60), drops any idea matching a saved or shown phrase even if written differently (`IntelligenceFeatures.phraseKey` ignores capitals, accents, punctuation, and spacing; Add uses it too so nothing is saved twice), asks for a few extra, and tries once more from another angle if most were repeats (scrolling never generates on its own); a round that finds nothing shows "No more ideas for this topic". Below the prompt bar, on a glass background so it stays readable over the cards: "On-Device AI can generate unexpected results, check phrases before you add them." Idea cards are interactive Liquid Glass. Tapping one picks it (checkmark and tinted border; tap again to let it go); there's no tray or counter at the top, only the Add button's count; Add saves them as phrases; Close asks "Discard everything?" (dialog attached to the ✕) if there's work. On iPhone Duo folded like a book, cards use two columns around the fold and the text and prompt stay beside it (`verticalDivisionFrame`, `BesideFold`).
  - Onboarding has an "On-Device AI" page (only where supported): "Powered by on-device models via Apple Intelligence", the three toggles with glowing gradient icons (`GlowingSymbol`, breathing glow, still with Reduce Motion) and plain titles, and "Some features may generate unexpected results. You can change them any time in Settings › On-Device AI."
  - Settings › On-Device AI footer: "They run privately on your device using Apple Intelligence, and nothing is sent anywhere. Suggestions shimmer briefly when generated." and "Suggest more On-Device AI features! Open to suggestions."
  - All shimmer and glow animations use `TimelineView(.animation(paused: reduceMotion))`, so they stop with Reduce Motion.
  - Not run against the real model yet; prompts are in `IntelligenceFeatures.Model`. Devices without it use the built-in engine.
- **Size defaults** (`KeyboardSettings.defaults(for:)`): iPhone Large/360 pt, iPhone Duo Extra Large (detected from the window's inactive division region on first launch), iPad Extra Large/480 pt. iPad's height slider goes to 1000 pt (`padHeightRange`); the keyboard keeps it at least 160 pt shorter than the screen.
- **Word bank repeats** (built-in version 6): words can repeat across categories where context needs them (a hand-picked list: question words in Core, want/need/help in Actions, fish in Animals, orange in Colors, can in Drinks…). Repeats with another meaning carry their own `pictogramID` (bundled). `mergeNewBuiltInWords` adds `builtInRepeatedWords` to categories missing them. Download More (`MorePictograms.json`) now has every ARASAAC pictogram except sexual/violent ones and plain redraws, keeping distinct meanings; "added" is checked per category and by pictogram (`WordBank.downloadedIndex`).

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

- Settings › Reset also shows Reset Prediction Intelligence (clears the keyboard's `rankedCache` via `SharedStorage.requestPredictionIntelligenceReset`) and Reset Sentence Intelligence (clears `recentSentences` via `requestSentenceIntelligenceReset`), each only while that feature is on and Apple Intelligence is available.
- Keyboard touch and feedback:
  - Hit targets: the suggestion bar always has three equal slots (`suggestionSlots`), each a full third wide and the bar's full 48 pt height from the keyboard's top edge (no padding above the bar); slots use `KeyboardKeyButtonStyle(cornerRadius: 10)` like the word keys, so the whole slot shades on press and every quick tap flashes; slots are identified by position (no `.id(word.id)`), so a tap isn't cancelled when Prediction Intelligence swaps the words mid-tap; category chips and the sparkle chip have 44 pt tap areas that reach into the gaps above and below (`chipHitSlop`, offset by negative padding so the layout doesn't grow); symbol keys are 44 pt tall.
  - `KeyboardKeyButtonStyle` is a `PrimitiveButtonStyle`, like the system keyboard: the key shades while a finger is on it (`KeyFlash`: a `Color.primary` overlay at up to 14%, darker in light mode and lighter in dark, matching the key's `cornerRadius`), and every tap, however quick, plays one grow-and-settle with the shade (`keyframeAnimator` on a `taps` counter: 6% in 0.06 s, then a smooth 0.26 s settle; a tap mid-animation restarts it). Holding only shades (no grow), so there's never a second motion. Nothing decides whether a tap animates (an earlier hold-time check could go stale and skip taps). The whole key is the touch area (`contentShape`). With Reduce Motion it only shades. Used by tiles, phrases, sentences, and symbols; Hold to Select keys pulse too. The word grid, On-Device AI page, and symbols page contain `ImmediateKeyTouches`, which turns off their scroll view's `delaysContentTouches`, so keys react the instant a finger lands (dragging still scrolls). Category chips and the sparkle chip use no custom animation: `KeyboardChipButtonStyle` only plays the click/haptic and the chips' interactive Liquid Glass animates the press The word, Phrase Intelligence, and symbol grids are not in a glass container: inside `GlassEffectContainer` the container draws the glass, so a scaled key's glass grew and merged with its neighbor while its picture and words stayed put.
  - Spamming keys: suggestion refreshes are combined (`updateSuggestions` waits 60 ms and cancels the previous; `refreshSuggestions` does the work). Scoring next words (~17 ms per pass) used to run three times on the main thread after every tap, freezing the keys' tap animations; now `WordPredictor.nextWords(for:in:)` does one pass for both the bar and the On-Device AI candidates in a detached background task (completions of a partly typed word stay on the main thread for `UITextChecker`), and the controller only writes state that changed (`setIfChanged`) so the keyboard doesn't redraw for nothing. Prediction Intelligence waits for a 350 ms pause in tapping before asking the model (`rankingPause`; the loading shimmer shows meanwhile, cached answers still show at once): starting a model request on every tap in a quick run kept the device busy and the tap animations stuttered or didn't show, and `learnSentence` skips empty or repeated sentences (`lastLearnedSentence`), so tapping "." over and over no longer saves to disk each time.

## Favorites, Recently Added, Recently Deleted (app only)

- **Toast** (`AppToast`, `WordBankStore.toast`/`show(_:)`, shown by `ToastOverlay` in ContentView.swift): a centered Liquid Glass card with an icon and message for 2.2 s, a little side-to-side shake and symbol bounce (none with Reduce Motion), a haptic (`.success` for added/recovered, `.impact` for removed/deleted), and a VoiceOver announcement. It never blocks touches. Messages: "Added to Favorites", "Removed from Favorites", "Moved to Recently Deleted", "Recovered". `setFavorite` only shows one when the value actually changes (editors call it on every save).
- **Star badge:** `WordTile(isFavorite:)` shows a small yellow star in the top-leading corner in the app's grids (VoiceOver value "Favorite"). The keyboard doesn't pass it.
- **Recently Deleted / Recently Added** (sidebar rows under Favorites and Phrases in the top section, `RecentlyDeletedView`, `RecentlyAddedView`): Recently Deleted keeps items 30 days (`WordBankStore.recentDays`, max 500); Recently Added keeps them a week (`recentlyAddedDays`, max 50, `recentlyAddedLimit`). Both are stored in the app's own `UserDefaults.standard` (`RecentItemsStorage`), never in the word bank, so they aren't in backups/shared banks and the keyboard never loads them. Every delete path in the store records `DeletedWord` (word, category ID/name/emoji, or nil for a phrase); moving a word between categories doesn't. Tap a deleted tile for `DeletedItemSheet` (medium sheet showing the tile, where it was, days left, Recover / Delete Now): Recover (back into its category, or one with the same name, or a recreated one; favorites come back since `favoriteIDs` keeps the ID) or Delete Now (final, no second confirmation); touch and hold for Recover / Delete Now; More menu has Recover All / Delete All. Recently Added's touch-and-hold menu has Edit, Favorite, and Delete (moves it to Recently Deleted). Recently Added lists words added by Download More Words, the word editor, and saved phrases (incl. Phrase Playground), newest first; Clear empties the list only. Reset Everything clears both.
- **Phrases in the app** use `WordGrid(growsToFitText: true)`: same tile width and gaps as words (no wider tiles), laid out in a non-lazy `Grid` so a row grows to its longest phrase (`WordTile(growsToFitText:)`: fixed picture size, full text, at least the normal tile height). The keyboard's phrase tiles are unchanged.

## Keyboard touch areas (no dead zones)

- Like the system keyboard, every key's touch area covers half the gap to each neighbor, and keys at the keyboard's left and right edges reach the screen edge (`KeyHitArea` in KeyFeedback.swift, `KeyHitArea.grid(column:of:gap:edgeMargin:)`; `hitOutset` on `KeyboardKeyButtonStyle`, `HoldToSelectButtonStyle`, and `keyboardKeyStyle`). The word grid, Intelligence page, and symbols page compute their column count, so the outer columns know they're at the edge (symbols use counted flexible columns, 40–64 pt, instead of an adaptive grid). Their scroll views, the suggestion bar, and the category bar extend into the keyboard's side margins (`.padding(.horizontal, -spacing)`, content inset back), since a scroll view only receives touches inside its own bounds. Bottom-row keys (`KeyButtonStyle(reachesEdge:gap:)`) cover half the gaps, the gap below, and the edge margin for the end keys (globe or 123, return or hide-keyboard).
- `KeyboardViewController.viewDidAppear` sets `delaysTouchesBegan = false` on the window's gesture recognizers: iOS otherwise holds back touches near the screen's side edges (for system edge gestures), which made edge keys slow or dead, worst on iPad.
- Phrase Intelligence (the Intelligence page's predicted-word tiles) is part of Prediction Intelligence: hidden, with `intelligentWords` empty, when `useAppleIntelligence` is off. The page closes if neither Prediction nor Sentence Intelligence is on.
- **Download progress** (`MoreWordsView.swift`): App Store–style `DownloadProgressCircle`, a ring that fills with a stop square (tap to stop). On a clean finish, `PictogramPackDownloader.isShowingDone` turns it into a green circle whose checkmark draws in (`.symbolEffect(.drawOn)`; fades with Reduce Motion) for 1.6 s, with one `.sensoryFeedback(.success)` on `MoreWordsView`. A single tapped word shows the circle on its own tile (`singleWord`). Stopped or failed downloads skip the checkmark.
- **Suggestion bar taps** (`SuggestionBar` in `AACKeyboardView.swift`): like the system keyboard, the bar is three equal thirds and one UIKit view (`SuggestionTouchArea`, plain `touchesBegan/Moved/Ended/Cancelled`, no SwiftUI gesture arbitration) covers the whole bar plus the gap below it; if iOS cancels a touch for its own gestures, a quick (< 0.6 s), barely-moved (< 12 pt) touch still counts as a tap; the third under the finger shades, and lifting inside the bar picks that third's word, wherever in the third the touch is. Sliding off cancels. Hold to Select is honored by timing the touch; Ignore Repeated Taps via `guarded`. Each word is still its own accessibility element with an action. While Prediction Intelligence ranks, the bar is empty with the original rainbow `SuggestionLoadingShimmer` (controller unchanged: 350 ms pause, 1.2 s limit).
- **Word grid removals:** tiles use `.glassEffectTransition(.materialize)` plus a scale/opacity transition. The default matched-geometry glass morph smeared a removed tile into its neighbor and left its border behind. Recently Deleted's sheet runs Recover/Delete Now in `onDismiss`, after the sheet has slid away.
- **Category swipe-to-delete:** the swipe Delete is `.tint(.red)`, not `role: .destructive` (that role makes List slide the row away before the confirmation is answered), and the "Delete “X”?" alert lives once on the sidebar List (`categoryPendingDeletion`), not on each row, where it often failed to present while the swipe closed.
