# My own 聯想 phrases (a user phrase file)

**Date:** 2026-12-12
**Issue:** [#188](https://github.com/teddychan/yahoo-keykey-2-macos/issues/188) (let users add or replace 聯想 phrases)
**Status:** Signed off 2026-12-12 by product and design, with the changes below. Built and tested in Debug
builds first; the owner tested the Debug build by hand ("All worked", "Yes, ship it") and product signed off
the release exactly as built, with no wording changes, on 2026-12-13 (item 772).
**Release:** in every build since 2026-12-13. The `KEYKEY_USER_PHRASES` flag and the build scripts' release
checks are gone (see "Shipping it"), so the release build carries the file, the 我的聯想詞 row, 只用我的詞語
and the 60-per-character built-in list. It ships in the first release cut from `main` after that PR merges.

## Sign-off changes (these override the draft below)

Product:

- The 60-per-character built-in limit applies only where `KEYKEY_USER_PHRASES` is defined. Release builds keep
  20 until the owner's OK. (2026-12-13: product signed off 60 for every user, with or without a file, and the
  flag is gone.)
- Learning: an often-picked built-in phrase may rise above the user's unpicked phrases. With learning off, the
  user's phrases stay on top in file order.
- Reload at launch, from 重新載入, and when the 一般 pane opens after the file changed. No file watcher.
- 只用我的詞語 with no usable phrases falls back to the built-in list, and Settings says so.
- Uninstall keeps deleting the file. Nothing is posted on #188.

Design, replacing the mockup under "Settings UI":

- Two rows under 聯想字詞 in 一般 ▸ 輸入, both disabled while 聯想字詞 is off.
- 我的聯想詞: the status on its own line under the label, secondary colour, normal weight, then 開啟檔案,
  在 Finder 中顯示 and 重新載入. The status updates in place after a reload, with no alert and no red.
- 只用我的詞語: a toggle, off by default. There is no 使用方式 picker, so the preference is the boolean
  `userPhrasesOnlyEnabled`, not `userPhrasesMode`.
- The file is `我的聯想詞.txt`. The status strings and the two-line hint are exactly the ones in
  `App/zh-Hant.lproj/Localizable.strings`; the fallback sentence is 目前改用內建詞語。 A cut-short file shows
  its count first, then 檔案超過 200,000 行，只讀取了前 200,000 行。
- The uninstall checklist line is 刪除使用者學習資料、偏好設定與我的聯想詞.

## Problem

After you commit a character, KeyKey offers 聯想 phrases that start with it. The list comes from the bundled
McBopomofo language model (`data.txt`, Taiwanese Mandarin). KeyKey groups every word of two or more characters
by its first character, sorts each group by the model's score and **keeps only the top 20**
(`AssociatedPhrases.maxPerBucket`).

The #188 reporter wants the phrase order they know from Windows 倉頡/速成, and some Hong Kong words. Their
examples:

| After | Wanted | In KeyKey's list today | Shown today? |
| --- | --- | --- | --- |
| 雪 | 雪糕 | rank 47 of 70 | No, cut by the top 20 |
| 亞 | 亞裔 | rank 27 of 112 | No, cut |
| 西 | 西醫 | rank 28 of 313 | No, cut |
| 意 | 意大利 | not in the model (Taiwan writes 義大利) | No |

Because the cut happens at load, learning can't help: a phrase below rank 20 can never be picked, so it can
never move up. The reporter asked for a file they can edit or paste a word list into, used either before the
built-in list or instead of it.

## Goal

1. A plain text file in the user's own Library, `聯想詞.txt`, one phrase per line.
2. Its phrases come first in the 聯想 list, before the built-in ones. An option uses only the file.
3. A Settings row that opens the file, shows it in Finder, reloads it, and says how many phrases were read and
   which lines were skipped.
4. The built-in list keeps more than 20 phrases per character (recommended: 60), so 亞裔 and 西醫 become
   reachable for everyone, with no file at all.

We never ship, bundle, convert or link to a third-party phrase table. The table the reporter named
(`associated-phrases.cin` in a fork of OpenVanilla) carries no licence of its own, and OpenVanilla's licence
says each data table carries its own terms. A user may load a file they got themselves; that is their own
business. The file format below happens to accept that file as it is, but the docs never point to it.

## How this differs from #137

#137 decided KeyKey won't load third-party `.cin` input-method tables (keys to characters) or files placed
inside the signed app. This feature adds no input method and never reads anything inside the app bundle. It is
a word list for the existing, tested 聯想 feature, kept in the user's Library where updates leave it alone. The
UI and docs call it a phrase list, never ".cin support", and KeyKey reads no `.cin` header fields (they're
skipped as comments).

## The file

### Where it lives

| Build | Path |
| --- | --- |
| Release | `~/Library/Application Support/YahooKeyKey2/我的聯想詞.txt` |
| Debug | `~/Library/Application Support/YahooKeyKey2 Debug/我的聯想詞.txt` |

The folder is `SharedResources.supportDirectory` (`UserPhraseFile.supportDirectory(isDebugBuild:)`), which
picks `YahooKeyKey2 Debug` in a Debug build (`DragonAbout.isDebugBuild()`). The phrase file's URL is built from that one constant and never typed anywhere
else, so a Debug build can't read or write a release user's file. A unit test pins it (see Tests).

The same folder already holds the learning files (`candidate-usage.json`, `user-frequency.json`). The 2 new
settings live in the app's own defaults domain, which is also separate for Debug
(`com.dragonapp.inputmethod.yahoo-keykey.debug`).

KeyKey never writes the file, except to create it once with a commented template when the user clicks
開啟檔案 and no file exists yet.

### Format

- **Encoding:** UTF-8. A byte-order mark at the start is allowed and ignored. Line endings may be LF, CRLF or
  CR. Each line is NFC-normalised before it is read.
- **Comments:** a line whose first non-blank character is `#` or `%` is a comment. (`%` covers `.cin` headers
  such as `%chardef begin`, so a pasted `.cin` phrase list loads without editing.) There are no end-of-line
  comments: `#` after a phrase makes the line invalid.
- **Blank lines** are ignored. They count as neither phrases nor skipped lines.
- **A phrase line** is one of two forms. Columns are separated by one or more spaces, tabs or full-width spaces
  (U+3000). Leading and trailing blanks are trimmed.

  | Form | Example | Phrase |
  | --- | --- | --- |
  | One column, the whole phrase | `雪糕` | 雪糕 |
  | Two columns, first character then the rest | `雪 糕`, `意 大利` | 雪糕, 意大利 |

- **Order** is the ranking. The first line for a character is offered first. Phrases have no scores.
- **Characters:** write phrases in Traditional Chinese, as the built-in list is. 輸出簡體字 converts what is
  inserted, as it does today, and a phrase is offered after its first character is committed. A phrase whose first
  character KeyKey never commits on its own (for example `T恤`) is skipped.

### Invalid lines

A line is skipped, and its line number recorded, when:

- it has more than two columns;
- it has two columns and the first is not exactly one character;
- it has one column of only one character (nothing to suggest);
- its first character is not a Han character (Unicode script Han);
- it contains a control character, or is longer than 32 characters once joined.

Skipped lines never stop the load. The rest of the file is used.

**Duplicates** are not errors. A phrase that appears twice in the file is kept at its first position. A phrase
that is also built in appears once, at the user's position. Duplicates are not counted in either number.

### Size limits

- **File size:** 2 MB at most. A larger file is not read at all (checked from its size, before reading), and
  Settings says so. The reporter's file is about 400 KB and 44,600 lines, so 2 MB leaves 5× headroom.
- **Lines:** 200,000 at most. Lines after that are not read, and Settings says the file was cut short.
- **Per character:** no limit on the user's own phrases. A user who writes 50 phrases for 雪 gets all 50
  (6 pages of 9).

Parsing 45,000 short lines takes well under 0.1 s, less than `data.txt`. It runs on the background thread that
already prewarms `SharedResources`, never on a key press.

### A file that can't be read

| Situation | Result | Settings says |
| --- | --- | --- |
| No file | Built-in phrases only | 尚未建立檔案。按「開啟檔案」建立。 |
| Not UTF-8 (for example a Big5 file) | File ignored | 檔案不是 UTF-8 編碼，未載入。請在「文字編輯」中以 UTF-8 重新儲存。 |
| Over 2 MB | File ignored | 檔案超過 2 MB，未載入。 |
| Can't be opened (permissions) | File ignored | 無法開啟檔案。 |
| Read, no valid lines | No user phrases | 已讀取 0 個詞語，略過 N 行（第 …行）。 |

With 只用我的詞語 on and no usable phrases (any row above), KeyKey **falls back to the built-in list** and adds
"暫時使用內建詞庫。" A broken or empty file must never leave 聯想 silently empty.

## How it merges with the built-in list

### Order

For each character, the list is:

1. the user's phrases for that character, in file order;
2. then the built-in phrases (the top 60 by model score), minus any already in the user's part.

With 只用我的詞語, only part 1. A character with no user phrases then gets no 聯想 window, as a character with no
built-in phrases does today.

### Learning (依選字習慣調整候選字順序)

Today a list is sorted by how often each phrase was picked, then by model score, then by load order. The new
sort is: times picked, then **user's phrases before built-in ones**, then file order (user) or model score
(built-in), then load order.

So with no picks yet, the user's order is exactly what they wrote. A phrase picked often still moves up, as it
does now, including a built-in phrase above an unpicked user phrase. With learning off, picks count for
nothing and the user's phrases always stay on top. Picks are counted per whole phrase in the trigger
character's list, as today, so they carry across a reload and across switching modes.

### The 20 limit

- **Built-in list:** raised from 20 to 60 per character. 亞裔 (27) lands on page 3 and 西醫 (28) on page 4, and
  learning can bring them up after one pick. 雪糕 (47) lands on page 6. Memory grows from about 100,000 to about
  300,000 short strings, a few MB. The cap stays at load, so the per-query sort stays cheap.
- **User's phrases:** never capped per character (see Size limits).
- Dropping the cap entirely is not recommended: 西 alone has 313 phrases, 35 pages that nobody pages through, and
  memory would grow about 8×.
- The limit becomes a parameter: `AssociatedPhrases(lines:maxPerCharacter:)`, default 20. The App passes 60
  (`UserPhraseFile.builtInAssociations(lines:)`) in every build since 2026-12-13.

### Settings that already exist

| Setting | With a phrase file |
| --- | --- |
| 聯想字詞 off | No 聯想 at all, file or not. The new rows are greyed out. |
| 聯想只顯示接續字 | Applies to user phrases too (雪糕 shows as 糕). |
| 聯想選字鍵 (1–9 or Shift + 1–9) | Unchanged. |
| 輸出簡體字 | Converts the inserted continuation, as today. |
| 備份與還原 | Backs up the two new settings (they are in the defaults domain) but not the file. The hint says so. |
| 解除安裝 | Already deletes the whole support folder, so it deletes `我的聯想詞.txt` too. The checklist line changes from "刪除使用者學習資料與偏好設定" to "刪除使用者學習資料、偏好設定與我的聯想詞". |

## Reloading

- **At launch**, on the prewarm thread, with the built-in list.
- **重新載入 button** in Settings. It reads the file again on a background queue and swaps the merged table in
  one step, under the lock `SharedResources` already uses. The status line updates when it finishes.
- **When the 一般 pane appears**, if the file's modification date changed since the last load. This catches
  "edited the file, then opened Settings to check".
- **Changing 使用方式** rebuilds the merged table from the phrases already read. No file read.

No background file watcher in this version. TextEdit saves by writing a new file and swapping it in, so a
watcher has to watch the folder, not the file, and has to debounce a burst of events, all inside a process that
every app's typing goes through. Manual reload plus the pane-appear check covers the normal flow: open the
file from Settings, edit, save, come back, see the new count. Auto-reload on save is an open question.

**What changes in code for reload:** `InputController` copies `associatedPhrases` into a `let` at init, so a
reload would never reach a controller that is already open. It must read the table from `SharedResources` on
each commit instead (a locked accessor that returns the value; the struct is copy-on-write, so this costs no
copy).

## Settings UI

Two rows inside **一般 ▸ 輸入**, directly under the 聯想字詞 toggle and before 聯想只顯示接續字, so all the 聯想
settings stay together. Both are greyed out while 聯想字詞 is off. They use the pane's existing pieces:
`DragonSection` rows, `LabeledContent`, a `Picker`, plain bordered buttons and `.dragonAnnotation(...)` for the
hint. Settings panes are content, so no glass and no prominent button: these are three equal secondary actions.
No input-menu item: this is set up once, not flipped while typing.

```text
一般
┌ 輸入 ──────────────────────────────────────────────────────────────────────┐
│  輸出簡體字                                                        (  ○) │
│  全形標點                                                          (●  ) │
│  Shift + 空白鍵輸入全形空白                                        (  ○) │
│  聯想字詞                                                          (●  ) │
│  我的聯想詞                    已讀取 1,204 個詞語，略過 3 行（第 12、40、41 行）│  ← new
│                                [開啟檔案]  [在 Finder 中顯示]  [重新載入]   │  ← new
│  使用方式               [ 先列出我的詞語，再列出內建詞語 ▾ ]              │  ← new
│    每行一個詞語，例如「雪糕」，或首字與接續分開，例如「雪 糕」。以 # 開頭   │
│    的行會略過。檔案需為 UTF-8。修改後按「重新載入」。                      │
│    備份不包括這個檔案；解除安裝會一併刪除它。                              │
│  聯想只顯示接續字                                                  (  ○) │
│  聯想選字鍵                                              [ 數字鍵 ▾ ]     │
│  …                                                                        │
└───────────────────────────────────────────────────────────────────────────┘

使用方式 menu:
   ✓ 先列出我的詞語，再列出內建詞語
     只用我的詞語
```

Status line variants (the right-hand side of 我的聯想詞):

```text
尚未建立檔案。按「開啟檔案」建立。
已讀取 1,204 個詞語。
已讀取 1,204 個詞語，略過 3 行（第 12、40、41 行）。
已讀取 44,571 個詞語，略過 27 行（第 3、9、15、21、30 行…）。     ← at most 5 numbers, then …
檔案不是 UTF-8 編碼，未載入。請在「文字編輯」中以 UTF-8 重新儲存。
檔案超過 2 MB，未載入。
檔案超過 200,000 行，只讀取了前 200,000 行。
已讀取 0 個詞語。暫時使用內建詞庫。                                 ← 只用我的詞語, nothing usable
```

Buttons:

- **開啟檔案** opens `聯想詞.txt` in the default app for `.txt` (normally TextEdit). If the file doesn't exist
  it first creates it with a short commented template:

  ```text
  # Yahoo! KeyKey 2 我的聯想詞
  # 每行一個詞語，例如：
  # 雪糕
  # 或首字與接續分開：
  # 雪 糕
  # 以 # 或 % 開頭的行會略過。修改後到「設定… ▸ 一般」按「重新載入」。
  ```

- **在 Finder 中顯示** reveals the file (or the folder, if there's no file yet).
- **重新載入** reloads, then updates the status line.

Draft strings (all 8 locales get them; the others are translated from the English):

| Key | zh-Hant | en |
| --- | --- | --- |
| `keykey.general.userPhrases` | 我的聯想詞 | My 聯想 phrases |
| `keykey.general.userPhrasesOpen` | 開啟檔案 | Open File |
| `keykey.general.userPhrasesReveal` | 在 Finder 中顯示 | Show in Finder |
| `keykey.general.userPhrasesReload` | 重新載入 | Reload |
| `keykey.general.userPhrasesMode` | 使用方式 | Use |
| `keykey.general.userPhrasesModeMerge` | 先列出我的詞語，再列出內建詞語 | My phrases first, then built-in ones |
| `keykey.general.userPhrasesModeOnly` | 只用我的詞語 | Only my phrases |
| `keykey.general.userPhrasesHint` | (the hint in the mockup) | One phrase per line, such as 雪糕, or the first character and the rest apart, such as 雪 糕. Lines starting with # are skipped. The file must be UTF-8. Click Reload after editing. Backups don't include this file; uninstalling deletes it. |
| `keykey.general.userPhrasesStatus.*` | the status lines above | translated |

Plus `keykey.uninstall.item.learningSettingsAndPhrases` for the uninstall checklist. The strings may sit in
`Localizable.strings` while the flag is off. Unused strings are invisible, and keeping them there lets the
existing 8-locale test cover them.

## Shipping it (2026-12-13, item 772)

The owner tested the Debug build by hand and product signed off the release as built. One PR then:

- removed `KEYKEY_USER_PHRASES`: its define in both `Package.swift` files and every `#if` in `App/` and the
  tests, so Debug and release compile the same code;
- removed the release check from `tools/build-app.sh` and its positive control from `tools/build-debug.sh`, with
  nothing in their place: with no flag there is no build that could leave the feature out, so the marker
  (`compiledInMarker`) and the unit test that tied it to the scripts went too;
- dropped the old uninstall line 刪除使用者學習資料與偏好設定, which nothing uses any more.

The section below is how the feature was kept out of releases until then, kept as history.

## Keeping it out of releases (until 2026-12-13)

### Recommendation: a compile-time flag, not a long-lived branch

The two builds are already compiled by different tools:

- **Debug:** `tools/build-debug.sh` runs `swift build -c debug` on the root `Package.swift`.
- **Release:** `tools/build-app.sh` runs `swiftc` directly with `-O` and no `-D` defines. The release CI
  (`release.yml`) calls this script.

So a flag costs one line per package manifest and nothing in the release path:

```swift
// Package.swift (root, the YahooKeyKey2 target) and Packages/KeyKeyApp/Package.swift (the test harness)
swiftSettings: [.define("KEYKEY_USER_PHRASES", .when(configuration: .debug))]
```

`tools/build-app.sh` is not changed, so every release build compiles the feature out. Every Debug build and
`swift test` run compiles it in.

Why a flag rather than a branch:

- **Every rebase is a new branch and a new PR** in this repo, because force-pushes are blocked. A branch that
  lives for weeks would need that again and again.
- **It touches the same files as the Caps Lock switch** (`GeneralPane.swift`, `Preferences.swift`,
  `SettingsModel.swift`, `InputController.swift`, 8 × `Localizable.strings`). Two long-lived branches over the
  same files guarantee conflicts.
- **One Debug input method at a time.** A tester can only have one Debug build installed. On a branch, testing
  this feature means losing whatever is on `main`, Caps Lock included. With a flag, one Debug build from `main`
  carries both.
- **The release check below proves absence** in the shipped binary, which is the real worry with a flag.

Why not a runtime flag (for example `DragonAbout.isDebugBuild()` or a defaults key): the code and the Settings
row would ship in the release binary, one stray defaults write could switch them on, and no check on the binary
could prove they're off.

### What goes behind the flag

Everything in `App/` that makes the feature reachable:

- the file URL, reading, reload and status (a new `App/UserPhraseFile.swift`, wrapped whole in
  `#if KEYKEY_USER_PHRASES`, and added to the file lists in both `Package.swift` and `tools/build-app.sh`, so
  the lists stay identical as `build-debug.sh` expects);
- the two Settings rows and the template;
- the `userPhrasesMode` preference and its registered default;
- the cap of 60 (the `#else` branch is today's `AssociatedPhrases(lines: lines)` call, unchanged);
- the uninstall checklist string swap.

The engine (`KeyKeyEngine`) gets the parser and the merge, unflagged. They're pure functions over text and
arrays, with no file access, and nothing in a release build calls them. Flagging the engine too would need the
define in a third manifest for no gain.

### The release check

A marker constant lives inside the flagged file and is used in its load log line, so the optimiser keeps it:

```swift
static let compiledInMarker = "KEYKEY_USER_PHRASES_COMPILED_IN"
```

- **`tools/build-app.sh`**, after compiling, fails the build if the executable contains the marker, the
  preference key `userPhrasesMode`, or the string key `keykey.general.userPhrases` (`strings -a` on
  `Contents/MacOS/YahooKeyKey2`). Because release CI runs this script, every tagged release gets the check with
  no workflow change.
- **`tools/build-debug.sh`** does the opposite: it fails if the marker is missing. That is the positive control.
  Without it, the release check would pass on any binary, including one where the strings moved. It's written
  inline with bash string matching, because the bot guards refuse helper scripts and regex operators in that
  script.
- **A unit test** reads both scripts and checks that the marker string in them equals
  `UserPhraseFile.compiledInMarker`, so a rename can't silently disarm the check.

2.20.2 is built by `build-app.sh` and carries nothing of this. The Caps Lock switch (the next minor version)
is too, as long as it ships before this flag is switched on. Its Debug builds will carry this feature, which is
fine: with no phrase file the only visible difference is the longer built-in lists.

### Switching it on, later

One PR, only after the owner's OK: add `-D KEYKEY_USER_PHRASES` to both `swiftc` calls in `build-app.sh` (or
remove the `#if`s), flip the release check to expect the marker, bump the minor version, and add the CHANGELOG
entry, the What's New text and the help page. Until then, a passing QA check on a Debug build does **not** start
a release of this feature: the release build doesn't contain it.

## Key handling

**No change to key routing.** No new keys, no new event types, and selection (1–9 or Shift + 1–9), paging
(arrows, Page Up/Down, Space wrapping from the last page to the first) and Esc work exactly as they do now.
The only differences are the list's contents and length: up to 7 pages of built-in phrases instead of 3, more
with a long user file, and, with 只用我的詞語, more characters with no 聯想 window at all.

`InputController.swift` does change (the table is read from `SharedResources` per commit), and the key-routing
check is to be run before merging any change to that file. What it needs:

- **The existing configs, unchanged and without the flag.** That shows the release behaviour is untouched.
- **Two new configs, built with `-D KEYKEY_USER_PHRASES`**, each loading a fixture phrase file from the check's
  own build folder, never from the Library:
  - `long-associations`: a fixture giving one easy trigger character 40 phrases, so paging to page 5, Space
    wrapping from the last page and picking on a late page are all explored.
  - `only-mine`: 只用我的詞語 with a small fixture, so most commits offer no 聯想 and some do.
- **No new events and no new rules.** The existing `WindowShowsOnlyAPickableList` and
  `SessionEndLeavesNothingBehind` rules are the ones that matter here.

Its sync commit and coverage table move to the new `InputController` lines afterwards.

## Tests to write

Engine (`Packages/KeyKeyEngine/Tests/KeyKeyEngineTests/`):

- `UserPhraseParserTests`
  - one column `雪糕`; two columns `雪 糕`, `意 大利`; tab and full-width-space separators; several blanks
    between columns.
  - a BOM; CRLF and CR line endings; NFC normalisation (a decomposed input reads the same as composed).
  - `#` and `%` comments, with leading blanks; blank lines are counted in neither number.
  - each invalid kind from the list above is skipped, with the right 1-based line number.
  - duplicates in the file keep the first position and aren't counted.
  - the 200,000-line cut-off reports that the file was cut short.
- `AssociatedPhrasesTests` (extend)
  - `maxPerCharacter` default is still 20 (today's behaviour), and 60 keeps 60.
  - merge: user phrases first in file order, then built-in by score; a phrase in both appears once at the user's
    position.
  - only-mine: built-in phrases never appear; a character with no user phrases returns `[]`.
  - user phrases aren't capped.
  - learning: with zero counts the user's order is exact; a picked built-in phrase rises above an unpicked user
    phrase; equal counts keep user before built-in.
- `RealAdaptiveOrderingTests` (or a sibling using the real `data.txt`): with 60, 亞裔 and 西醫 are in their
  characters' lists, and 意大利 is not.

App (`Packages/KeyKeyApp/Tests/KeyKeyAppTests/`, run with the flag on):

- `UserPhraseFileTests`, all against a temporary folder, never the real Library:
  - missing file, not UTF-8 (Big5 bytes), over 2 MB, unreadable, empty, and a good file each give the right
    status;
  - 只用我的詞語 with nothing usable falls back to built-in;
  - 開啟檔案 on a missing file creates the template, and the template itself parses to 0 phrases and 0 skipped
    lines;
  - reload swaps the table and the status in one step.
- The phrase file URL is `SharedResources.supportDirectory` + `聯想詞.txt`, and in a Debug-channel build that
  folder's name ends in ` Debug`.
- `PreferencesTests`: `userPhrasesMode` registered as `merge`, round-trips, unknown values fall back to `merge`.
- `SettingsModelRestoreTests`: add the new key.
- `ConfigContentTests`: every new string key exists in all 8 locales.
- The marker test from "The release check".

## End-to-end check on the Debug input method

The typing check drives the real Debug input method in a test pad and reads what the pad received. It
already keeps the Debug defaults domain and the Debug learning folder isolated and puts them back at cleanup.
It needs two additions:

- **A phrase-file step** that copies a fixture from the repo (`Packages/KeyKeyApp/Tests/Fixtures/user-phrases/`)
  to `~/Library/Application Support/YahooKeyKey2 Debug/聯想詞.txt`. It refuses any other destination. Before
  the first copy it records whether a Debug phrase file existed and saves a copy of it, so a tester's own Debug
  file comes back at cleanup. With none, cleanup deletes the fixture. It never reads, lists or touches
  `…/YahooKeyKey2/聯想詞.txt` beyond the existing "release folder unchanged" listing.
- **`userPhrasesMode`** (`merge` or `only`) added to the settings the check may change, set before launch like
  the others.

The fixture uses characters with one-key 倉頡 codes (日 `a`, 月 `b`, 金 `c`, 木 `d`) and made-up phrases that
can't be in the built-in list, so a pick proves where the phrase came from:

```text
# typing-check fixture
日甲乙丙
日 丁戊
日本
月　己庚
this line is invalid
金
```

Expected: 3 phrases for 日 and 1 for 月 read (日本 is also built in and is kept once, at position 3), 2 lines
skipped (lines 6 and 7).

Steps, each checked against what the pad received:

1. **No file:** 倉頡 `a` Space → 日, 聯想 shows the built-in list. Esc.
2. **Fixture, merge:** install the fixture, launch. `a` Space, `1` → `日甲乙丙`. `a` Space, `2` → `日丁戊`.
   `a` Space, `3` → `日本`. The 4th row is the first built-in phrase other than 日本.
3. **Full-width separator:** `b` Space, `1` → `月己庚`.
4. **Only mine:** set `userPhrasesMode only`, relaunch. `a` Space shows exactly 3 rows. `d` Space (木) shows no
   聯想 window, and the next key types normally.
5. **Shift trigger:** with 聯想選字鍵 set to Shift + 1–9, Shift + `1` picks `日甲乙丙`; a bare `1` types 1.
6. **Continuation only:** with 聯想只顯示接續字 on, the rows read 甲乙丙, 丁戊, 本.
7. **Longer built-in list:** with no fixture, `mcw` Space (西), page down 3 times: page 4 is shown, and the
   window stays pickable. (That 西醫 is in the list is a unit test; the screen check is that later pages work.)
8. **Reload:** with the input method running, replace the fixture with a second one (a new first phrase for 日),
   click 重新載入 in Settings (or, if the Settings window can't be reached, relaunch), then `a` Space, `1` →
   the new phrase.
9. **Broken files:** a Big5 fixture and a 3 MB fixture each leave the built-in list in place and show the
   right status line (Settings screenshot).
10. **Cleanup:** the Debug phrase file is back to what it was before the run, and the release folder listing is
    unchanged.

## What the owner should try by hand

On the Debug build, after the team has signed off:

1. Settings ▸ 一般: the two new rows sit under 聯想字詞, and the status says no file yet.
2. Click 開啟檔案: TextEdit opens the template. Add `雪糕`, `意 大利` and `西 醫`, save.
3. Click 重新載入: the status says 3 phrases.
4. In any app, type 雪 in 倉頡 or 速成: 雪糕 is first. 意 offers 大利. 西 offers 醫 first.
5. Pick a built-in phrase two or three times, then commit the character again: it moved up, but your own phrases
   that you never picked keep their order among themselves.
6. Switch 使用方式 to 只用我的詞語: 雪 offers only 雪糕, and a character not in the file shows no 聯想.
7. Add a nonsense line, reload: the status names the skipped line number.
8. Without any file, commit 亞: 亞裔 is now on page 3 (it wasn't reachable before).
9. Turn 聯想字詞 off: the new rows grey out and no 聯想 shows.
10. Check the release keyboard you type with every day: no new rows, no change.

## Out of scope

- Shipping, bundling, converting or linking to any third-party phrase table, the #188 one included.
- A second built-in table (a Hong Kong or Windows-order list), until a table we may ship turns up.
- Loading `.cin` input-method tables (#137 stays decided).
- An in-app phrase editor. The file is edited in any text editor.
- Background file watching (open question 3).
- Phrases that trigger after a multi-character commit, or after a 拼音 phrase. 聯想 stays single-character, as
  today.
- Per-phrase scores or weights in the file.
- Syncing the file across Macs, or including it in Backup & Restore.
- Big5 or other encodings.

## Open questions for product sign-off

1. **Built-in cap:** raise it to 60 (recommended), another number, or keep 20 and rely on the file?
2. **Learning:** may a frequently picked built-in phrase rise above the user's own phrases (recommended, it is how
   every other list in KeyKey learns), or do the user's phrases always stay on top?
3. **Auto-reload on save:** is the 重新載入 button plus the check when Settings opens enough for the first
   version (recommended), or must KeyKey notice a save by itself?
4. **只用我的詞語 with an empty or broken file:** fall back to the built-in list (recommended), or show no 聯想?
5. **Uninstall:** keep deleting the phrase file with the rest of the support folder (recommended, the
   checklist says so), or keep the user's own file?
6. **Reply on #188:** tell the reporter now that this is coming as a phrase file (without naming a date), or wait
   until it ships?

## Open questions for design review

1. **Placement:** directly under 聯想字詞 inside 一般 ▸ 輸入 (recommended), or a separate 聯想 section of its own?
2. **Status line:** the count and up to 5 skipped line numbers next to 我的聯想詞 (recommended), or the count
   only, with line numbers in a popover?
3. **Three buttons:** keep 在 Finder 中顯示, or drop it and leave only 開啟檔案 and 重新載入?
4. **File name:** `聯想詞.txt` (recommended, readable for users who will look for it in Finder) or an ASCII name
   such as `associated-phrases.txt`?
