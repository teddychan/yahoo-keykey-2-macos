# Caps Lock switches between Chinese and English

**Date:** 2026-12-12
**Issues:** [#203](https://github.com/teddychan/yahoo-keykey-2-macos/issues/203) (switch input methods with
Caps Lock), [#205](https://github.com/teddychan/yahoo-keykey-2-macos/issues/205) (the 中/英 key does nothing)
**Status:** Approved 2026-12-12: product took the recommended answer on all five product
questions, and design approved the Settings row. **Revised the same day after the original Yahoo! KeyKey
for Mac: a 臨時英數 setting, on by default; the Caps Lock switch stays off by default (see "Revision: the original Yahoo! KeyKey for Mac" at the
end, and [docs/shift-and-caps-lock.md](../../shift-and-caps-lock.md) for every combination).** Built in the
same PR.
**Target version:** the next minor version after 2.20.2 (a new feature bumps Y).

## Problem

In the original Yahoo! KeyKey, Caps Lock switched between Chinese and English: light on, you typed English;
light off, you were back in 速成 or 倉頡. KeyKey 2 doesn't do this. Today Caps Lock only sets the case of the
letter that 臨時英數 types (Shift + a letter: lowercase with Caps Lock off, uppercase with it on). To type a run
of English, a user has to change input source with ⌃Space or the menu bar.

macOS has its own option, "Use the Caps Lock key to switch to and from ABC". The #203 reporter can't use it with
KeyKey 2. #205 asks the same thing from the keyboard side: on Taiwanese Apple keyboards the Caps Lock key is
printed 中/英, and in KeyKey 2 it does nothing beyond setting case.

## Goal

One opt-in setting: **設定… ▸ 一般 ▸ 輸入 ▸ 以 Caps Lock（中／英）鍵切換中英文**. With it on, the Caps Lock state is
the mode: light on means English, light off means Chinese. The input source never changes, so the menu bar,
the active 倉頡/速成/注音/拼音 method and every other setting stay as they are. With it off (the default),
nothing changes for anyone.

## What we learned from the July design (commit 04f289e)

On 6 July, commit 30ba71d added a lasting 中/英 mode. A tap of a configurable key (Right Shift by default, or a
recorded combination such as ⇧Space) flipped it, with a shortcut recorder in Settings, a 英文輸入 menu item and
an in-memory `SharedResources.englishMode` flag shared by every controller. The same evening, 04f289e removed
it (about 350 lines) as the wrong model for 臨時英數, which in classic KeyKey is momentary: Shift + a letter
types one English letter, then you are back in Chinese.

What we keep from it:

- **flagsChanged is the way in.** It asked IMK for `flagsChanged` as well as `keyDown` in
  `recognizedEvents`, and it handled `flagsChanged` at the very top of `handle(_:client:)`, always returning
  false so the app still sees the modifier. This design does the same.
- **Commit before switching.** Its toggle committed the composition, cleared 聯想 and hid the window first.
  This design does the same, by the rules that later features settled on (below).
- **Caps Lock key code 57.** `ShortcutSpec.Modifier.capsLock` already mapped key code 57 (kVK_CapsLock) to
  `.capsLock`.

What we don't repeat:

- **No Shift tap.** A tap of Right Shift collides with every Shift feature added since: 臨時英數, Shift + 1–9
  for 聯想, Shift + Space for a full-width space. Caps Lock is a separate key that is already a toggle and has
  its own light, so no tap detection or arming is needed.
- **No stored mode.** The July flag lived in memory and could disagree with what the user saw. Here the mode
  is read from the Caps Lock state carried by each key event, so it can't drift from the light.
- **No shortcut recorder.** The key is Caps Lock, full stop.
- **No blanket pass-through.** July's English mode returned false for every key. With Caps Lock on, that would
  type ALL CAPS, because macOS applies Caps Lock to the letters the app receives, and on a Mac Shift does not
  undo Caps Lock. So letters are typed by KeyKey (below).

## Behaviour with the setting on

### Pressing Caps Lock (light turns on: Chinese → English)

| State when Caps Lock is pressed | Result |
| --- | --- |
| Idle | Nothing visible. The next keys are English. |
| Composing in 倉頡 or 速成, candidates on screen | Commits the first candidate of the page on screen, then English. No 聯想 is offered. |
| Composing in 倉頡 with Space holding the list (重碼時，空白鍵先不出字, `ambiguousCodeSpaceHoldEnabled`) | Same: the first candidate of the page on screen is committed, as typing the next radical does. |
| Composing in 速成 or 倉頡 `*` before Space has confirmed the strokes (以空白鍵確認字根) | Same: the first candidate of the page on screen is committed. |
| Composing in 注音 | Commits the first candidate of the page on screen. |
| Composing in 拼音 or 智慧選字 注音 | Commits the whole phrase as shown, with each word's current choice. (Unlike Return, it never picks a 智慧注音 candidate highlighted with the arrows.) |
| Composing with no candidates (a code that matches nothing) | Whatever focus loss does today: `commitCurrent`, which commits what the engine returns. |
| 聯想 suggestions on screen | Dismisses them. Nothing is inserted. |

These are the rules that 臨時英數 and Shift + Space already follow (`selectFirstCandidateOnScreen()` then
`commitCurrent(to:)`, or `clearAssociations()`), so the character typed is one the user can see. The window is
always hidden afterwards. The press itself is handed back to the app (`return false`).

### Pressing Caps Lock again (light turns off: English → Chinese)

Nothing is composing in English mode, so there is nothing to finish. The next keys go to the active input
method as before.

### Typing while the light is on (English mode)

| Key | Result |
| --- | --- |
| A letter a–z | KeyKey types it in lowercase. |
| Shift + a letter | KeyKey types it in uppercase. |
| Digits, punctuation, Space, Shift + Space, Return, Tab, Delete, arrows, Esc | Handed to the app untouched (`return false`): half-width, as on the ABC keyboard. |
| ⌥ + a key | Handed to the app untouched, so ⌥ characters work as on ABC. |
| ⌘ or ⌃ + a key | Handed to the app, as today, after anything still composing is finished. |

English mode is plain half-width English. 全形標點, 臨時英數, Shift + Space 全形空白, 聯想 and every engine are
skipped. A full-width English mode (全形英數) is out of scope.

**Why KeyKey types the letters.** If KeyKey handed letters to the app, the app would apply Caps Lock and type
capitals, and Shift wouldn't give lowercase back (on a Mac, Caps Lock + Shift + a is still `A`). So KeyKey
inserts the letter itself with `insertText`, lowercase, or uppercase when Shift is held, as 臨時英數 already
does. The result is what ABC types with Caps Lock off. The other choice, Windows style (ALL CAPS, Shift for
lowercase), is listed under open questions.

### Caps Lock light, and how to type capitals

- **The light is the mode indicator.** KeyKey never sets or clears Caps Lock. The user's press toggles it and
  the hardware lights it. Light on = English, light off = Chinese.
- **Capitals in English mode:** hold Shift. A run of capitals means holding Shift. There is no "real" Caps Lock
  while KeyKey is the input source and the setting is on, which is the main reason the setting is off by
  default.
- **Capitals in Chinese mode:** 臨時英數 keeps its rule (case follows Caps Lock). With the setting on, Chinese
  mode always has Caps Lock off, so Shift + a letter types lowercase. See open questions.
- **Other input sources** are unaffected. Caps Lock is system-wide, so a user who switches to ABC with the light
  on gets capitals there, as usual.

### First press, login, and switching input sources

- The mode is read from each key event's modifier flags (`event.modifierFlags.contains(.capsLock)`), never
  stored. Whatever the light shows is the mode, including right after login, after waking from sleep, after
  switching apps, and after switching between 倉頡, 速成, 注音 and 拼音.
- Caps Lock is normally off after a restart, so KeyKey starts in Chinese and the first press switches to
  English. *(Believed, not checked: macOS clears the Caps Lock state at startup and keeps it across lock and
  sleep.)*
- Switching to KeyKey from another input source with the light on starts KeyKey in English. That is
  deliberate: the light says English, and KeyKey cannot turn the light off without IOKit access it doesn't
  have (below). The hint text says so.
- Apple keyboards ignore a very short Caps Lock tap (the built-in Caps Lock delay), so a too-quick tap does
  nothing. That is macOS behaviour, the same as in any app.

### Interaction with existing features

| Feature | With this setting on |
| --- | --- |
| 臨時英數 (Shift + letter in Chinese) | Unchanged. Case still follows Caps Lock, which in Chinese mode is always off. |
| Shift + Space 全形空白 | Works in Chinese mode as today. In English mode Shift + Space goes to the app as a plain space. |
| 重碼時，空白鍵先不出字 (PR 202) | A Caps Lock press commits the held list's first candidate on screen. The auto-repeats of a Space still held down stay swallowed (that check runs before everything else in `handle`, and still does). The next fresh Space in English mode goes to the app. |
| 以空白鍵確認字根 | A Caps Lock press commits the first candidate on screen, confirmed or not, as 臨時英數 does. |
| 聯想 | A Caps Lock press dismisses suggestions. English mode never offers 聯想. |
| Adaptive candidate order | Commits made by a Caps Lock press count like any other commit. Letters typed in English mode count nothing. |
| 輸出簡體字 | Applies to the committed Chinese text as usual. It doesn't apply to English letters. |
| Secure input (password fields) | Unchanged. macOS doesn't route keys to an input method there. |
| Keyboard remappers (Caps Lock as Control, Escape or Hyper) | A remapped Caps Lock no longer sends Caps Lock, so the setting does nothing. Users of remappers won't turn it on. |

### macOS's own "Use the Caps Lock key to switch to and from ABC"

- **Why it doesn't work with KeyKey today.** macOS shows this option under Keyboard ▸ Text Input ▸ Input
  Sources ▸ Edit only when a non-Latin input source that supports it is enabled
  ([Apple: Mac User Guide, change input source settings](https://support.apple.com/guide/mac-help/mchl84525d76)).
  Third-party input methods opt in with the undocumented Info.plist key `TICapsLockLanguageSwitchCapable`
  (true). Without it the checkbox doesn't appear for them, according to developers in the
  [Apple Developer Forums thread 71279](https://developer.apple.com/forums/thread/71279), and other third-party
  Chinese input methods ship it (hallelujahIM's Info.plist, for one). KeyKey's Info.plist doesn't declare it,
  which matches what #203 reports. *(Known behaviour from third-party input methods; Apple doesn't document
  the key.)*
- **If the system option is on anyway** (the user enabled it while Apple 注音 or 拼音 was installed):
  - *Expected (to be checked during verification):* because KeyKey doesn't declare the capability, macOS
    leaves Caps Lock alone while KeyKey is active, so it acts as a plain Caps Lock and this setting works.
  - *If verification shows macOS still switches input source on a short press:* macOS takes the short press
    and KeyKey loses focus, which already commits any composition safely (`deactivateServer`). Only a long
    press reaches KeyKey as Caps Lock. Nothing is dropped or stranded. Then the hint gets a sentence telling
    the user to turn one of the two off.
- **Declaring `TICapsLockLanguageSwitchCapable` is not part of this spec.** It would make the macOS option
  available with KeyKey, which is the literal request in #203. It would also make the two features compete
  for the same key. See open questions.

## Whether it is an option, and its default

It is an option. **Recommended default: off.**

- Every recent key option has shipped off so existing users see no change (Shift + Space, 以空白鍵確認字根,
  重碼時空白鍵先不出字, 顯示字根開頭相同的字). This one changes the meaning of a key people already use.
- It takes away Caps Lock as a way to type capitals, both for runs of capitals and for 臨時英數's uppercase,
  while KeyKey is active.
- Users who remap Caps Lock, or who use macOS's own Caps Lock switch with Apple's input methods, would get a
  surprise on update.
- Off by default costs discoverability. To make up for it: a What's New entry, the Settings hint, and replies on
  #203 and #205 pointing at the setting.

The case for on: it is what original KeyKey users expect, and it is the only reason to enable the setting
that #203 and #205 ask for. A new-installs-only default would need first-run detection that KeyKey doesn't
have today. Not recommended.

## Settings UI

One Toggle with a hint in **一般 ▸ 輸入**, right after **Shift + 空白鍵輸入全形空白**, its nearest relative (a
key that changes what the keyboard types). It uses the same `DragonSection` / `Toggle` /
`.dragonAnnotation(...)` pattern as its neighbours, so DragonKit draws it and no new control is needed. No input
menu item: the menu's quick-toggle zone is fixed at four toggles, and this one is set once rather than flipped
while typing.

```text
一般
┌ 輸入 ──────────────────────────────────────────────────────────────────┐
│  輸出簡體字                                                    (  ○) │
│  全形標點                                                      (●  ) │
│  Shift + 空白鍵輸入全形空白                                    (  ○) │
│    套用於倉頡、速成、注音與拼音：按 Shift + 空白鍵會輸入一個全形空白…    │
│  以 Caps Lock（中／英）鍵切換中英文                            (  ○) │  ← new, off
│    Caps Lock 亮燈時輸入英文，熄燈時回到中文。開啟後，輸入大寫字母      │
│    要按住 Shift。切換到 KeyKey 時若 Caps Lock 已亮燈，會從英文開始。   │
│  聯想字詞                                                      (●  ) │
│  聯想只顯示接續字                                              (  ○) │
│  …                                                                    │
└────────────────────────────────────────────────────────────────────────┘
```

Final strings (approved 2026-12-12; the zh-Hant text is used exactly, full-width brackets and slash
included, and the other 7 locales translate it in the same plain style):

- `keykey.general.capsLockSwitch`
  - zh-Hant: 以 Caps Lock（中／英）鍵切換中英文
  - en: Caps Lock (the 中/英 key) switches between Chinese and English
- `keykey.general.capsLockSwitchHint`
  - zh-Hant: Caps Lock 亮燈時輸入英文，熄燈時回到中文。開啟後，輸入大寫字母要按住 Shift。切換到 KeyKey 時若
    Caps Lock 已亮燈，會從英文開始。
  - en: With the Caps Lock light on, you type English; turn it off to go back to Chinese. With this on, hold
    Shift to type a capital letter. If Caps Lock is already on when you switch to KeyKey, you start in
    English.

No new visual elements, so nothing for Liquid Glass beyond what DragonKit already draws. The menu-bar icon
doesn't change for English mode: an input mode's icon comes from Info.plist, and English isn't a mode. The
Caps Lock light, and the Caps Lock indicator macOS shows near the text cursor, carry the state. *(macOS 14
and later show that indicator; check that it still appears on macOS 27.)*

## Design

- **`Preferences.capsLockSwitchEnabled`**: key `capsLockSwitchEnabled`, registered default `false`, read live so
  the toggle applies on the next key with no restart. Forwarded by `SettingsModel.capsLockSwitch` (a plain
  toggle, so a computed forwarder is fine), and added to the restore-tested keys like
  `shiftSpaceFullWidthSpaceEnabled`.
- **`CapsLockSwitch`** (in `App/KeyEventPolicy.swift`, which the SwiftPM test target compiles): one pure
  routing decision that `InputController` only executes, as `AmbiguousSpaceHold` is for Space (PR 202).
  - `recognizedEvents`: `[.keyDown, .flagsChanged]`. `InputController.recognizedEvents` returns it. It is
    always both, not only with the setting on, because IMK may ask once per session and the setting can change
    in between.
  - `route(_ event: NSEvent, enabled: Bool) -> Action`, reading only `type`, `keyCode` and `modifierFlags`
    for a flagsChanged:
    - flagsChanged with key code 57, the setting on and `.capsLock` now set → `.finishThenPass`;
      every other flagsChanged (Caps Lock off, Shift, ⌃, ⌥, ⌘, or the setting off) → `.pass`.
    - keyDown with the setting off or `.capsLock` clear → `.route` (handle() goes on exactly as before).
    - keyDown in English mode: a–z with no ⌃⌥⌘ → `.finishThenInsert(letter)`, lowercase, uppercase with
      Shift; anything else → `.finishThenPass`.
    - any other event type → `.pass`.
- **`InputController.handle(_:client:)`**:
  1. **First branch**, before anything that reads `characters`, `charactersIgnoringModifiers` or `isARepeat`:
     if `event.type == .flagsChanged`, execute `route`'s answer (on `.finishThenPass`, finish what is on screen
     by the table above, using `SessionEndPolicy.action` to choose `selectFirstCandidateOnScreen()` +
     `commitCurrent(to:)` or `clearAssociations()`, and hide the window), and in every case `return false`. Apple documents that `charactersIgnoringModifiers` raises an exception on a
     non-key event and that `characters` is valid only for key events
     ([NSEvent.charactersIgnoringModifiers](https://developer.apple.com/documentation/appkit/nsevent/charactersignoringmodifiers)),
     and WebKit and Firefox both crashed on exactly this with flagsChanged events. In an input method that
     crash takes typing down in every app. That is the main new risk.
  2. Then the existing `guard event.type == .keyDown` and the Space auto-repeat guard, unchanged.
  3. **English mode**, straight after the Space auto-repeat guard and before the ⌘/⌃ guard (so a ⌘/⌃
     shortcut after a missed press also finishes the composition before it reaches the app; code review,
     round 1) and before 臨時英數: execute `route`'s answer for the
     key-down. `.route` goes on as before. Otherwise first finish anything still composing or suggested (the
     same code as step 1; normally a no-op, see below), then `.finishThenInsert` → `insertText`,
     `return true`; `.finishThenPass` → `return false`.
- **Why step 3 finishes a composition too.** If a Caps Lock press is ever missed (pressed while another app
  had focus, then focus came back with a composition somehow still held, or IMK not delivering a flagsChanged),
  the first English key would otherwise reach the app over the marked text. Step 3 makes that impossible,
  whatever happened to the flagsChanged.
- **Files touched:** `InputController.swift`, `KeyEventPolicy.swift`, `Preferences.swift`,
  `SettingsModel.swift`, `GeneralPane.swift`, 8 × `Localizable.strings`, `CHANGELOG.md` (an Unreleased line),
  tests. The in-app What's New is written at release, as for every other feature. No engine changes. No
  Info.plist change.

## macOS facts this relies on

| Fact | Source |
| --- | --- |
| An input method gets the event types it lists in `recognizedEvents(_:)` (default: keyDown only); `flagsChanged` is how modifier keys, Caps Lock included, reach it. | IMKStateSetting ([Apple docs](https://developer.apple.com/documentation/inputmethodkit/imkstatesetting)). KeyKey's July build received flagsChanged for Shift this way, and other IMK input methods report keyDown and flagsChanged work while keyUp does not. |
| Caps Lock is key code 57 (`kVK_CapsLock`), and its state is the `.capsLock` bit of `NSEvent.modifierFlags` on every key event. | `NSEvent.ModifierFlags.capsLock` ([Apple docs](https://developer.apple.com/documentation/appkit/nsevent/modifierflags-swift.struct/capslock)); Carbon `Events.h`. |
| A Caps Lock press sends one flagsChanged when the state flips, at key-down. The key-up sends nothing, and Caps Lock doesn't auto-repeat. | *Known behaviour, not documented by Apple. To confirm with a log line in the first Debug build.* |
| `charactersIgnoringModifiers` raises `NSInternalInconsistencyException` on a non-key event; `characters` and `isARepeat` are valid only for key events. | [NSEvent.charactersIgnoringModifiers](https://developer.apple.com/documentation/appkit/nsevent/charactersignoringmodifiers); WebKit changeset [r207397](https://trac.webkit.org/r207397) (the same exception from `characters` on flagsChanged). |
| Shift doesn't undo Caps Lock on a Mac: Caps Lock + Shift + a types `A` on ABC. | Known macOS behaviour. |
| An app can't set the Caps Lock light through AppKit. IOKit's `IOHIDSetModifierLockState` can toggle the lock, but needs an IOHIDSystem connection, which macOS gates behind privacy permission on recent versions. | *Partly a guess.* KeyKey has and wants no privacy permissions, so this spec never touches the light. |
| macOS's Caps Lock input-source switch is offered only with a capable non-Latin input source, and a third-party input method opts in with `TICapsLockLanguageSwitchCapable`. | Apple Mac User Guide ([mchl84525d76](https://support.apple.com/guide/mac-help/mchl84525d76)); Apple Developer Forums [thread 71279](https://developer.apple.com/forums/thread/71279). *The key itself is undocumented.* |
| With macOS's switch on, a short press switches input source and a long press toggles Caps Lock. | Apple Mac User Guide (same page). |

## Key-routing risks, and what the key-routing model check needs

The bounded key-routing check (it replays every short sequence of keys and focus events against the real
`InputController`) must be extended before this merges. The risks it has to rule out:

- **Keystroke leak over a live composition.** Caps Lock turns on while composing, then a letter goes to the
  app over the marked text. Guarded twice: step 1 commits on the press, and step 3 commits before any English
  key.
- **Text dropped.** The press must commit the composition, never discard it. Esc and Backspace stay the only
  ways to drop typed text.
- **Stranded candidate window.** After the press, the window must be hidden and 聯想 cleared.
- **Crash on flagsChanged.** Any path that reads `characters` or `isARepeat` on a flagsChanged event crashes the
  input method. The check must deliver flagsChanged events through the real `handle`.
- **Held Space plus Caps Lock.** A Space held from a press that held a 重碼 list, then Caps Lock, then Space
  auto-repeats: still swallowed, nothing typed.
- **Setting off changes nothing.** Every flagsChanged returns false and leaves every state unchanged.

What the check needs:

- **Events:** `Caps Lock on (flagsChanged)` and `Caps Lock off (flagsChanged)` (key code 57, `.capsLock` set or
  cleared). The check keeps the Caps Lock state itself and stamps `.capsLock` on every key event it builds
  while it is on. Plus `Caps Lock on, press missed` (the state flips with no flagsChanged, which models a press
  while focus was elsewhere and exercises step 3), and `Shift down/up (flagsChanged)` to show other modifiers
  change nothing. The existing Shift + a event must produce `A` in English mode.
- **Building the events:** `NSEvent.keyEvent(with: .flagsChanged, …)` if AppKit accepts that type, otherwise a
  `CGEvent` for key 57 with its type set to flagsChanged, wrapped by `NSEvent(cgEvent:)`. *(Which one works is
  untested.)* The check's own code must not read `characters` on these events either.
- **Configs:** `caps-switch` (the setting on, other defaults); `caps-switch-space-hold` (the setting on with
  重碼時空白鍵先不出字 and 以空白鍵確認字根, with the Space auto-repeat event); and `caps-off`, the Caps Lock events
  with the setting off. Adding the Caps Lock events only to these configs keeps the existing configs' run
  times as they are.
- **New rules:**
  - *EnglishModeHoldsNothing:* with the setting on and Caps Lock on, after every event nothing is composing,
    nothing is marked, no 聯想 is live and the window is hidden. One exception: after a *press missed*, an
    auto-repeat of a Space that held a 重碼 list is swallowed (returns true, inserts nothing) and the
    composition stays until the next English key finishes it.
  - *EnglishLettersTypeThemselves:* in English mode, a letter with no ⌘/⌃/⌥ inserts exactly that letter
    (lowercase, or uppercase with Shift) and returns true, and every other key returns false and inserts
    nothing beyond the commit that finishes a composition. The held-Space auto-repeat above is the one
    exception: it returns true.
  - *ModifierChangesReachTheApp:* every flagsChanged returns false, and with the setting off leaves the state
    unchanged.
  - Turning Caps Lock on counts as a session end for the existing *SessionEndLeavesNothingBehind* and
    *ComposedTextIsNeverDropped* rules.
- **Negative controls**, each of which must fail: drop the commit on the press; let English-mode letters return
  false; move the flagsChanged branch below a line that reads `characters`; skip step 3; move step 3 below
  the ⌘/⌃ guard (a ⌘V after a missed press then lands over the composition).
- **Afterwards:** move the check's sync commit and update its coverage table to the new `handle` lines.

## Tests to write

Unit tests in `Packages/KeyKeyApp/Tests/KeyKeyAppTests/`:

- `CapsLockSwitchRoutingTests`, with real NSEvents (flagsChanged built from a `CGEvent` and wrapped by
  `NSEvent(cgEvent:)`, key-downs from `NSEvent.keyEvent`):
  - `recognizedEvents` is keyDown and flagsChanged.
  - Caps Lock on (key 57 + `.capsLock`, setting on) → `.finishThenPass`. Caps Lock off, and Shift (56, 60),
    Control, Option and Command with the light off or on → `.pass`.
  - Setting off: every flagsChanged → `.pass`, and every kind of key-down, light off or on → `.route`.
  - Setting on, light off: every kind of key-down → `.route`.
  - English mode: `a` → `"a"` whether or not macOS already capitalised `charactersIgnoringModifiers`;
    Shift + `a` → `"A"`; `1`, Shift + `1`, `,`, `;`, `*`, Space, Shift + Space, Return, Tab, Delete, Esc, an
    arrow, ⌥ + a letter and a non-ASCII character → `.finishThenPass`.
  - In handle()'s order with a real `CangjieEngine` and `AmbiguousSpaceHold`: Caps Lock while Space holds a
    重碼 list commits the first candidate on screen, the held Space's auto-repeats stay swallowed, English
    letters follow, and Caps Lock off goes back to radicals. A letter, a comma, ⌘V or ⌃V after a missed
    press commits the composition first; with the light off ⌘V leaves it alone, as on main.
  - These drive the real `CapsLockSwitch` in a copy of handle()'s order, not `InputController` itself, which
    needs a live IMKServer. The key-routing model check is what runs the real `handle`.
- `PreferencesTests`: `capsLockSwitchEnabled` is registered false and round-trips. Add the key to the
  registered-keys lists the file already checks.
- `SettingsModelRestoreTests`: add `(\.capsLockSwitch, "capsLockSwitchEnabled", true)`.
- `ConfigContentTests`: both new string keys exist in all 8 locales, and the zh-Hant text is the approved
  wording.
- `SessionEndPolicyTests` already covers composition → commit, 聯想 only → dismiss and idle → idle, which the
  press reuses unchanged.
- Existing 臨時英數 and Shift + Space tests stay green with the setting off and on.

`InputController` itself is not unit-testable (it needs a live IMKServer). The key-routing model check covers
it, plus the end-to-end checks below.

## End-to-end verification on the Debug input method

The typing check drives the real Debug input method in a test text pad and reads what the pad received.
Today it can't post Caps Lock: its key list has no Caps Lock and no Shift + letter, and its only shifted key is
`*`. It needs:

- A `capslock` key that leaves the input method seeing the Caps Lock state flip. *(Untested: a posted
  Caps Lock event may reach apps as a flagsChanged without changing the real lock state or the light. If so,
  the tool also has to set the Caps Lock flag on the letters it posts while "on". It must find out, in a dry
  run, which approach the input method actually sees, before any result counts.)*
- Shift + letter keys, to check capitals.
- The new setting on the tool's list of settings it may change, and a cleanup step that always leaves Caps Lock
  off.

Steps, each checked against what the pad received and the input method's state:

1. **Setting off:** Caps Lock on, type `a` → 日 composing (unchanged). Shift + `a` → `A` (臨時英數, unchanged).
   Caps Lock off.
2. **Setting on, idle:** Caps Lock on, type `hello` → `hello`. Shift + `h` → `H`. `1` `,` Space → `1, ` half-width.
   Caps Lock off, type `a` → 日 composing.
3. **Composing:** 倉頡 `a` (日 with candidates), Caps Lock on → 日 committed, window gone, then `b` → `b`.
4. **聯想:** commit a character with 聯想 on, Caps Lock on → suggestions gone, nothing inserted.
5. **Space hold:** with 重碼時空白鍵先不出字 on, type an ambiguous 倉頡 code, Space (list held), Caps Lock on → the
   first candidate on screen committed. Repeat with Space held down through the Caps Lock press: no spaces
   typed.
6. **Stroke confirmation:** with 以空白鍵確認字根 on, type a 速成 code without Space, Caps Lock on → first
   candidate on screen committed.
7. **注音 and 拼音:** composing, Caps Lock on → committed (拼音: the whole phrase).
8. **Method switch:** Caps Lock on in 倉頡, switch to 速成 → still English.
9. **Input source switch:** Caps Lock on, switch to ABC and back → KeyKey is in English. Caps Lock off → Chinese.
10. **Focus change:** composing, switch app, come back, Caps Lock on → nothing stranded.
11. **macOS's switch:** with Apple 注音 added and "Use the Caps Lock key to switch to and from ABC" ticked,
    select KeyKey and record what a short and a long press do. This settles the conflict question above and
    decides the extra hint sentence.

By hand, once, on a real keyboard (the light isn't on screen): the light comes on with English and goes off
with Chinese, and a too-quick tap on an Apple keyboard does nothing in either mode.

## Out of scope

- A full-width English mode (全形英數).
- A 英 indicator in the menu bar, an on-screen mode HUD, or a candidate-window badge.
- Setting or clearing the Caps Lock light from KeyKey, or forcing Chinese when KeyKey is selected.
- A long-press-for-real-Caps-Lock gesture.
- Any other toggle key (Right Shift, ⇧Space) or a shortcut recorder.
- Declaring `TICapsLockLanguageSwitchCapable` so macOS's own switch works with KeyKey (open question 4).
- Remapping support for keyboards whose 中/英 key isn't Caps Lock.

## Decisions (2026-12-12)

Product approved the recommended answer to all five product questions below (answer 1 still holds after
the revision at the end):

1. **Off by default.**
2. **Lowercase letters in English mode, with Shift for capitals** (what ABC does).
3. **臨時英數 keeps its rule that case follows Caps Lock.**
4. **`TICapsLockLanguageSwitchCapable` is not declared in this release.**
5. **#203 and #205 get their replies at release, not before.** Nothing is posted on them until then.

Design approved the Settings row: in 一般 ▸ 輸入, right after Shift + 空白鍵輸入全形空白, one DragonKit
Toggle with its hint, off by default, with no input-menu item and no 英 indicator. The final strings are
under **Settings UI** above. The preference key is `capsLockSwitchEnabled` (Bool, default false).

The questions as they were asked:

## Open questions for product sign-off

1. **Default:** off, as recommended, or on?
2. **Letter case in English mode:** lowercase with Shift for capitals (recommended, what ABC does), or Windows
   style (ALL CAPS, Shift for lowercase)?
3. **臨時英數 with the setting on:** keep "case follows Caps Lock" (recommended: nothing changes, and in Chinese
   mode it types lowercase), or make Shift + letter type a capital while the setting is on?
4. **macOS's own switch:** also declare `TICapsLockLanguageSwitchCapable`, which is #203's literal request?
   Recommendation: not in this release. It competes with this setting for the same key and needs its own
   verification; reconsider as a separate issue if users ask after this ships.
5. **Replies:** answer #203 and #205 now with "coming in the next minor version, as a setting", or wait for the
   release?

## Open questions for design review

1. **Placement:** 一般 ▸ 輸入, right after Shift + 空白鍵輸入全形空白 (recommended), or 一般 ▸ 輸入法 next to the
   Space options?
2. **Wording:** 以 Caps Lock 鍵切換中／英文, or 以「中／英」鍵（Caps Lock）切換中英文, which names the Taiwanese
   key cap first?
3. **No input-menu toggle and no 英 indicator:** the Caps Lock light and macOS's own Caps Lock indicator
   carry the state. Agree?

## Revision: the original Yahoo! KeyKey for Mac (2026-12-12)

After the first version merged (off by default), the maintainer asked for the behaviour of the original
Yahoo! KeyKey for Mac. Its source (Yahoo! KeyKey 1.1.2528, BSD-licensed; the 倉頡/速成 module
`OVIMGeneric.cpp`, the 注音 modules and the Mac loader `OpenVanillaController.mm`) shows:

- The Mac loader ignored modifier presses; every rule ran on the next key.
- Shift + a letter typed that letter with its case reversed from what macOS sent: **a** with Caps Lock off,
  **A** with it on. KeyKey 2's 臨時英數 already does this.
- Caps Lock on typed English for every key, **a** for `a` and **A** for Shift + `a`, digits and punctuation
  half-width. **There was no setting: it was always on.** The setting in this spec, once on, already
  matches it.
- Caps Lock on while a code was half typed **threw the code away** at the next key.
- A Shift tap toggling 中/英 (使用單擊 Shift 按鍵切換中英模式) and a Caps Lock checkbox existed only in the
  Windows version.

Changes:

1. **以 Caps Lock（中／英）鍵切換中英文 stays off by default** (`capsLockSwitchEnabled` registered false), as
   decided above. A first version of this revision turned it on by default; the maintainer asked for it off
   again, so Caps Lock keeps typing capitals until the user turns the switch on.
2. **New setting: Shift + 字母輸入小寫英文（臨時英數）**, `quickEnglishEnabled`, on by default, in 一般 ▸ 輸入
   right before Shift + 空白鍵輸入全形空白, with the hint 「Caps Lock 亮著時輸入大寫。關閉這個選項時，Shift +
   字母會先送出正在輸入的字，再輸入大寫字母，與其他 App 相同。」 On: as before. Off: Shift + a letter goes to
   the app, which types the capital as ABC does (the original 注音 module had a similar option, "Shift
   always types a capital"). Anything being composed is finished first either way. It claims exactly the
   events the old built-in rule claimed: Shift (no ⌘/⌃/⌥) with an ASCII letter as the first character.
3. **Kept on purpose:** Caps Lock while composing commits the first candidate on screen instead of throwing
   the code away. A code no character matches has nothing to commit and is dropped, as Space, Return,
   punctuation and focus loss already drop it.
4. **Not added:** the Windows-only Shift tap toggle.

Design: `QuickEnglish` (in `App/KeyEventPolicy.swift`) decides 臨時英數 the way `CapsLockSwitch` decides
English mode; both answer with `EnglishKeyAction`, which InputController carries out with one executor.
`QuickEnglishRoutingTests` drive it with real NSEvents, on and off. Every combination is listed in
[docs/shift-and-caps-lock.md](../../shift-and-caps-lock.md).
