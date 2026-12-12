import AppKit
import KeyKeyEngine

// Pure decisions for InputController — key-event routing, input-session lifecycle, and whether
// user learning shapes the candidate order — kept free of IMK/engine state so they can be
// unit-tested. All of these policies live in this one file because tools/build-app.sh compiles an
// explicit list of App/ sources; a separate file would need to be added there too.
// See InputController.handle(_:client:).
enum KeyEventPolicy {
    /// Whether a keyDown carrying these modifiers is an app/system shortcut the IME must not
    /// touch. ⌘ and ⌃ combinations (⌘C copy, ⌘X cut, ⌘V paste, ⌃A line-start, …) belong to the
    /// app: for a ⌘ combination `NSEvent.characters` is the plain base letter, so without this
    /// guard the engine would treat ⌘C as the radical "c" and swallow the copy (issue #56).
    /// ⇧ (臨時英數) and ⌥ stay with the IME — ⌥ combos produce non-a–z characters the engine
    /// already rejects.
    static func isSystemShortcut(_ flags: NSEvent.ModifierFlags) -> Bool {
        !flags.intersection([.command, .control]).isEmpty
    }

    /// Whether this Space press should only CONFIRM the typed strokes instead of paging the
    /// candidate window or committing (issue #61).
    ///
    /// 速成 and 倉頡-with-`*` resolve to candidates before the code is finished, so the Space a
    /// 倉頡 typist presses out of muscle memory ("type strokes → Space") lands in the candidate
    /// window and flips to page 2. With the stroke-confirmation option on, the FIRST Space of
    /// such a composition is swallowed as that confirmation; every later Space — and every plain
    /// 倉頡 or 拼音 composition — behaves exactly as before.
    ///
    /// Callers apply this only while candidates are on screen; with none there is no page to
    /// flip and no character to pick, so Space keeps its existing commit/pass-through meaning.
    static func spaceConfirmsStroke(enabled: Bool, autoCompletedCode: Bool,
                                    alreadyConfirmed: Bool) -> Bool {
        enabled && autoCompletedCode && !alreadyConfirmed
    }

    /// Whether this Space press should only hold the candidate list open on an ambiguous 倉頡 code
    /// instead of committing its first candidate (issue #189, the Microsoft 倉頡 habit).
    ///
    /// With the option on, the FIRST Space of a plain 倉頡 code that matches more than one character
    /// is swallowed — the list is already on screen; 1–9 pick, and a second Space behaves as Space
    /// does with the option off (it commits, or pages a list longer than one page). A code with
    /// exactly one match still commits on the first Space.
    /// Shares the issue-#61 `alreadyConfirmed` flag, so at most one Space per composition is held.
    static func spaceHoldsAmbiguousCode(enabled: Bool, plainCangjie: Bool, exactMatchCount: Int,
                                        alreadyConfirmed: Bool) -> Bool {
        enabled && plainCangjie && exactMatchCount > 1 && !alreadyConfirmed
    }

    /// U+3000 IDEOGRAPHIC SPACE — the full-width space (全形空白), one Chinese character wide.
    static let fullWidthSpace = "\u{3000}"

    /// Whether this key press types a full-width space (issue #135): Shift + Space, with no
    /// ⌃⌥⌘, while the option is on. Matched by key code like every other Space check, so it holds
    /// on any keyboard layout. Caps Lock does not matter.
    ///
    /// Off (the default), Shift + Space keeps behaving exactly like Space.
    static func typesFullWidthSpace(enabled: Bool, keyCode: UInt16,
                                    modifierFlags: NSEvent.ModifierFlags) -> Bool {
        enabled && keyCode == 49 && modifierFlags.contains(.shift)
            && modifierFlags.intersection([.control, .option, .command]).isEmpty
    }

    // MARK: - The numbered candidate window (candidates and 聯想 page identically)

    /// The 1–9 selection digit a key event's `characters` denotes, or nil for anything else. Reads
    /// `characters`, so a SHIFTED number key — which reports its symbol (7 → &) — is deliberately
    /// not a selection.
    static func selectionDigit(characters: String?) -> Int? {
        guard let characters, let digit = Int(characters), (1...9).contains(digit) else { return nil }
        return digit
    }

    // Number-row key codes → digit (1–9). Layout-stable and Shift-independent, unlike
    // `characters`/`charactersIgnoringModifiers`, which return the shifted symbol (7 → &).
    // Used to detect Shift+digit for associated-phrase selection (issue #52).
    private static let numberRowDigits: [UInt16: Int] = [
        18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9,
    ]

    /// Which digit (if any) selects an associated phrase, given the configured trigger (issue #52).
    /// In `.number` mode a plain 1–9 picks (Shift+digit yields a symbol that Int() rejects, so it
    /// falls through and dismisses, as before). In `.shift` mode only Shift+1–9 with no ⌃⌥⌘ picks —
    /// matched by physical key code, since `characters`/`charactersIgnoringModifiers` both apply
    /// Shift (7 → &) — and a bare digit is NOT a pick, so it falls through, dismisses, and the idle
    /// engine lets the app type the number.
    static func associationSelectionDigit(trigger: AssociationTrigger, characters: String?,
                                          modifierFlags: NSEvent.ModifierFlags,
                                          keyCode: UInt16) -> Int? {
        switch trigger {
        case .number:
            return selectionDigit(characters: characters)
        case .shift:
            guard modifierFlags.contains(.shift),
                  modifierFlags.intersection([.control, .option, .command]).isEmpty else { return nil }
            return numberRowDigits[keyCode]
        }
    }

    /// The association trigger actually in force for the active input method.
    ///
    /// 注音 types with the number row — on 大千 the digits are ㄅ ㄉ ㄓ ㄚ ㄞ ㄢ and all four tone
    /// keys — so a bare 1–9 there is a keystroke the typist means as 注音, not as a pick from the
    /// 聯想 suggestions that a commit just put on screen. Without this, every character whose
    /// reading starts with one of those symbols would select a suggestion instead: 我們 could not
    /// be followed by 不, because `1` would take a suggestion. Shift+1–9 still picks, which is the
    /// same arrangement issue #52 added for everyone who types numbers mid-sentence.
    ///
    /// `configured` is returned untouched for every other method, so the user's setting is what
    /// governs 倉頡, 速成 and 拼音.
    static func effectiveAssociationTrigger(configured: AssociationTrigger,
                                            methodTypesWithNumberKeys: Bool) -> AssociationTrigger {
        methodTypesWithNumberKeys ? .shift : configured
    }

    /// The index into the FULL list that selection digit `digit` picks on `page`, or nil when that
    /// row falls past the end of the list. What happens to a nil is `selectionDigitAction`'s call.
    static func candidateIndex(digit: Int, page: Int, pageSize: Int, count: Int) -> Int? {
        let index = page * pageSize + (digit - 1)
        return index < count ? index : nil
    }

    /// What a bare 1–9 does while a candidate list is on screen.
    enum SelectionDigitAction: Equatable {
        /// Pick the candidate at this index into the full list.
        case pick(Int)
        /// No candidate on that row: consume the key, so no stray number leaks into the document.
        case swallow
        /// No candidate on that row, and the digit is a key the active method types with — 注音's
        /// number row — so it goes on to be typed.
        case type
    }

    /// A digit with a candidate on its row always picks it. One with no candidate there is
    /// swallowed — the last page is rarely full — unless it is a typing key: in 注音 on 大千 the
    /// digits are ㄅ ㄉ ㄓ ㄚ ㄞ and the tones, so swallowing one loses the start of the next
    /// character (issue #148). The original Yahoo! KeyKey's ㄅ半 and McBopomofo's Plain Bopomofo
    /// both offer only as many selection keys as there are candidates, for the same reason.
    static func selectionDigitAction(digit: Int, page: Int, pageSize: Int, count: Int,
                                     digitIsTypingKey: Bool) -> SelectionDigitAction {
        if let index = candidateIndex(digit: digit, page: page, pageSize: pageSize, count: count) {
            return .pick(index)
        }
        return digitIsTypingKey ? .type : .swallow
    }

    /// What an arrow / Page Up / Page Down key does to the shown page.
    enum PageStep: Equatable {
        /// Not a paging key: the caller carries on with its other branches.
        case notPaging
        /// A paging key on the first (or last) page. Arrows clamp rather than wrap, but the key is
        /// still consumed, leaving the page and the marked text exactly as they are.
        case atEdge
        /// Show this page instead, and redraw.
        case move(to: Int)
    }

    /// The paging step for a key pressed while the numbered window is up.
    static func pageStep(keyCode: UInt16, page: Int, lastPage: Int) -> PageStep {
        switch keyCode {
        case 125, 124, 121: // Down / Right arrow / Page Down → next page
            return page < lastPage ? .move(to: page + 1) : .atEdge
        case 126, 123, 116: // Up / Left arrow / Page Up → previous page
            return page > 0 ? .move(to: page - 1) : .atEdge
        default:
            return .notPaging
        }
    }

    /// The page SPACE moves to, wrapping `lastPage` → first — or nil on a single page, where there
    /// is nothing to page and Space keeps its other meaning (dismiss the 聯想 suggestions and
    /// insert a literal space; with candidates up, commit the first one). Nil too past `lastPage`:
    /// the caller passes the last page of exact matches, and on a page of completions beyond it
    /// Space commits.
    static func spacePage(page: Int, lastPage: Int) -> Int? {
        guard lastPage > 0, page <= lastPage else { return nil }
        return (page + 1) % (lastPage + 1)
    }

    /// The text a picked association inserts. Associations are full phrases that START with the
    /// just-committed character (already in the document), so only the remainder after it is
    /// inserted (好 + association "好像" -> insert "像", giving 好像). Empty for a one-character
    /// phrase, which inserts nothing.
    static func associationSuffix(_ phrase: String) -> String {
        String(phrase.dropFirst())
    }
}

/// Space routing on a code with candidates on screen: the issue-#61 stroke confirmation and the
/// issue-#189 hold on an ambiguous 倉頡 code, as one decision that InputController only executes.
/// InputController keeps one, asks `swallowsSpaceRepeat(_:)` first for every key-down, `route`
/// in its candidate block, and calls `compositionChanged()` whenever the composition changes.
struct AmbiguousSpaceHold {
    /// What the controller knows about the composition when a key reaches its candidate block.
    struct Composition: Equatable {
        /// A 倉頡 code with no `*`: the only compositions the #189 hold applies to.
        var plainCangjie: Bool
        /// 速成, 倉頡 with `*`, or a code followed by completions: where #61 applies.
        var autoCompleted: Bool
        /// How many leading candidates match the code exactly; the rest are completions.
        var exactMatchCount: Int

        init(plainCangjie: Bool, autoCompleted: Bool, exactMatchCount: Int) {
            self.plainCangjie = plainCangjie
            self.autoCompleted = autoCompleted
            self.exactMatchCount = exactMatchCount
        }

        init(engine: InputEngine) {
            let wildcard = engine.composingText.contains("*")
            self.init(plainCangjie: engine is CangjieEngine && !wildcard,
                      autoCompleted: engine is SimplexEngine || wildcard
                          || engine.exactCandidateCount < engine.candidates.count,
                      exactMatchCount: engine.exactCandidateCount)
        }
    }

    enum Action: Equatable {
        /// Not this rule's key: route it as before.
        case none
        /// Swallow the key; the composition and the page on screen stay as they are.
        case swallow
        /// A code key while the code is held: commit the first candidate of the page on screen,
        /// then route the key again from idle to start the next code.
        case commitHeldThenRoute
    }

    /// Whether the first Space is holding this code's list (#189).
    private(set) var isHolding = false
    /// Whether this composition has had its one swallowed Space, by #61 or #189.
    private(set) var isConfirmed = false
    /// Whether the Space key that held a code may still be down. It follows the physical press,
    /// not the composition: a radical, a pick or Escape while Space is down ends the hold but not
    /// the press, and its auto-repeats would otherwise commit the next code or type spaces.
    private(set) var swallowsSpaceRepeats = false

    /// Asked first for every key-down: true for an auto-repeat of the Space press that held a code,
    /// which must reach nothing. Any fresh (non-repeat) Space press ends that, since every
    /// auto-repeat follows the press that started it; so a key-up adds nothing and is not needed.
    mutating func swallowsSpaceRepeat(_ event: NSEvent) -> Bool {
        guard event.keyCode == 49 else { return false }
        if !event.isARepeat { swallowsSpaceRepeats = false }
        return swallowsSpaceRepeats
    }

    /// Asked for a key that reaches the candidate block (candidates on screen).
    ///
    /// Space: the first one on a code is swallowed when #61 confirms the strokes or #189 holds an
    /// ambiguous plain 倉頡 code, and holds it whichever of the two took it. Later Spaces are the
    /// controller's (page or commit), as with both options off.
    /// While held, a key that extends a 倉頡 code (a–z radical or the `*` wildcard) finishes the
    /// held code instead: appending would replace the list the user is holding with another code's
    /// (wd + b is unmatched, wd + `*` a wildcard search).
    mutating func route(_ event: NSEvent, composition: Composition, holdEnabled: Bool,
                        strokeConfirmationEnabled: Bool) -> Action {
        if event.keyCode == 49 {
            let holds = KeyEventPolicy.spaceHoldsAmbiguousCode(
                enabled: holdEnabled, plainCangjie: composition.plainCangjie,
                exactMatchCount: composition.exactMatchCount, alreadyConfirmed: isConfirmed)
            let confirms = KeyEventPolicy.spaceConfirmsStroke(
                enabled: strokeConfirmationEnabled, autoCompletedCode: composition.autoCompleted,
                alreadyConfirmed: isConfirmed)
            guard holds || confirms else { return .none }
            isConfirmed = true
            if holds {
                isHolding = true
                swallowsSpaceRepeats = true
            }
            return .swallow
        }
        if isHolding, let ch = event.characters, ch.count == 1, let c = ch.first,
           CangjieEngine.radicals[c] != nil || c == "*" {
            return .commitHeldThenRoute
        }
        return .none
    }

    /// The composition changed (a key, backspace, commit, cancel, engine swap). Ends the hold and
    /// the confirmation; the repeat guard stays with the Space key until a fresh press.
    mutating func compositionChanged() {
        isHolding = false
        isConfirmed = false
    }
}

/// What InputController does with a key that one of the English rules (CapsLockSwitch,
/// QuickEnglish) answered for. One executor runs both, so they finish a composition the same way.
enum EnglishKeyAction: Equatable {
    /// Finish what is on screen (commit the first candidate on screen, or dismiss 聯想), then
    /// hand the event to the app.
    case finishThenPass
    /// Hand the event to the app and change nothing.
    case pass
    /// Not this rule's key: it goes on through handle() exactly as without the rule.
    case route
    /// An English letter: finish what is on screen, then KeyKey types this text itself.
    case finishThenInsert(String)
}

/// 臨時英數 (quick English), issue #203's Shift half, as in the original Yahoo! KeyKey for Mac:
/// Shift + a letter types that one English letter and the next key is Chinese again. The case
/// follows Caps Lock, not Shift: lowercase with the light off, uppercase with it on.
/// Turned off (Preferences.quickEnglishEnabled), Shift + a letter goes to the app, which types
/// the capital as the ABC keyboard does; anything composing is finished first either way.
/// ⌘/⌃/⌥ with Shift are left alone, so app shortcuts such as ⌘⇧S still work.
enum QuickEnglish {
    static func route(_ event: NSEvent, enabled: Bool) -> EnglishKeyAction {
        guard event.type == .keyDown, event.modifierFlags.contains(.shift),
              event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
              // The first character only, as the inline rule before this setting read it: an
              // event carrying more characters is still this rule's, and types its first letter.
              let letter = event.charactersIgnoringModifiers?.first,
              letter.isASCII, letter.isLetter else { return .route }
        guard enabled else { return .finishThenPass }
        let caps = event.modifierFlags.contains(.capsLock)
        return .finishThenInsert(caps ? letter.uppercased() : letter.lowercased())
    }
}

/// Caps Lock as the 中/英 switch (issues #203, #205), one decision InputController only executes.
/// With 以 Caps Lock（中／英）鍵切換中英文 on, the Caps Lock state carried by each event is the mode:
/// on is English, off is Chinese. Nothing is stored, so the mode cannot drift from the light.
enum CapsLockSwitch {
    typealias Action = EnglishKeyAction

    /// Caps Lock's virtual key code (kVK_CapsLock).
    static let capsLockKeyCode: UInt16 = 57

    /// The events InputController asks IMK for: modifier changes too, which is how a Caps Lock
    /// press reaches an input method. Not tied to the option, which can change mid-session.
    static let recognizedEvents: NSEvent.EventTypeMask = [.keyDown, .flagsChanged]

    static func route(_ event: NSEvent, enabled: Bool) -> Action {
        if event.type == .flagsChanged {
            // Reads only keyCode and modifierFlags: `characters` and `isARepeat` raise on a
            // flagsChanged event, and in an input method that takes typing down in every app.
            let turnedOn = enabled && event.keyCode == capsLockKeyCode
                && event.modifierFlags.contains(.capsLock)
            return turnedOn ? .finishThenPass : .pass
        }
        guard event.type == .keyDown else { return .pass }
        guard enabled, event.modifierFlags.contains(.capsLock) else { return .route }
        // English mode. KeyKey types letters itself: handed to the app, a letter would come out
        // in capitals, because the app applies Caps Lock and on a Mac Shift does not undo it.
        // ⌥, ⌘ and ⌃ leave the key to the app: ⌥ characters as on ABC, ⌘/⌃ as shortcuts. handle()
        // asks this before its ⌘/⌃ guard, so a shortcut also finishes a composition first.
        if event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
           let raw = event.charactersIgnoringModifiers, raw.count == 1, let letter = raw.first,
           letter.isASCII, letter.isLetter {
            let shift = event.modifierFlags.contains(.shift)
            return .finishThenInsert(shift ? raw.uppercased() : raw.lowercased())
        }
        // Digits, punctuation, Space, Return, Tab, Delete, arrows, Esc: half-width, from the app.
        return .finishThenPass
    }
}

// Pure input-session-lifecycle decisions for InputController.
// See InputController.deactivateServer(_:).
enum SessionEndPolicy {
    /// What must happen to the session's own state when it ends (issue #70). The caller hides
    /// the candidate window in every case; this decides only what to do with composition and
    /// suggestions.
    enum Action: Equatable {
        /// Nothing composing and nothing suggested: no state to clear.
        case idle
        /// 聯想 suggestions are showing with no composition. They are offers the user never typed,
        /// so they are dropped without inserting anything.
        case dismiss
        /// A composition is in progress: commit it, which also clears the marked text.
        case commit
    }

    /// The action for a session that is ending because the client lost focus — the user switched
    /// app, clicked another text field, or changed input source.
    ///
    /// A composition takes precedence over suggestions: it is the state holding text the user
    /// actually typed, so it must be committed rather than silently discarded.
    static func action(hasComposition: Bool, hasAssociations: Bool) -> Action {
        if hasComposition { return .commit }
        return hasAssociations ? .dismiss : .idle
    }
}

/// Finishing what is on screen before English (the finish in EnglishKeyAction, and 全形空白):
/// the engine side of InputController.finishOnScreen. A composition commits the first candidate
/// of the page on screen, the one Return commits; 拼音 commits its whole phrase, so nothing is
/// selected there; 聯想 alone is dismissed. A code no character matches has nothing to keep and
/// commits nothing, as Space, Return, punctuation and focus loss already do.
enum FinishOnScreen {
    /// Selects the first candidate of page `candidatePage` in `engine` when a composition will be
    /// committed, and returns what the controller does next.
    static func prepare(engine: InputEngine, hasAssociations: Bool,
                        candidatePage: Int, pageSize: Int) -> SessionEndPolicy.Action {
        let action = SessionEndPolicy.action(hasComposition: !engine.composingText.isEmpty,
                                             hasAssociations: hasAssociations)
        if action == .commit { selectFirstCandidate(engine: engine, page: candidatePage, pageSize: pageSize) }
        return action
    }

    /// The first candidate of the page on screen, so a commit takes a character the user can
    /// see: page 2's first, not page 1's. Not in 拼音, whose commit is the whole phrase.
    static func selectFirstCandidate(engine: InputEngine, page: Int, pageSize: Int) {
        guard !(engine is PhraseComposingEngine), !engine.candidates.isEmpty else { return }
        engine.selectCandidate(page * pageSize)
    }
}

// Whether user learning shapes the candidate order, and what gets counted (issues #85, #130).
//
// For 倉頡, 速成 and 聯想字詞, adaptive ordering counts how often each candidate is committed IN
// ITS OWN candidate list and orders that list by the count — most-committed first, with the
// built-in order deciding whenever counts are equal. See CandidateOrdering and
// CandidateUsageStore for the rule itself.
//
// 拼音 is deliberately NOT part of that: its ranking is out of scope for this change and keeps
// using the per-character bonus it always used (`bonus`/`characterToLearn` below, over
// UserFrequency). Both mechanisms answer to the SAME setting, so the toggle still means one thing
// to the user, and both are paused and ignored together when it is off.
//
// Adaptive ordering is ON by default. Turned off, candidates keep the static order the selected
// table and ranking give them (五代 its built-in corpus ranking, 三代 the original Yahoo! KeyKey
// line order, 拼音 and 聯想 the language model's own), so a typist who has memorised positions can
// rely on them. Counting is PAUSED, not erased: nothing new is counted, stored counts are ignored
// rather than deleted, and turning it back on resumes where it left off.
//
// InputController itself needs a live IMKServer and cannot be unit-tested, which is why the two
// decisions live here rather than inline at the call sites.
enum AdaptiveCandidateOrder {
    /// The count to sort `candidate` by within `list` — the stored count while adaptive ordering
    /// is on, zero when off.
    ///
    /// Zero is what makes the fallback work rather than a special case: every consumer sorts on
    /// this count first and falls back to the built-in order, so an all-zero answer leaves the
    /// 倉頡/速成 lists, the 拼音 walker's node candidates and the 聯想 list each with exactly the
    /// order they had before any learning. The engine tests pin that ("a fresh store preserves
    /// every untrained list exactly").
    static func count(of candidate: String, in list: CandidateListKey, enabled: Bool,
                      stored: (String, CandidateListKey) -> Int) -> Int {
        enabled ? stored(candidate, list) : 0
    }

    /// The usage a commit should credit: what the engine reported it is about to commit while
    /// adaptive ordering is on, nothing when off — the setting pauses counting as well as
    /// ignoring counts, so a user who turned it off is not still being counted.
    static func usageToRecord(_ pending: [CandidateUsage], enabled: Bool) -> [CandidateUsage] {
        enabled ? pending : []
    }

    /// Whether a commit may be learned from: the setting is on AND no app holds macOS secure
    /// input. The result is what the four write-side gates take as `enabled:`.
    ///
    /// Installed for all users (/Library/Input Methods), KeyKey keeps receiving keys while secure
    /// input is on — that is the point of installing it there — so what is typed then is typing
    /// the system was asked to protect, and neither store keeps it. The read side (`count`,
    /// `bonus`) still follows the setting alone, so a lock pauses learning without reordering any
    /// list the user already knows.
    static func recordsLearning(enabled: Bool, secureEventInput: Bool) -> Bool {
        enabled && !secureEventInput
    }

    // MARK: 拼音 — the per-character mechanism, unchanged from before this release

    /// The ranking bonus to apply for `char` — the learned bonus while adaptive ordering is on,
    /// zero when off. Consumed only by the 拼音 walker now that 倉頡/速成/聯想 count per list.
    static func bonus(for char: Character, enabled: Bool,
                      learned: (Character) -> Double) -> Double {
        enabled ? learned(char) : 0
    }

    /// The character to learn from a committed composition, or nil when there is nothing to learn.
    ///
    /// Only a commit whose WHOLE text is one character, because UserFrequency counts characters —
    /// a multi-character 拼音 commit has no single character to attribute. Still fed by EVERY
    /// mode's single-character commits, as before, because that is what 拼音 ranks by; dropping
    /// the 倉頡/速成 commits here would change 拼音's behaviour, which this release does not.
    static func characterToLearn(fromCommitted text: String, enabled: Bool) -> Character? {
        guard enabled, text.count == 1 else { return nil }
        return text.first
    }

    /// The character to learn from a picked 聯想 phrase, given the suffix that pick inserts
    /// (`KeyEventPolicy.associationSuffix`), or nil when there is nothing to learn.
    ///
    /// The FIRST character of the suffix — 係 for 關係 — whatever the phrase's length. This no
    /// longer orders the 聯想 list itself (`usageToRecord(forAssociationPhrase:)` does), but it
    /// still feeds 拼音, so it is kept for that.
    static func characterToLearn(fromAssociationSuffix suffix: String, enabled: Bool) -> Character? {
        guard enabled else { return nil }
        return suffix.first
    }

    /// The usage a picked 聯想 phrase should credit: the WHOLE phrase — 關係, not the continuation
    /// 係 the 聯想只顯示接續字 option may be displaying — in the list its trigger character opens.
    ///
    /// The trigger is the phrase's own first character, which is exactly how `AssociatedPhrases`
    /// buckets its lists, so the two cannot drift apart. The key carries no input mode and no
    /// input code on purpose: 倉頡 and 速成 show the same list after the same character and must
    /// share one set of counts.
    static func usageToRecord(forAssociationPhrase phrase: String, enabled: Bool) -> [CandidateUsage] {
        guard enabled, phrase.count >= 2, let trigger = phrase.first else { return [] }
        return [CandidateUsage(list: .association(trigger: trigger), candidate: phrase)]
    }
}
