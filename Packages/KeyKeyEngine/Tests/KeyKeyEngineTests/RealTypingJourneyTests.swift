import XCTest
@testable import KeyKeyEngine

// The candidate lists and 聯想 lists the on-screen QA runs for 2.21.0 and 2.22.0 checked by
// typing into the Debug IME (verify-yahoo-keykey-2's typing-cangjie and input-modes recipes, and
// the 我的聯想詞 runs), proved here against the real tables and language model instead. Those
// runs typed each code and picked with 1 or Space, so the first candidate is what a typist gets.
// What still needs the screen is that the keys reach the IME and the panel draws.
//
// Skips when the resources are absent: `Resources/data.txt` is generated, not committed, so CI
// skips the tests that need it, as RealAdaptiveOrderingTests does.
final class RealTypingJourneyTests: XCTestCase {
    private func url(_ rel: String) -> URL? {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let c = dir.appendingPathComponent(rel)
            if FileManager.default.fileExists(atPath: c.path) { return c }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    private struct Real {
        let cangjie: CangjieTable
        let rank: [Character: Double]
        let associations: AssociatedPhrases
    }

    private func load() throws -> Real {
        guard let cangjieURL = url("Resources/cangjie.txt"),
              let dataURL = url("Resources/data.txt") else {
            throw XCTSkip("Resources/cangjie.txt or data.txt not present")
        }
        let lines = try String(contentsOf: dataURL, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true)
        // 60 per character is what the app loads (UserPhraseFile.builtInPhrasesPerCharacter,
        // pinned in KeyKeyAppTests).
        return Real(cangjie: try CangjieTable(contentsOf: cangjieURL),
                    rank: LanguageModel.characterScores(fromLines: lines),
                    associations: AssociatedPhrases(lines: lines, maxPerCharacter: 60))
    }

    /// The candidates a fresh 五代 倉頡 engine offers for `code`, as the app builds it.
    private func cangjie(_ code: String, _ real: Real) -> [String] {
        let engine = CangjieEngine(table: real.cangjie, characterRank: real.rank, tableVersion: "5")
        for key in code { XCTAssertTrue(engine.handleKey(key), "key \(key) of \(code)") }
        return engine.candidates
    }

    // MARK: 倉頡 codes the QA runs typed

    func testHqiOffers我Then牫AndOiarOffersOnly倉() throws {
        let real = try load()
        XCTAssertEqual(Array(cangjie("hqi", real).prefix(2)), ["我", "牫"])
        XCTAssertEqual(cangjie("oiar", real), ["倉"])   // one candidate: Space commits it
    }

    func testEachCodeThePhraseRunsTypedPutsItsCharacterFirst() throws {
        let real = try load()
        let firsts: [String: String] = [
            "a": "日", "u": "山", "j": "十", "mcw": "西", "mbsm": "雪", "mllm": "亞",
        ]
        for (code, character) in firsts {
            XCTAssertEqual(cangjie(code, real).first, character, "code \(code)")
        }
    }

    func testSimplexHiOffers的我得FirstAcrossSeveralPages() throws {
        let real = try load()
        let engine = SimplexEngine(table: SimplexTable(cangjie: real.cangjie), characterRank: real.rank,
                                   tableVersion: "5")
        for key in "hi" { engine.handleKey(key) }
        XCTAssertEqual(Array(engine.candidates.prefix(3)), ["的", "我", "得"])
        XCTAssertGreaterThan(engine.candidates.count, 9)   // a multi-page footer
    }

    // MARK: 聯想 after those commits (60 per character since 2.22.0)

    func testTheBuiltIn聯想ListsTheRunsChecked() throws {
        let real = try load()
        XCTAssertEqual(Array(real.associations.associations(for: "我").prefix(3)), ["我們", "我的", "我覺得"])
        let cang = real.associations.associations(for: "倉")
        XCTAssertTrue(cang.contains("倉庫") && cang.contains("倉頡"), "\(cang)")
        XCTAssertTrue(real.associations.associations(for: "雪").contains("雪糕"))
        XCTAssertTrue(real.associations.associations(for: "亞").contains("亞裔"))
        XCTAssertTrue(real.associations.associations(for: "西").contains("西醫"))
        for character in "我倉雪亞西日山十" {
            XCTAssertLessThanOrEqual(real.associations.associations(for: character).count, 60, "\(character)")
        }
    }

    // MARK: kk-verify's phrase-file fixture over the real list

    /// verify-yahoo-keykey-2's `scripts/fixtures/user-phrases.txt`, byte for byte.
    private static let kkVerifyFixture = """
        # kk-verify phrase-file fixture: made-up 聯想 phrases for the Debug IME (KeyKey PR 212).
        # Written for these checks only; not copied from anyone's phrase table.
        % a .cin-style header line: skipped like a comment
        雪糕
        雪 糕
        日落茶室
        日日練字
        山頂小站
        十分鐘
        not a phrase

        """

    func testTheFixtureReadsFivePhrasesAndSkipsLineTen() throws {
        let list = try UserPhraseList(data: Data(Self.kkVerifyFixture.utf8))
        XCTAssertEqual(list.phrases, ["雪糕", "日落茶室", "日日練字", "山頂小站", "十分鐘"])
        XCTAssertEqual(list.skippedLines, [10])
        XCTAssertFalse(list.wasCutShort)
    }

    func testTheFixturesPhrasesLeadTheReal聯想ListAndOnlyMineKeepsJustThem() throws {
        let real = try load()
        let phrases = try UserPhraseList(data: Data(Self.kkVerifyFixture.utf8)).phrases

        let merged = real.associations.merging(userPhrases: phrases, onlyUser: false)
        XCTAssertEqual(Array(merged.associations(for: "日").prefix(2)), ["日落茶室", "日日練字"])
        let snow = merged.associations(for: "雪")
        XCTAssertEqual(snow.first, "雪糕")
        XCTAssertEqual(snow.filter { $0 == "雪糕" }.count, 1)   // in the file twice and built in: once
        XCTAssertEqual(merged.associations(for: "山").first, "山頂小站")
        XCTAssertEqual(merged.associations(for: "十").first, "十分鐘")
        // A character the file has nothing for keeps the built-in list unchanged.
        XCTAssertEqual(merged.associations(for: "西"), real.associations.associations(for: "西"))

        let onlyMine = real.associations.merging(userPhrases: phrases, onlyUser: true)
        XCTAssertEqual(onlyMine.associations(for: "日"), ["日落茶室", "日日練字"])
        XCTAssertEqual(onlyMine.associations(for: "雪"), ["雪糕"])
        XCTAssertEqual(onlyMine.associations(for: "西"), [])
    }
}
