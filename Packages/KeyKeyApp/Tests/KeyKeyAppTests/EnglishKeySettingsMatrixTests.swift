import XCTest
import AppKit
@testable import KeyKeyApp

// docs/shift-and-caps-lock.md's tables at the routing layer: for each combination of the two
// 2.21.0 settings, 臨時英數 (quickEnglishEnabled) and the Caps Lock switch (capsLockSwitchEnabled),
// with the light on and off, which rule claims a key and what it answers. CapsLockSwitchRoutingTests
// and QuickEnglishRoutingTests pin each rule alone. `decide` asks the rules in the order
// InputController.handle() does (the Caps Lock switch, then the ⌘/⌃ guard, then 臨時英數); that
// order itself is the formal-verify-yahoo-keykey-2-key-routing skill's to check.
//
// Out of scope: what an engine does with a key both rules pass on (`.chinese`, including the
// doc's starred rows where the app types a capital), and what "finish" commits, which
// FinishOnScreenTests covers per input method.
final class EnglishKeySettingsMatrixTests: XCTestCase {
    /// What happens to a key, before the engines see it.
    private enum Outcome: Equatable {
        /// KeyKey finishes what is on screen, then types this text.
        case types(String)
        /// KeyKey finishes what is on screen, then the app gets the key.
        case finishesThenApp
        /// The app gets the key and nothing on screen changes.
        case app
        /// Neither rule's key: it goes on to 全形空白, 聯想 and the input method (日 for `a`).
        case chinese
    }

    private func decide(_ event: NSEvent, capsSwitch: Bool, quickEnglish: Bool) -> Outcome {
        func outcome(_ action: EnglishKeyAction) -> Outcome? {
            switch action {
            case .route: return nil
            case .pass: return .app
            case .finishThenPass: return .finishesThenApp
            case .finishThenInsert(let text): return .types(text)
            }
        }
        if event.type == .flagsChanged {
            // handle() returns false for every modifier change: the app always gets it.
            return outcome(CapsLockSwitch.route(event, enabled: capsSwitch)) ?? .app
        }
        if let decided = outcome(CapsLockSwitch.route(event, enabled: capsSwitch)) { return decided }
        if KeyEventPolicy.isSystemShortcut(event.modifierFlags) { return .app }
        if let decided = outcome(QuickEnglish.route(event, enabled: quickEnglish)) { return decided }
        return .chinese
    }

    private func key(_ characters: String, keyCode: UInt16, _ flags: NSEvent.ModifierFlags,
                     ignoringModifiers: String? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: characters,
                         charactersIgnoringModifiers: ignoringModifiers ?? characters,
                         isARepeat: false, keyCode: keyCode)!
    }

    private func capsLockPress(turningOn on: Bool) -> NSEvent {
        let cg = CGEvent(keyboardEventSource: nil, virtualKey: 57, keyDown: true)!
        cg.type = .flagsChanged
        cg.flags = on ? .maskAlphaShift : []
        return NSEvent(cgEvent: cg)!
    }

    private func light(_ on: Bool) -> NSEvent.ModifierFlags { on ? .capsLock : [] }

    // MARK: Letters (the doc's first table)

    func testTheLettersTableRowByRowAtTheRoutingLayer() {
        // (light, 臨時英數, Caps Lock switch) → (`a`, Shift + `a`). A starred row's capital comes
        // from the app: KeyKey routes the key on as before (`chinese` here).
        let rows: [(light: Bool, quick: Bool, caps: Bool, a: Outcome, shiftA: Outcome)] = [
            (false, true, false, .chinese, .types("a")),
            (false, true, true, .chinese, .types("a")),
            (false, false, false, .chinese, .finishesThenApp),
            (false, false, true, .chinese, .finishesThenApp),
            (true, true, true, .types("a"), .types("A")),
            (true, false, true, .types("a"), .types("A")),
            (true, true, false, .chinese, .types("A")),
            (true, false, false, .chinese, .finishesThenApp),
        ]
        for row in rows {
            // macOS reports a letter with the light on as a capital; Shift + a as "A" either way.
            let a = key(row.light ? "A" : "a", keyCode: 0, light(row.light), ignoringModifiers: "a")
            let shiftA = key("A", keyCode: 0, light(row.light).union(.shift), ignoringModifiers: "A")
            let name = "light \(row.light) 臨時英數 \(row.quick) switch \(row.caps)"
            XCTAssertEqual(decide(a, capsSwitch: row.caps, quickEnglish: row.quick), row.a, "a, \(name)")
            XCTAssertEqual(decide(shiftA, capsSwitch: row.caps, quickEnglish: row.quick), row.shiftA,
                           "Shift + a, \(name)")
        }
    }

    func testTheDefaultsAreTheFirstRow() {
        // Registered defaults: 臨時英數 on, the Caps Lock switch off (PreferencesTests).
        let a = key("a", keyCode: 0, [])
        let shiftA = key("A", keyCode: 0, .shift)
        XCTAssertEqual(decide(a, capsSwitch: false, quickEnglish: true), .chinese)
        XCTAssertEqual(decide(shiftA, capsSwitch: false, quickEnglish: true), .types("a"))
    }

    // MARK: Other keys (the doc's second table), whatever 臨時英數 is

    func testOtherKeysInEnglishGoToTheAppAfterFinishingAndAsBeforeOtherwise() {
        let english = light(true)
        let keys: [(name: String, on: NSEvent, off: NSEvent)] = [
            ("1", key("1", keyCode: 18, english), key("1", keyCode: 18, [])),
            (",", key(",", keyCode: 43, english), key(",", keyCode: 43, [])),
            ("Space", key(" ", keyCode: 49, english), key(" ", keyCode: 49, [])),
            ("Shift + Space", key(" ", keyCode: 49, english.union(.shift)), key(" ", keyCode: 49, .shift)),
            ("Shift + 1", key("!", keyCode: 18, english.union(.shift), ignoringModifiers: "!"),
             key("!", keyCode: 18, .shift, ignoringModifiers: "!")),
            ("Return", key("\r", keyCode: 36, english), key("\r", keyCode: 36, [])),
            ("Esc", key("\u{1B}", keyCode: 53, english), key("\u{1B}", keyCode: 53, [])),
            ("⌥a", key("å", keyCode: 0, english.union(.option), ignoringModifiers: "a"),
             key("å", keyCode: 0, .option, ignoringModifiers: "a")),
        ]
        for quick in [true, false] {
            for k in keys {
                XCTAssertEqual(decide(k.on, capsSwitch: true, quickEnglish: quick), .finishesThenApp,
                               "\(k.name) in English, 臨時英數 \(quick)")
                XCTAssertEqual(decide(k.off, capsSwitch: true, quickEnglish: quick), .chinese,
                               "\(k.name), light off, 臨時英數 \(quick)")
                XCTAssertEqual(decide(k.on, capsSwitch: false, quickEnglish: quick), .chinese,
                               "\(k.name), switch off, 臨時英數 \(quick)")
                XCTAssertEqual(decide(k.off, capsSwitch: false, quickEnglish: quick), .chinese,
                               "\(k.name), switch and light off, 臨時英數 \(quick)")
            }
        }
    }

    func testShortcutsFinishFirstOnlyInEnglish() {
        for quick in [true, false] {
            for mod: NSEvent.ModifierFlags in [.command, .control] {
                let on = key("c", keyCode: 8, light(true).union(mod))
                let off = key("c", keyCode: 8, mod)
                XCTAssertEqual(decide(on, capsSwitch: true, quickEnglish: quick), .finishesThenApp)
                XCTAssertEqual(decide(off, capsSwitch: true, quickEnglish: quick), .app)
                XCTAssertEqual(decide(on, capsSwitch: false, quickEnglish: quick), .app)
                // ⌘⇧S is a shortcut, not 臨時英數.
                let save = key("S", keyCode: 1, mod.union(.shift), ignoringModifiers: "S")
                XCTAssertEqual(decide(save, capsSwitch: false, quickEnglish: quick), .app)
            }
        }
    }

    // MARK: Pressing Caps Lock (the doc's third table)

    func testPressingCapsLockFinishesOnlyWhenTheSwitchIsOnAndTheLightTurnsOn() {
        for quick in [true, false] {
            XCTAssertEqual(decide(capsLockPress(turningOn: true), capsSwitch: true, quickEnglish: quick),
                           .finishesThenApp)
            XCTAssertEqual(decide(capsLockPress(turningOn: false), capsSwitch: true, quickEnglish: quick), .app)
            // Switch off (the default): Caps Lock only changes the light; the composition stays.
            XCTAssertEqual(decide(capsLockPress(turningOn: true), capsSwitch: false, quickEnglish: quick), .app)
            XCTAssertEqual(decide(capsLockPress(turningOn: false), capsSwitch: false, quickEnglish: quick), .app)
        }
    }
}
