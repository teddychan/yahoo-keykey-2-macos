# Shift and Caps Lock: what each key types

Yahoo! KeyKey 2 follows the original Yahoo! KeyKey for Mac: **Shift + a letter** types that one English
letter, and **Caps Lock on** types English. Both are settings in **設定… ▸ 一般 ▸ 輸入**. 臨時英數 is
**on** by default; the Caps Lock switch is **off** by default, so Caps Lock keeps typing capitals until
you turn it on.

| Setting (設定… ▸ 一般 ▸ 輸入) | Default | What it controls |
| --- | --- | --- |
| **Shift + 字母輸入小寫英文（臨時英數）** | on | Shift + a letter types that English letter; the next key is Chinese again |
| **以 Caps Lock（中／英）鍵切換中英文** | off | Caps Lock light on = English, light off = Chinese |

The examples use 倉頡, where the key `a` is the radical 日. 速成, 注音 and 拼音 work the same way: "Chinese"
below means the key goes to the active input method as usual.

## Letters

Read across: the Caps Lock light, the two settings, then what each key types.

| Caps Lock light | 臨時英數 | Caps Lock switch | `a` | Shift + `a` |
| --- | --- | --- | --- | --- |
| off | on | on or off | 日 (Chinese) | **a** |
| off | off | on or off | 日 (Chinese) | **A** |
| on | on or off | **on** | **a** | **A** |
| on | on | off | **A** \* | **A** |
| on | off | off | **A** \* | **A** |

With the defaults (臨時英數 on, the Caps Lock switch off):

- **Light off:** `a` → 日, Shift + `a` → a.
- **Light on:** `a` → A (from the app), Shift + `a` → A.

With the Caps Lock switch turned on, light on: `a` → a, Shift + `a` → A.

\* With the Caps Lock switch off and the light on, KeyKey does not handle the letter: the app receives it
from macOS as a capital. That is what the code does; it has not been checked on screen yet. In 拼音
the capital goes into the syllable being typed.

Whenever KeyKey types a letter in English (any **bold** cell above except the starred ones, which the
app types), anything being composed is finished first: the first candidate on screen is committed (拼音 and 智慧選字: the whole phrase as shown), and 聯想
suggestions are closed. A code no character matches (no candidates, for example 倉頡 田木月) has nothing
to commit and is dropped, as Space, Return, punctuation and switching apps already drop it.

## Other keys

| Key | Caps Lock light off, or the switch off | Caps Lock light on and the switch on (English) |
| --- | --- | --- |
| Digits | as today: digits, or picks from the candidate list | half-width digits, to the app |
| Punctuation | as today (全形標點 makes it full-width) | half-width, to the app |
| Space | as today: commits, turns the page, or a space | a half-width space |
| Shift + Space | 全形空白 if **Shift + 空白鍵輸入全形空白** is on, else as Space | a half-width space |
| Shift + 1–9 | picks a 聯想 phrase when 聯想 uses Shift + 1–9 | the symbol (! @ # …), to the app |
| Return, Tab, Delete, Esc, arrows | as today | to the app |
| ⌥ + a key | as today | to the app, so ⌥ characters work as on ABC |
| ⌘ or ⌃ + a key | to the app (copy, paste, …) | to the app, after finishing anything composing |

In English, every key finishes anything still being composed before it does anything else.

## Pressing Caps Lock

| What is on screen | Caps Lock switch on: light turns **on** | Light turns **off** | Caps Lock switch off |
| --- | --- | --- | --- |
| Nothing | nothing visible; the next keys are English | the next keys are Chinese | Caps Lock only changes the light |
| A code with candidates (倉頡, 速成, 注音) | the first candidate on screen is committed | — | nothing; the composition stays |
| 拼音 or 智慧選字 phrase | the whole phrase is committed as shown | — | nothing |
| 聯想 suggestions | the suggestions close; nothing is typed | — | nothing |

With the Caps Lock switch on, the light is the mode. KeyKey never turns it on or off. Switching to
KeyKey from another input source with the light already on starts in English. With the switch off (the
default), the light only changes the case, as in the Letters table.

## Compared with the original Yahoo! KeyKey for Mac

Read from the original source (Yahoo! KeyKey 1.1.2528, released under the BSD license):

| | Original for Mac | Yahoo! KeyKey 2 |
| --- | --- | --- |
| Shift + `a`, light off | a | a (臨時英數 on) |
| `a`, light on | a | a with the Caps Lock switch on; A from the app with it off (the default) |
| Shift + `a`, light on | A | A |
| Can be turned off | no, always on | yes, two settings: 臨時英數 on by default, the Caps Lock switch off |
| Caps Lock on while composing | the half-typed code was **thrown away** at the next key | the first candidate on screen is **committed** |
| Tap Shift alone to toggle 中/英 | Windows version only | no |
