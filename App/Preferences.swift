import Cocoa
import KeyKeyEngine

// Which Cangjie decomposition table (and, for the Yahoo table, candidate order) the
// 倉頡/速成 engines use. 五代 keeps the standard McBopomofo LM ranking; 三代 uses the
// original Yahoo! KeyKey table (cj-ext.cin) and its native candidate order.
enum CangjieVersion: String {
    case v5 = "5"          // 五代倉頡 (default) — bundled ibus cangjie5 table + LM ranking
    case v3 = "3"          // 三代倉頡 — Yahoo! KeyKey cj-ext table + native order
}

// Which key selects an associated phrase (聯想) in the numbered candidate window.
// `.number` keeps the classic direct 1–9 pick; `.shift` requires Shift+1–9 so a bare
// 1–9 types the digit instead — smoother when mixing numbers with Chinese (issue #52).
enum AssociationTrigger: String {
    case number = "number"   // default — plain 1–9 picks
    case shift  = "shift"    // Shift+1–9 picks; plain 1–9 types the digit
}

// Which 注音 keyboard the ㄅ半 engine reads keys through — 大千 (the layout printed on Taiwanese
// keyboards, and the original Yahoo! KeyKey's default), 倚天, or 許氏. Unlike CangjieVersion and
// AssociationTrigger above, this is NOT a second app-level enum over the same raw values: the
// engine already owns ZhuyinKeyboardLayout.Identifier, whose cases ARE the persisted strings, so
// a twin here could only drift from the layouts that actually exist.
typealias ZhuyinLayout = ZhuyinKeyboardLayout.Identifier

// Typed accessors for the user-facing settings, persisted in the IME process's
// standard UserDefaults. Read live (no caching) so changes apply without restarting.
enum Preferences {
    private enum Key {
        static let candidateFontSize = "candidateFontSize"
        static let associatedPhrasesEnabled = "associatedPhrasesEnabled"
        static let fullWidthPunctuationEnabled = "fullWidthPunctuationEnabled"
        static let outputSimplifiedEnabled = "outputSimplifiedEnabled"
        static let cangjieVersion = "cangjieVersion"
        static let associationContinuationOnly = "associationContinuationOnly"
        static let codeHintEnabled = "codeHintEnabled"
        static let associationSelectionTrigger = "associationSelectionTrigger"
        static let strokeConfirmationEnabled = "strokeConfirmationEnabled"
        static let ambiguousCodeSpaceHoldEnabled = "ambiguousCodeSpaceHoldEnabled"
        static let completionsEnabled = "completionsEnabled"
        static let adaptiveCandidateOrderEnabled = "adaptiveCandidateOrderEnabled"
        static let zhuyinLayout = "zhuyinLayout"
        static let zhuyinSmartEnabled = "zhuyinSmartEnabled"
        static let shiftSpaceFullWidthSpaceEnabled = "shiftSpaceFullWidthSpaceEnabled"
        static let capsLockSwitchEnabled = "capsLockSwitchEnabled"
        static let quickEnglishEnabled = "quickEnglishEnabled"
        #if KEYKEY_USER_PHRASES
        // Longer than 15 bytes on purpose: tools/build-app.sh looks for it in the release binary,
        // and a shorter literal is packed into the instructions where `strings` can't see it.
        static let userPhrasesOnlyEnabled = "userPhrasesOnlyEnabled"
        #endif
    }

    static let minFontSize: CGFloat = 14
    static let maxFontSize: CGFloat = 28
    static let defaultFontSize: CGFloat = 18

    // Register defaults once at process start so first launch reads sensible values.
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.candidateFontSize: Double(defaultFontSize),
            Key.associatedPhrasesEnabled: true,
            Key.fullWidthPunctuationEnabled: true,
            Key.outputSimplifiedEnabled: false,
            Key.cangjieVersion: CangjieVersion.v5.rawValue,
            Key.associationContinuationOnly: false,
            Key.codeHintEnabled: false,
            Key.associationSelectionTrigger: AssociationTrigger.number.rawValue,
            Key.strokeConfirmationEnabled: false,
            Key.ambiguousCodeSpaceHoldEnabled: false,
            Key.completionsEnabled: false,
            Key.adaptiveCandidateOrderEnabled: true,
            Key.zhuyinLayout: ZhuyinLayout.dachen.rawValue,
            Key.zhuyinSmartEnabled: false,
            Key.shiftSpaceFullWidthSpaceEnabled: false,
            // The Caps Lock switch is opt-in; 臨時英數 is on, as it always was (see CapsLockSwitch,
            // QuickEnglish).
            Key.capsLockSwitchEnabled: false,
            Key.quickEnglishEnabled: true,
        ])
        #if KEYKEY_USER_PHRASES
        UserDefaults.standard.register(defaults: [Key.userPhrasesOnlyEnabled: false])
        #endif
    }

    static var candidateFontSize: CGFloat {
        get {
            let raw = CGFloat(UserDefaults.standard.double(forKey: Key.candidateFontSize))
            return min(max(raw, minFontSize), maxFontSize)
        }
        set {
            UserDefaults.standard.set(Double(min(max(newValue, minFontSize), maxFontSize)),
                                      forKey: Key.candidateFontSize)
        }
    }

    static var associatedPhrasesEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.associatedPhrasesEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.associatedPhrasesEnabled) }
    }

    static var fullWidthPunctuationEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.fullWidthPunctuationEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.fullWidthPunctuationEnabled) }
    }

    static var outputSimplifiedEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.outputSimplifiedEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.outputSimplifiedEnabled) }
    }

    // Selected Cangjie table; unknown/absent falls back to 五代 (the registered default).
    static var cangjieVersion: CangjieVersion {
        get { CangjieVersion(rawValue: UserDefaults.standard.string(forKey: Key.cangjieVersion) ?? "") ?? .v5 }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Key.cangjieVersion) }
    }

    // When true, the 聯想 (associated-phrase) candidate window shows only the continuation
    // after the just-committed character (係／心／於) instead of the whole word (關係／關心／
    // 關於) — the classic Yahoo! KeyKey display. Off by default (shows the whole word).
    static var associationContinuationOnly: Bool {
        get { UserDefaults.standard.bool(forKey: Key.associationContinuationOnly) }
        set { UserDefaults.standard.set(newValue, forKey: Key.associationContinuationOnly) }
    }

    // When true, the candidate window shows each single character's 倉頡 code as radical glyphs
    // (反查/拆碼提示). Off by default; read live so the menu/Settings toggle applies immediately.
    static var codeHintEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.codeHintEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.codeHintEnabled) }
    }

    // Which key selects an associated phrase; unknown/absent falls back to plain number keys.
    static var associationSelectionTrigger: AssociationTrigger {
        get { AssociationTrigger(rawValue: UserDefaults.standard.string(forKey: Key.associationSelectionTrigger) ?? "") ?? .number }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Key.associationSelectionTrigger) }
    }

    // When true, an auto-completed composition — 速成, or 倉頡 with a `*` wildcard — needs one
    // Space press to CONFIRM the typed strokes before Space resumes its usual paging/commit
    // role (issue #61). Off by default, so existing users see no change.
    static var strokeConfirmationEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.strokeConfirmationEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.strokeConfirmationEnabled) }
    }

    // When true, a plain 倉頡 code that matches more than one character needs one Space press
    // before Space commits: the first Space only holds the candidate list; 1–9 pick, a second Space
    // does what Space does with the option off (commit, or page a multi-page list), and the next
    // radical commits the first candidate on screen (issue #189, the Microsoft 倉頡 habit). A code
    // with one match still commits on Space. Off by default, so existing users see no change.
    static var ambiguousCodeSpaceHoldEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.ambiguousCodeSpaceHoldEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.ambiguousCodeSpaceHoldEnabled) }
    }

    // When true, 倉頡 and 速成 list completions after the exact matches: typing 竹 also offers 我
    // (竹手戈), as 竹* would. Off by default, so each code offers only its own characters.
    static var completionsEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.completionsEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.completionsEnabled) }
    }

    // The 注音 keyboard layout; unknown/absent falls back to 大千 (the registered default), which
    // is both the layout on a Taiwanese keyboard and the one the original Yahoo! KeyKey shipped.
    // 智慧選字: 注音 composes whole sentences and the language model picks the characters (好打注音),
    // instead of one character per syllable (ㄅ半). Off by default, so anyone already typing ㄅ半
    // one character at a time keeps that until they opt in.
    static var zhuyinSmartEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.zhuyinSmartEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.zhuyinSmartEnabled) }
    }

    static var zhuyinLayout: ZhuyinLayout {
        get { ZhuyinLayout(rawValue: UserDefaults.standard.string(forKey: Key.zhuyinLayout) ?? "") ?? .dachen }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Key.zhuyinLayout) }
    }

    // When true (the default), each candidate the user commits in 倉頡, 速成, 注音 or 聯想 is counted
    // within its OWN candidate list, and the list is ordered by that count — most-committed
    // first, built-in order deciding equal counts. 拼音 is out of that scheme and keeps ranking by
    // the per-character count it always used, but the SAME flag gates it, so the toggle still
    // means one thing to the user. Off, the built-in order stands everywhere and nothing is
    // counted; see AdaptiveCandidateOrder, which holds the decisions this drives, issue #85 for
    // why a typist who has memorised the order wants that, and issue #130 for why the count
    // decides the order on its own rather than adjusting a dictionary score.
    static var adaptiveCandidateOrderEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.adaptiveCandidateOrderEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.adaptiveCandidateOrderEnabled) }
    }

    // When true, Shift + Space types a full-width space (　) in every input method, committing
    // anything being composed first (issue #135). Off by default, so Shift + Space keeps
    // behaving exactly like Space until the user opts in.
    static var shiftSpaceFullWidthSpaceEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.shiftSpaceFullWidthSpaceEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.shiftSpaceFullWidthSpaceEnabled) }
    }

    // When true, Caps Lock switches between 中文 and English (issues #203, #205): with the light
    // on KeyKey types English, with it off the active input method (see CapsLockSwitch). Off by
    // default, because it takes Caps Lock away as a way to type capitals while KeyKey is active;
    // the original Yahoo! KeyKey for Mac had it always on. docs/shift-and-caps-lock.md lists every
    // combination.
    static var capsLockSwitchEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.capsLockSwitchEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.capsLockSwitchEnabled) }
    }

    // 臨時英數: when true, Shift + a letter types that one English letter, lowercase, or uppercase
    // with Caps Lock on (see QuickEnglish). On by default, as in the original Yahoo! KeyKey for Mac.
    // Off, Shift + a letter goes to the app, which types the capital.
    static var quickEnglishEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.quickEnglishEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.quickEnglishEnabled) }
    }

    #if KEYKEY_USER_PHRASES
    // 只用我的詞語 (issue #188, Debug builds only): the 聯想 list offers only the phrases in the
    // user's file, or the built-in list when the file has none. Off by default. Read on every
    // commit, so a change applies to the next 聯想 list.
    static var userPhrasesOnlyEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Key.userPhrasesOnlyEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Key.userPhrasesOnlyEnabled) }
    }
    #endif
}

extension Notification.Name {
    // Posted after SharedResources rebuilds its Cangjie/Simplex tables for a new version.
    static let cangjieVersionChanged = Notification.Name("YahooKeyKeyCangjieVersionChanged")
    // Posted after the 注音鍵盤 setting changes, from Settings or the input menu. Nothing is
    // rebuilt in SharedResources for it — the ㄅ半 table is the same whichever keyboard types it,
    // so only the live engines need swapping (see InputController.rebuildActiveEngine).
    static let zhuyinLayoutChanged = Notification.Name("YahooKeyKeyZhuyinLayoutChanged")
    #if KEYKEY_USER_PHRASES
    // Posted after the input menu flips 聯想字詞, so an open Settings window greys the 我的聯想詞
    // rows out (or back in). Debug builds only, with the rows it serves.
    static let associatedPhrasesToggled = Notification.Name("YahooKeyKeyAssociatedPhrasesToggled")
    #endif
}
