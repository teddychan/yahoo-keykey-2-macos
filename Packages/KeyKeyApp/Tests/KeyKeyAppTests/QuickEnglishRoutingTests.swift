import XCTest
import AppKit
@testable import KeyKeyApp

// 臨時英數 (quick English): Shift + a letter, driven with real NSEvents through the real
// QuickEnglish. On, as in the original Yahoo! KeyKey for Mac, it types that one English letter,
// lowercase, or uppercase with Caps Lock on. Off, the key goes to the app, which types a capital.
final class QuickEnglishRoutingTests: XCTestCase {
    private func key(_ characters: String, keyCode: UInt16, _ flags: NSEvent.ModifierFlags,
                     ignoringModifiers: String? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: characters,
                         charactersIgnoringModifiers: ignoringModifiers ?? characters,
                         isARepeat: false, keyCode: keyCode)!
    }

    // MARK: On

    func testShiftLetterTypesTheLowercaseLetter() {
        // macOS reports Shift + a as "A"; the original KeyKey reversed it to "a".
        XCTAssertEqual(QuickEnglish.route(key("A", keyCode: 0, .shift), enabled: true),
                       .finishThenInsert("a"))
        XCTAssertEqual(QuickEnglish.route(key("Z", keyCode: 6, .shift), enabled: true),
                       .finishThenInsert("z"))
    }

    func testShiftLetterWithCapsLockOnTypesTheCapital() {
        XCTAssertEqual(QuickEnglish.route(key("A", keyCode: 0, [.shift, .capsLock]), enabled: true),
                       .finishThenInsert("A"))
    }

    // MARK: Off

    func testOffShiftLetterGoesToTheAppAfterFinishingTheComposition() {
        // The app types the capital, as the ABC keyboard does. Finishing first means it never
        // lands over a live composition.
        for lock: NSEvent.ModifierFlags in [[], [.capsLock]] {
            XCTAssertEqual(QuickEnglish.route(key("A", keyCode: 0, lock.union(.shift)), enabled: false),
                           .finishThenPass)
        }
    }

    // MARK: An event carrying more than one character

    func testMultiCharacterEventIsClaimedAsTheOldInlineBlockClaimedIt() {
        // Before the setting, handle() took any Shift event whose first character (ignoring
        // modifiers) was an ASCII letter, and typed that one letter. The rule claims exactly the
        // same events, so a multi-character event is never handed on to the engines (拼音 would
        // append it to the composition).
        let ab = key("AB", keyCode: 0, .shift)
        XCTAssertEqual(QuickEnglish.route(ab, enabled: true), .finishThenInsert("a"))
        XCTAssertEqual(QuickEnglish.route(key("AB", keyCode: 0, [.shift, .capsLock]), enabled: true),
                       .finishThenInsert("A"))
        XCTAssertEqual(QuickEnglish.route(ab, enabled: false), .finishThenPass)
        // First character not an ASCII letter: never the rule's, on or off.
        for enabled in [true, false] {
            XCTAssertEqual(QuickEnglish.route(key("1A", keyCode: 18, .shift), enabled: enabled), .route)
        }
    }

    // MARK: Not this rule, on or off

    func testOtherKeysAreNotQuickEnglish() {
        let others = [
            key("a", keyCode: 0, []),                                          // a plain letter
            key("A", keyCode: 0, .capsLock),                                   // Caps Lock, no Shift
            key("!", keyCode: 18, .shift, ignoringModifiers: "!"),             // Shift + 1
            key(" ", keyCode: 49, .shift),                                     // Shift + Space
            key("*", keyCode: 28, .shift, ignoringModifiers: "*"),             // the 倉頡 wildcard
            key("<", keyCode: 43, .shift, ignoringModifiers: "<"),             // Shift + comma
            key("A", keyCode: 0, [.shift, .command], ignoringModifiers: "A"),  // ⌘⇧A
            key("\u{1}", keyCode: 0, [.shift, .control], ignoringModifiers: "A"),
            key("Å", keyCode: 0, [.shift, .option], ignoringModifiers: "A"),   // ⌥⇧A
            key("É", keyCode: 14, .shift, ignoringModifiers: "É"),             // not ASCII
        ]
        for enabled in [true, false] {
            for event in others {
                XCTAssertEqual(QuickEnglish.route(event, enabled: enabled), .route,
                               "\(event.keyCode) \(event.modifierFlags) enabled \(enabled)")
            }
        }
    }
}
