import XCTest
import AppKit
import KeyKeyEngine
@testable import KeyKeyApp

// The Space routing of issue #189 (重碼時，空白鍵先不出字) and issue #61 (以空白鍵確認字根), driven
// with real NSEvent key events, auto-repeats included, through the real AmbiguousSpaceHold and a
// real CangjieEngine.
//
// Every decision comes from AmbiguousSpaceHold. `Session.press` only asks it in the order
// InputController.handle does: `swallowsSpaceRepeat` for every key-down, then `route` when the
// key reaches the candidate block (candidates on screen). What the controller does with the
// answer (commit, pick, cancel, type a radical) each test does by hand, step by step, so nothing
// here re-decides a key.
final class AmbiguousSpaceHoldRoutingTests: XCTestCase {
    // 五代: 田木 (wd) is 果 and 困, 月 (b) is 月 alone, and 重 + 日 (za) has twelve matches, two
    // pages. wdhm is a made-up longer code, so with completions on wd has one after its matches.
    private static let table = """
    wd\t果
    wd\t困
    wdhm\t粿
    b\t月

    """ + "一二三四五六七八九十百千".map { "za\t\($0)" }.joined(separator: "\n")

    private final class Session {
        let engine: CangjieEngine
        var hold = AmbiguousSpaceHold()
        var output = ""
        let holdEnabled: Bool
        let strokeConfirmationEnabled: Bool

        init(holdEnabled: Bool, strokeConfirmation: Bool = false, completions: Bool = false) {
            engine = CangjieEngine(table: CangjieTable(text: AmbiguousSpaceHoldRoutingTests.table),
                                   tableVersion: "5", showsCompletions: { completions })
            self.holdEnabled = holdEnabled
            strokeConfirmationEnabled = strokeConfirmation
        }

        /// The answer InputController acts on for this key-down: `.swallow` from the repeat guard,
        /// else `route`'s action in the candidate block, else nil (the key never reaches `route`).
        func press(_ event: NSEvent) -> AmbiguousSpaceHold.Action? {
            if hold.swallowsSpaceRepeat(event) { return .swallow }
            guard !engine.candidates.isEmpty else { return nil }
            return hold.route(event, composition: .init(engine: engine), holdEnabled: holdEnabled,
                              strokeConfirmationEnabled: strokeConfirmationEnabled)
        }

        // What the controller does after an answer of `.none` or `.commitHeldThenRoute`.
        func typeCode(_ keys: String) {
            for key in keys {
                XCTAssertTrue(engine.handleKey(key))
                hold.compositionChanged()
            }
        }

        func commit(candidate index: Int = 0) {
            engine.selectCandidate(index)
            output += engine.commit()
            hold.compositionChanged()
        }

        func cancel() {
            _ = engine.commit()
            hold.compositionChanged()
        }
    }

    private func key(_ characters: String, keyCode: UInt16, isRepeat: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                         windowNumber: 0, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: isRepeat,
                         keyCode: keyCode)!
    }

    private var space: NSEvent { key(" ", keyCode: 49) }
    private var spaceRepeat: NSEvent { key(" ", keyCode: 49, isRepeat: true) }
    private var b: NSEvent { key("b", keyCode: 11) }
    private var w: NSEvent { key("w", keyCode: 13) }
    private var star: NSEvent { key("*", keyCode: 28) }
    private var two: NSEvent { key("2", keyCode: 19) }
    private var escape: NSEvent { key("\u{1b}", keyCode: 53) }

    // MARK: Finding 1: the repeat guard follows the physical Space press

    func testRepeatsOfTheHoldingPressAreSwallowedWhileTheCodeIsHeld() {
        let s = Session(holdEnabled: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertTrue(s.hold.isHolding)
        XCTAssertEqual(s.press(spaceRepeat), .swallow)
        XCTAssertEqual(s.press(spaceRepeat), .swallow)
        XCTAssertEqual(s.engine.composingText, "田木")
    }

    func testRepeatsOfTheHoldingPressAreSwallowedAfterANewRadical() {
        // wd, Space held down, b before Space is released: b commits 果 and starts 月, and the
        // repeats still coming from the first press must not commit 月.
        let s = Session(holdEnabled: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertEqual(s.press(b), .commitHeldThenRoute)
        s.commit()
        XCTAssertEqual(s.press(b), nil) // from idle: the engine takes it
        s.typeCode("b")
        XCTAssertEqual(s.press(spaceRepeat), .swallow)
        XCTAssertEqual(s.press(spaceRepeat), .swallow)
        XCTAssertEqual(s.output, "果")
        XCTAssertEqual(s.engine.composingText, "月")
    }

    func testRepeatsOfTheHoldingPressAreSwallowedAfterAPick() {
        // wd, Space held down, 2 picks 困: the repeats reach nothing (no 聯想 paging, no space).
        let s = Session(holdEnabled: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertEqual(s.press(two), AmbiguousSpaceHold.Action.none)
        s.commit(candidate: 1)
        XCTAssertEqual(s.press(spaceRepeat), .swallow)
        XCTAssertEqual(s.output, "困")
    }

    func testRepeatsOfTheHoldingPressAreSwallowedAfterEscape() {
        let s = Session(holdEnabled: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertEqual(s.press(escape), AmbiguousSpaceHold.Action.none)
        s.cancel()
        XCTAssertEqual(s.press(spaceRepeat), .swallow)
        XCTAssertEqual(s.output, "")
    }

    func testAFreshSpacePressEndsTheGuard() {
        // wd, Space (held), b, then Space released and pressed again: the new press types 月, and
        // its own repeats are ordinary spaces, as they are with the option off.
        let s = Session(holdEnabled: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertEqual(s.press(b), .commitHeldThenRoute)
        s.commit()
        s.typeCode("b")
        XCTAssertEqual(s.press(space), AmbiguousSpaceHold.Action.none)
        s.commit()
        XCTAssertEqual(s.output, "果月")
        XCTAssertEqual(s.press(spaceRepeat), nil)
    }

    // MARK: Finding 2: every branch that swallows a Space on an ambiguous code holds it

    func testStrokeConfirmationOnAnAmbiguousCodeHoldsIt() {
        // Completions on, so wd is auto-completed and #61 would take its first Space. With the
        // #189 option on as well, that Space holds the code: b commits 果 and starts 月.
        let s = Session(holdEnabled: true, strokeConfirmation: true, completions: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertTrue(s.hold.isHolding)
        XCTAssertEqual(s.press(b), .commitHeldThenRoute)
        s.commit()
        s.typeCode("b")
        XCTAssertEqual(s.press(space), AmbiguousSpaceHold.Action.none)
        s.commit()
        XCTAssertEqual(s.output, "果月")
    }

    func testStrokeConfirmationOnAnAmbiguousCodeSwallowsItsRepeats() {
        let s = Session(holdEnabled: true, strokeConfirmation: true, completions: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertEqual(s.press(two), AmbiguousSpaceHold.Action.none)
        s.commit(candidate: 1)
        XCTAssertEqual(s.press(spaceRepeat), .swallow)
    }

    // MARK: Finding 3: `*` while held starts the next code

    func testWildcardWhileHeldCommitsTheHeldCandidateAndStartsANewCode() {
        // wd, Space, *: the held 果 is committed and * starts a fresh wildcard code, so no `wd*`
        // match ever replaces the list the user was holding.
        let s = Session(holdEnabled: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertEqual(s.press(star), .commitHeldThenRoute)
        s.commit()
        XCTAssertEqual(s.press(star), nil) // from idle: the controller starts a wildcard code
        s.typeCode("*")
        XCTAssertEqual(s.output, "果")
        XCTAssertEqual(s.engine.composingText, "*")
    }

    // MARK: Option off: routing exactly as on main

    func testOptionOffLeavesEveryKeyToTheOldRouting() {
        // Off: Space commits 果 (the controller's commit branch), its repeats are literal spaces,
        // and radicals and `*` extend the code.
        let s = Session(holdEnabled: false)
        s.typeCode("wd")
        XCTAssertEqual(s.press(b), AmbiguousSpaceHold.Action.none)
        XCTAssertEqual(s.press(star), AmbiguousSpaceHold.Action.none)
        XCTAssertEqual(s.press(space), AmbiguousSpaceHold.Action.none)
        s.commit()
        XCTAssertEqual(s.press(spaceRepeat), nil)
        XCTAssertEqual(s.press(spaceRepeat), nil)
        XCTAssertFalse(s.hold.isHolding)
    }

    func testOptionOffStrokeConfirmationIsUnchanged() {
        // #61 alone: the first Space on an auto-completed code is swallowed and holds nothing, the
        // second is the controller's, and a radical still extends the code.
        let s = Session(holdEnabled: false, strokeConfirmation: true, completions: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertFalse(s.hold.isHolding)
        XCTAssertEqual(s.press(spaceRepeat), AmbiguousSpaceHold.Action.none)
        XCTAssertEqual(s.press(space), AmbiguousSpaceHold.Action.none)
        XCTAssertEqual(s.press(w), AmbiguousSpaceHold.Action.none)
    }

    // MARK: The rest of the hold

    func testAUniqueCodeIsNeverHeld() {
        let s = Session(holdEnabled: true)
        s.typeCode("b")
        XCTAssertEqual(s.press(space), AmbiguousSpaceHold.Action.none)
        XCTAssertFalse(s.hold.isHolding)
    }

    func testTheSecondSpaceOnAHeldCodeIsTheControllers() {
        // It commits a one-page list or turns the page of a longer one, as Space does when off.
        let s = Session(holdEnabled: true)
        s.typeCode("za")
        XCTAssertEqual(s.press(space), .swallow)
        XCTAssertEqual(s.press(space), AmbiguousSpaceHold.Action.none)
        XCTAssertEqual(s.press(space), AmbiguousSpaceHold.Action.none)
    }

    func testNonCodeKeysWhileHeldAreTheControllers() {
        // Digits pick, Return commits, Backspace edits, arrows page.
        let s = Session(holdEnabled: true)
        s.typeCode("wd")
        XCTAssertEqual(s.press(space), .swallow)
        for event in [two, key("\r", keyCode: 36), key("\u{7f}", keyCode: 51),
                      key("\u{F701}", keyCode: 125), escape] {
            XCTAssertEqual(s.press(event), AmbiguousSpaceHold.Action.none)
        }
    }

    func testAWildcardCodeIsNotHeld() {
        let s = Session(holdEnabled: true)
        s.typeCode("w*")
        XCTAssertEqual(s.press(space), AmbiguousSpaceHold.Action.none)
        XCTAssertFalse(s.hold.isHolding)
    }
}
