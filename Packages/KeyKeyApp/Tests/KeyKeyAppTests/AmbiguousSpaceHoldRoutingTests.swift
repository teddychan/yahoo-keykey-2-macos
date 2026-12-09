import XCTest
import AppKit
import KeyKeyEngine
@testable import KeyKeyApp

// Key sequences for the issue-#189 option (重碼時，空白鍵先不出字), driven with real NSEvent key
// events — auto-repeats included — through AmbiguousSpaceHold and a real CangjieEngine.
//
// `Typist` replays the slice of InputController.handle() these keys reach while a plain 倉頡
// composition has candidates on screen: the AmbiguousSpaceHold decision first, then Space paging
// through the exact matches (KeyEventPolicy.spacePage) or committing the first candidate of the
// page, and radical keys feeding the engine. Each action is applied the way the controller applies
// it, so a wrong decision shows up as wrong text, not just a wrong enum value.
final class AmbiguousSpaceHoldRoutingTests: XCTestCase {
    private static let pageSize = 9

    // 五代: 田木 (wd) is 果 and 困, 月 (b) is 月 alone, and 重 + 日 (za) has twelve matches so
    // its exact candidates (一 … 千) fill two pages, with 十 first on page 2.
    private static let table = """
    wd\t果
    wd\t困
    b\t月

    """ + "一二三四五六七八九十百千".map { "za\t\($0)" }.joined(separator: "\n")

    private final class Typist {
        let engine = CangjieEngine(table: CangjieTable(text: AmbiguousSpaceHoldRoutingTests.table),
                                   tableVersion: "5")
        var hold = AmbiguousSpaceHold()
        var page = 0
        var output = ""
        let enabled: Bool

        init(enabled: Bool) { self.enabled = enabled }

        func press(_ event: NSEvent) {
            if !engine.candidates.isEmpty {
                switch hold.route(event, enabled: enabled,
                                  plainCangjie: !engine.composingText.contains("*"),
                                  exactMatchCount: engine.exactCandidateCount,
                                  alreadyConfirmed: false) {
                case .hold, .ignoreRepeat:
                    return
                case .commitHeldThenRoute:
                    engine.selectCandidate(page * Typist.pageSize)
                    commit()
                    return press(event)
                case .none:
                    break
                }
                if event.keyCode == 49 {
                    let lastPage = (engine.exactCandidateCount - 1) / Typist.pageSize
                    if let next = KeyEventPolicy.spacePage(page: page, lastPage: lastPage) {
                        page = next
                        return
                    }
                }
            }
            if event.keyCode == 49 {
                guard !engine.composingText.isEmpty else { output += " "; return }
                if !engine.candidates.isEmpty { engine.selectCandidate(page * Typist.pageSize) }
                commit()
                return
            }
            if let ch = event.characters?.first, engine.handleKey(ch) {
                page = 0
                hold.reset()
            }
        }

        private func commit() {
            output += engine.commit()
            page = 0
            hold.reset()
        }

        static let pageSize = AmbiguousSpaceHoldRoutingTests.pageSize
    }

    private func key(_ characters: String, keyCode: UInt16, isRepeat: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                         windowNumber: 0, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: isRepeat,
                         keyCode: keyCode)!
    }

    private var space: NSEvent { key(" ", keyCode: 49) }
    private var spaceRepeat: NSEvent { key(" ", keyCode: 49, isRepeat: true) }
    private var w: NSEvent { key("w", keyCode: 13) }
    private var d: NSEvent { key("d", keyCode: 2) }
    private var b: NSEvent { key("b", keyCode: 11) }
    private var z: NSEvent { key("z", keyCode: 6) }
    private var a: NSEvent { key("a", keyCode: 0) }

    private func type(_ events: [NSEvent], enabled: Bool) -> Typist {
        let typist = Typist(enabled: enabled)
        events.forEach(typist.press)
        return typist
    }

    // MARK: Finding 1 — holding Space down

    func testAutoRepeatSpaceDoesNothingWhileTheCodeIsHeld() {
        // wd, then Space held down: the press holds the list, and none of the auto-repeats commit
        // 果, type a space or page anything.
        let typist = type([w, d, space, spaceRepeat, spaceRepeat, spaceRepeat], enabled: true)
        XCTAssertEqual(typist.output, "")
        XCTAssertEqual(typist.engine.composingText, "田木")
        XCTAssertEqual(typist.page, 0)
    }

    func testANewSpacePressAfterTheRepeatsStillTypesTheFirstCandidate() {
        let typist = type([w, d, space, spaceRepeat, spaceRepeat, space], enabled: true)
        XCTAssertEqual(typist.output, "果")
        XCTAssertEqual(typist.engine.composingText, "")
    }

    func testOptionOffAutoRepeatKeepsTodaysBehaviour() {
        // Off: the press commits 果 and the repeats are literal spaces, exactly as before #189.
        let typist = type([w, d, space, spaceRepeat, spaceRepeat], enabled: false)
        XCTAssertEqual(typist.output, "果  ")
    }

    // MARK: Finding 2 — a new radical while the code is held

    func testANewRadicalCommitsTheHeldFirstCandidateAndStartsANewCode() {
        // wd, Space, b, Space: b is not appended to wd (wdb has no match); it commits the held 果
        // and starts 月, which the next Space types.
        let typist = type([w, d, space, b], enabled: true)
        XCTAssertEqual(typist.output, "果")
        XCTAssertEqual(typist.engine.composingText, "月")
        typist.press(space)
        XCTAssertEqual(typist.output, "果月")
    }

    func testANewRadicalOnPageTwoCommitsTheFirstCandidateOnScreen() {
        // za, Space (held), Space (page 2), w: the first candidate of the page on screen is kept.
        let typist = type([z, a, space, space, w], enabled: true)
        XCTAssertEqual(typist.output, "十")
        XCTAssertEqual(typist.engine.composingText, "田")
    }

    func testOptionOffARadicalStillExtendsTheCode() {
        // Off, nothing is held: w then d builds 田木 as always.
        let typist = type([w, d], enabled: false)
        XCTAssertEqual(typist.output, "")
        XCTAssertEqual(typist.engine.composingText, "田木")
    }

    // MARK: Finding 3 — the second Space does what Space does with the option off

    func testSecondSpaceOnAOnePageCodeTypesTheFirstCandidate() {
        XCTAssertEqual(type([w, d, space, space], enabled: true).output, "果")
    }

    func testSecondSpaceOnATwoPageCodeTurnsThePage() {
        // za's twelve matches fill two pages: the second Space turns to page 2, as Space does with
        // the option off, and the third wraps back to page 1. Nothing is typed: 1–9 picks.
        let typist = type([z, a, space, space], enabled: true)
        XCTAssertEqual(typist.output, "")
        XCTAssertEqual(typist.page, 1)
        typist.press(space)
        XCTAssertEqual(typist.output, "")
        XCTAssertEqual(typist.page, 0)
        XCTAssertEqual(type([z, a, space], enabled: false).page, 1)
    }

    // MARK: The decision itself

    func testAUniqueCodeIsNeverHeld() {
        var hold = AmbiguousSpaceHold()
        XCTAssertEqual(hold.route(space, enabled: true, plainCangjie: true, exactMatchCount: 1,
                                  alreadyConfirmed: false), .none)
        XCTAssertEqual(hold.route(spaceRepeat, enabled: true, plainCangjie: true, exactMatchCount: 1,
                                  alreadyConfirmed: false), .none)
        XCTAssertEqual(hold.route(b, enabled: true, plainCangjie: true, exactMatchCount: 1,
                                  alreadyConfirmed: false), .none)
    }

    func testNonRadicalKeysWhileHeldRouteAsBefore() {
        // Digits pick, Return commits, Backspace edits, arrows page: none of them is this rule's.
        var hold = AmbiguousSpaceHold()
        XCTAssertEqual(hold.route(space, enabled: true, plainCangjie: true, exactMatchCount: 2,
                                  alreadyConfirmed: false), .hold)
        for event in [key("2", keyCode: 19), key("\r", keyCode: 36), key("\u{7f}", keyCode: 51),
                      key("\u{F701}", keyCode: 125)] {
            XCTAssertEqual(hold.route(event, enabled: true, plainCangjie: true, exactMatchCount: 2,
                                      alreadyConfirmed: false), .none)
        }
    }

    func testAlreadyConfirmedOrNotPlainCangjieIsNotHeld() {
        var hold = AmbiguousSpaceHold()
        XCTAssertEqual(hold.route(space, enabled: true, plainCangjie: false, exactMatchCount: 2,
                                  alreadyConfirmed: false), .none)
        XCTAssertEqual(hold.route(space, enabled: true, plainCangjie: true, exactMatchCount: 2,
                                  alreadyConfirmed: true), .none)
        XCTAssertFalse(hold.isHolding)
    }
}
