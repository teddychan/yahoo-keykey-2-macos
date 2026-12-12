import XCTest
import AppKit
import KeyKeyEngine
@testable import KeyKeyApp

// What the switch to English leaves behind (round 1 finding b on PR 215): a Caps Lock press with
// the switch on, and Shift + a letter with 臨時英數 on or off, finish what is on screen before
// English. FinishOnScreen is the engine side of that finish, which InputController.finishOnScreen
// runs; the controller then inserts what engine.commit() returns (commitCurrent), so these tests
// read the committed text from the same call.
final class FinishOnScreenTests: XCTestCase {
    private let pageSize = 9

    private func key(_ characters: String, keyCode: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)!
    }

    private func capsLockOn() -> NSEvent {
        let cg = CGEvent(keyboardEventSource: nil, virtualKey: 57, keyDown: true)!
        cg.type = .flagsChanged
        cg.flags = CGEventFlags(rawValue: UInt64(NSEvent.ModifierFlags.capsLock.rawValue))
        return NSEvent(cgEvent: cg)!
    }

    /// Every switch to English that finishes first: the Caps Lock press, Shift + a with 臨時英數 on
    /// and with it off.
    private func englishSwitches() -> [(String, EnglishKeyAction)] {
        [("Caps Lock on", CapsLockSwitch.route(capsLockOn(), enabled: true)),
         ("Shift+a, 臨時英數 on", QuickEnglish.route(key("A", keyCode: 0, .shift), enabled: true)),
         ("Shift+a, 臨時英數 off", QuickEnglish.route(key("A", keyCode: 0, .shift), enabled: false))]
    }

    private func finishes(_ action: EnglishKeyAction) -> Bool {
        switch action {
        case .finishThenPass, .finishThenInsert: return true
        case .pass, .route: return false
        }
    }

    /// 倉頡 with twelve characters on `a`, so the list has a second page, and `ab` = 明.
    private func makeCangjie() -> CangjieEngine {
        let twelve = "日曰甲乙丙丁戊己庚辛壬癸".map { "a\t\($0)" }.joined(separator: "\n")
        return CangjieEngine(table: CangjieTable(text: twelve + "\nab\t明"), tableVersion: "5")
    }

    func testEverySwitchToEnglishFinishesFirst() {
        for (name, action) in englishSwitches() {
            XCTAssertTrue(finishes(action), name)
        }
    }

    func testCommitsTheFirstCandidateOfThePageOnScreen() {
        for (name, _) in englishSwitches() {
            for (page, expected) in [(0, "日"), (1, "辛")] {   // 辛 is the tenth: page 2's first
                let engine = makeCangjie()
                XCTAssertTrue(engine.handleKey("a"))
                XCTAssertEqual(FinishOnScreen.prepare(engine: engine, hasAssociations: false,
                                                      candidatePage: page, pageSize: pageSize),
                               .commit, name)
                XCTAssertEqual(engine.commit(), expected, "\(name), page \(page + 1)")
            }
        }
    }

    func testCompositionWinsOverAssociations() {
        let engine = makeCangjie()
        XCTAssertTrue(engine.handleKey("a"))
        XCTAssertEqual(FinishOnScreen.prepare(engine: engine, hasAssociations: true,
                                              candidatePage: 0, pageSize: pageSize), .commit)
        XCTAssertEqual(engine.commit(), "日")
    }

    func testAssociationsAloneAreDismissedAndInsertNothing() {
        let engine = makeCangjie()
        XCTAssertEqual(FinishOnScreen.prepare(engine: engine, hasAssociations: true,
                                              candidatePage: 0, pageSize: pageSize), .dismiss)
        XCTAssertEqual(FinishOnScreen.prepare(engine: engine, hasAssociations: false,
                                              candidatePage: 0, pageSize: pageSize), .idle)
    }

    func testPinyinTypesItsWholePhraseNotAPick() {
        let engine = PinyinEngine(
            syllableTable: PinyinSyllableTable(text: "ni\tㄋㄧ\nhao\tㄏㄠ"),
            index: TonelessLanguageModelIndex(text: "ㄋㄧ 你 -3.0\nㄏㄠ 好 -3.0\nㄋㄧ-ㄏㄠ 你好 -5.0"))
        for ch in "nihao" { _ = engine.handleKey(ch) }
        XCTAssertEqual(FinishOnScreen.prepare(engine: engine, hasAssociations: false,
                                              candidatePage: 0, pageSize: pageSize), .commit)
        XCTAssertEqual(engine.commit(), "你好")
    }

    // A code no character matches has nothing to keep: it is dropped on the switch to English,
    // as Space, Return, punctuation and focus loss drop it. A documented choice, not an oversight
    // (docs/shift-and-caps-lock.md).
    func testANoMatchCodeIsDroppedAsEverywhereElse() {
        for (name, _) in englishSwitches() {
            let engine = makeCangjie()
            XCTAssertTrue(engine.handleKey("b"))          // 月: no character on this code
            XCTAssertEqual(engine.composingText, "月")
            XCTAssertEqual(engine.candidates, [])
            XCTAssertEqual(FinishOnScreen.prepare(engine: engine, hasAssociations: false,
                                                  candidatePage: 0, pageSize: pageSize),
                           .commit, name)
            XCTAssertEqual(engine.commit(), "", name)
            XCTAssertEqual(engine.composingText, "", name)
        }
    }
}
