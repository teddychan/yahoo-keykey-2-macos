import XCTest
import AppKit
import KeyKeyEngine
@testable import KeyKeyApp

// Caps Lock as the 中/英 switch (issues #203, #205), driven with real NSEvents through the real
// CapsLockSwitch. InputController only executes its answer, so these are the routing decisions
// the IME makes for a Caps Lock press and for every key typed while the light is on.
final class CapsLockSwitchRoutingTests: XCTestCase {
    // MARK: Building real events

    /// A modifier change, as IMK delivers it: a flagsChanged event for the key that changed, with
    /// the modifier state after the change. Built from a CGEvent, which is what reaches an app.
    private func flagsChanged(keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        let cg = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true)!
        cg.type = .flagsChanged
        cg.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
        let event = NSEvent(cgEvent: cg)!
        XCTAssertEqual(event.type, .flagsChanged)
        return event
    }

    private func capsLock(on: Bool) -> NSEvent {
        flagsChanged(keyCode: 57, on ? [.capsLock] : [])
    }

    private func key(_ characters: String, keyCode: UInt16, _ flags: NSEvent.ModifierFlags = [],
                     ignoringModifiers: String? = nil, isRepeat: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: characters,
                         charactersIgnoringModifiers: ignoringModifiers ?? characters,
                         isARepeat: isRepeat, keyCode: keyCode)!
    }

    // MARK: What IMK delivers

    func testTheInputMethodAsksForKeyDownAndModifierChanges() {
        // Always both, whatever the option: IMK may ask once per session, and the option can be
        // turned on in between. With it off a modifier change is handed straight back.
        XCTAssertEqual(CapsLockSwitch.recognizedEvents, [.keyDown, .flagsChanged])
    }

    // MARK: Pressing Caps Lock

    func testTurningCapsLockOnFinishesWhatIsOnScreenAndHandsThePressToTheApp() {
        XCTAssertEqual(CapsLockSwitch.route(capsLock(on: true), enabled: true), .finishThenPass)
    }

    func testTurningCapsLockOffOnlyHandsThePressToTheApp() {
        // Nothing composes in English, so there is nothing to finish.
        XCTAssertEqual(CapsLockSwitch.route(capsLock(on: false), enabled: true), .pass)
    }

    func testOtherModifierChangesOnlyReachTheApp() {
        // Shift (56, 60), Control (59), Option (58) and Command (55), with the light off and on:
        // only key 57 is the switch, so Shift pressed in English mode finishes nothing.
        for keyCode: UInt16 in [56, 60, 59, 58, 55] {
            for lock: NSEvent.ModifierFlags in [[], [.capsLock]] {
                XCTAssertEqual(CapsLockSwitch.route(flagsChanged(keyCode: keyCode, lock.union(.shift)),
                                                    enabled: true), .pass, "key \(keyCode)")
            }
        }
    }

    // MARK: The option off: every event routes as on main

    func testWithTheOptionOffEveryModifierChangeOnlyReachesTheApp() {
        // On main, handle() returned false for anything but a keyDown and touched nothing.
        XCTAssertEqual(CapsLockSwitch.route(capsLock(on: true), enabled: false), .pass)
        XCTAssertEqual(CapsLockSwitch.route(capsLock(on: false), enabled: false), .pass)
        XCTAssertEqual(CapsLockSwitch.route(flagsChanged(keyCode: 56, .shift), enabled: false), .pass)
    }

    /// One of each kind of key: a radical, 臨時英數 (Shift + a letter), a digit, punctuation, the
    /// wildcard, Space, Shift + Space, Return, Delete, Escape, an arrow and ⌥ + a letter.
    private func everyKindOfKey(_ lock: NSEvent.ModifierFlags) -> [NSEvent] {
        [
            key("a", keyCode: 0, lock),
            key("A", keyCode: 0, lock.union(.shift), ignoringModifiers: "A"),
            key("1", keyCode: 18, lock),
            key(",", keyCode: 43, lock),
            key("*", keyCode: 28, lock.union(.shift), ignoringModifiers: "*"),
            key(" ", keyCode: 49, lock),
            key(" ", keyCode: 49, lock.union(.shift)),
            key("\r", keyCode: 36, lock),
            key("\u{7F}", keyCode: 51, lock),
            key("\u{1B}", keyCode: 53, lock),
            key("\u{F701}", keyCode: 125, lock.union([.numericPad, .function])),
            key("å", keyCode: 0, lock.union(.option), ignoringModifiers: "a"),
        ]
    }

    func testWithTheOptionOffEveryKeyRoutesAsBeforeWhateverTheLight() {
        // Caps Lock on still means what it meant on main: 臨時英數's case, nothing else.
        for lock: NSEvent.ModifierFlags in [[], [.capsLock]] {
            for event in everyKindOfKey(lock) {
                XCTAssertEqual(CapsLockSwitch.route(event, enabled: false), .route,
                               "\(event.keyCode) \(lock)")
            }
        }
    }

    // MARK: English mode (option on, light on)

    func testEnglishModeTypesLettersInLowercase() {
        // macOS has already applied Caps Lock to `characters`, and may have to
        // `charactersIgnoringModifiers`; KeyKey types the letter ABC types with the light off.
        let keyCodes: [Character: UInt16] = ["a": 0, "h": 4, "q": 12, "z": 6]
        for (letter, keyCode) in keyCodes {
            let upper = letter.uppercased()
            for ignoring in [String(letter), upper] {
                XCTAssertEqual(CapsLockSwitch.route(key(upper, keyCode: keyCode, .capsLock,
                                                        ignoringModifiers: ignoring), enabled: true),
                               .finishThenInsert(String(letter)), "\(letter) \(ignoring)")
            }
        }
    }

    func testEnglishModeTypesACapitalWithShift() {
        // On a Mac Shift does not undo Caps Lock, so ABC would type A either way; KeyKey gives
        // Shift its usual meaning.
        for ignoring in ["a", "A"] {
            XCTAssertEqual(CapsLockSwitch.route(key("A", keyCode: 0, [.capsLock, .shift],
                                                    ignoringModifiers: ignoring), enabled: true),
                           .finishThenInsert("A"))
        }
    }

    func testEnglishModeHandsEveryOtherKeyToTheAppHalfWidth() {
        // Finishing first is the second check: if a Caps Lock press was ever missed, no English
        // key reaches the app over a live composition. With nothing on screen it does nothing.
        let others = [
            key("1", keyCode: 18, .capsLock),
            key("!", keyCode: 18, [.capsLock, .shift], ignoringModifiers: "!"),
            key(",", keyCode: 43, .capsLock),
            key(";", keyCode: 41, .capsLock),
            key("*", keyCode: 28, [.capsLock, .shift], ignoringModifiers: "*"),
            key(" ", keyCode: 49, .capsLock),
            key(" ", keyCode: 49, [.capsLock, .shift]),            // a plain space, not 全形
            key("\r", keyCode: 36, .capsLock),
            key("\t", keyCode: 48, .capsLock),
            key("\u{7F}", keyCode: 51, .capsLock),
            key("\u{1B}", keyCode: 53, .capsLock),
            key("\u{F701}", keyCode: 125, [.capsLock, .numericPad, .function]),
            key("å", keyCode: 0, [.capsLock, .option], ignoringModifiers: "a"),   // ⌥ as on ABC
            key("Å", keyCode: 0, [.capsLock, .option, .shift], ignoringModifiers: "A"),
            key("é", keyCode: 14, .capsLock, ignoringModifiers: "é"),            // not ASCII
            key("v", keyCode: 9, [.capsLock, .command]),                          // ⌘V
            key("\u{1}", keyCode: 0, [.capsLock, .control], ignoringModifiers: "a"), // ⌃A
        ]
        for event in others {
            XCTAssertEqual(CapsLockSwitch.route(event, enabled: true), .finishThenPass,
                           "\(event.keyCode) \(event.modifierFlags)")
        }
    }

    // MARK: With a held 重碼 list (issue #189), in handle()'s order

    /// A 倉頡 session asking the real types in the order InputController.handle does: a modifier
    /// change goes to CapsLockSwitch before anything reads the key; a key-down asks the Space
    /// repeat guard, then CapsLockSwitch, then (with candidates up) AmbiguousSpaceHold. What the
    /// controller does with each answer is done here by hand, as in AmbiguousSpaceHoldRoutingTests.
    private final class Session {
        // 田木 (wd) is 果 and 困: an ambiguous code, so the first Space holds the list.
        let engine = CangjieEngine(table: CangjieTable(text: "wd\t果\nwd\t困\n"), tableVersion: "5")
        var hold = AmbiguousSpaceHold()
        var output = ""
        var passed: [UInt16] = []

        /// Returns what handle() would: true when the IME consumed the event.
        func handle(_ event: NSEvent) -> Bool {
            if event.type == .flagsChanged {
                if CapsLockSwitch.route(event, enabled: true) == .finishThenPass { finish() }
                return false
            }
            if hold.swallowsSpaceRepeat(event) { return true }
            switch CapsLockSwitch.route(event, enabled: true) {
            case .finishThenInsert(let text):
                finish(); output += text; return true
            case .finishThenPass:
                finish(); passed.append(event.keyCode); return false
            case .pass:
                return false
            case .route:
                break
            }
            if KeyEventPolicy.isSystemShortcut(event.modifierFlags) { return false }
            if !engine.candidates.isEmpty,
               hold.route(event, composition: .init(engine: engine), holdEnabled: true,
                          strokeConfirmationEnabled: false) == .swallow {
                return true
            }
            guard let ch = event.characters?.first, engine.handleKey(ch) else { return false }
            hold.compositionChanged()
            return true
        }

        /// selectFirstCandidateOnScreen + commitCurrent (page 0 here).
        private func finish() {
            guard !engine.composingText.isEmpty else { return }
            engine.selectCandidate(0)
            output += engine.commit()
            hold.compositionChanged()
        }
    }

    func testCapsLockWhileSpaceHoldsAListCommitsItAndTheHeldSpaceStillTypesNothing() {
        let session = Session()
        XCTAssertTrue(session.handle(key("w", keyCode: 13)))
        XCTAssertTrue(session.handle(key("d", keyCode: 2)))
        XCTAssertTrue(session.handle(key(" ", keyCode: 49)))               // holds 果 困
        XCTAssertEqual(session.engine.composingText, "田木")

        XCTAssertFalse(session.handle(capsLock(on: true)))                // the app sees it
        XCTAssertEqual(session.output, "果")                               // first on screen
        XCTAssertEqual(session.engine.composingText, "")

        // Space was never let go: its auto-repeats stay swallowed, in English mode too.
        let repeatSpace = key(" ", keyCode: 49, .capsLock, isRepeat: true)
        XCTAssertTrue(session.handle(repeatSpace))
        XCTAssertTrue(session.handle(repeatSpace))
        XCTAssertEqual(session.passed, [])

        XCTAssertTrue(session.handle(key("B", keyCode: 11, .capsLock, ignoringModifiers: "b")))
        XCTAssertTrue(session.handle(key("E", keyCode: 14, [.capsLock, .shift], ignoringModifiers: "E")))
        XCTAssertFalse(session.handle(key(" ", keyCode: 49, .capsLock)))  // a fresh Space: the app's
        XCTAssertEqual(session.output, "果bE")
        XCTAssertEqual(session.passed, [49])

        XCTAssertFalse(session.handle(capsLock(on: false)))
        XCTAssertTrue(session.handle(key("w", keyCode: 13)))              // Chinese again
        XCTAssertEqual(session.engine.composingText, "田")
    }

    func testAnEnglishKeyAfterAMissedPressCommitsTheCompositionFirst() {
        // The light came on while another app had focus, so no flagsChanged reached KeyKey.
        let session = Session()
        XCTAssertTrue(session.handle(key("w", keyCode: 13)))
        XCTAssertTrue(session.handle(key("d", keyCode: 2)))
        XCTAssertTrue(session.handle(key("A", keyCode: 0, .capsLock, ignoringModifiers: "a")))
        XCTAssertEqual(session.output, "果a")
        XCTAssertEqual(session.engine.composingText, "")
    }

    func testAShortcutAfterAMissedPressCommitsTheCompositionBeforeTheAppGetsIt() {
        // ⌘V would otherwise paste over the marked text while 田木 and its window stay live.
        for shortcut: NSEvent.ModifierFlags in [.command, .control] {
            let session = Session()
            XCTAssertTrue(session.handle(key("w", keyCode: 13)))
            XCTAssertTrue(session.handle(key("d", keyCode: 2)))
            XCTAssertFalse(session.handle(key("v", keyCode: 9, shortcut.union(.capsLock))))
            XCTAssertEqual(session.output, "果", "\(shortcut)")
            XCTAssertEqual(session.passed, [9])
            XCTAssertEqual(session.engine.composingText, "")
        }
    }

    func testWithTheLightOffAShortcutStillLeavesTheCompositionAlone() {
        // As on main: ⌘/⌃ go to the app and the composition stays.
        let session = Session()
        XCTAssertTrue(session.handle(key("w", keyCode: 13)))
        XCTAssertFalse(session.handle(key("v", keyCode: 9, .command)))
        XCTAssertEqual(session.engine.composingText, "田")
        XCTAssertEqual(session.output, "")
    }

    func testAKeyPassedToTheAppAfterAMissedPressCommitsTheCompositionFirst() {
        let session = Session()
        XCTAssertTrue(session.handle(key("w", keyCode: 13)))
        XCTAssertTrue(session.handle(key("d", keyCode: 2)))
        XCTAssertFalse(session.handle(key(",", keyCode: 43, .capsLock)))
        XCTAssertEqual(session.output, "果")                               // before the comma
        XCTAssertEqual(session.passed, [43])
        XCTAssertEqual(session.engine.composingText, "")
    }

    func testWithTheLightOffEveryKeyRoutesAsBefore() {
        for event in everyKindOfKey([]) {
            XCTAssertEqual(CapsLockSwitch.route(event, enabled: true), .route, "\(event.keyCode)")
        }
    }
}
