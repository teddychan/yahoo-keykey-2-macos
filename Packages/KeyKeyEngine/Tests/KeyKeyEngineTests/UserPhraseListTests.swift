import XCTest
@testable import KeyKeyEngine

// The user's own 聯想 phrase file (issue #188): what a line means, which lines are skipped, and
// the limits. The file's bytes come in as Data, the way the App reads them.
final class UserPhraseListTests: XCTestCase {
    private func parse(_ text: String) throws -> UserPhraseList {
        try UserPhraseList(data: Data(text.utf8))
    }

    // MARK: the two line forms

    func testOneColumnIsTheWholePhrase() throws {
        XCTAssertEqual(try parse("雪糕\n").phrases, ["雪糕"])
    }

    func testTwoColumnsAreTheFirstCharacterThenTheRest() throws {
        XCTAssertEqual(try parse("雪 糕\n意 大利\n").phrases, ["雪糕", "意大利"])
    }

    func testTabsFullWidthSpacesAndSeveralBlanksSeparateColumns() throws {
        XCTAssertEqual(try parse("雪\t糕\n月\u{3000}己庚\n意  \t 大利\n").phrases,
                       ["雪糕", "月己庚", "意大利"])
    }

    func testLeadingAndTrailingBlanksAreTrimmed() throws {
        XCTAssertEqual(try parse("  雪糕\t\n\u{3000}西 醫 \n").phrases, ["雪糕", "西醫"])
    }

    // MARK: encoding and line endings

    func testAByteOrderMarkIsIgnored() throws {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("雪糕\n".utf8)
        let list = try UserPhraseList(data: data)
        XCTAssertEqual(list.phrases, ["雪糕"])
        XCTAssertEqual(list.skippedLines, [])
    }

    func testCRLFAndCRLineEndingsSplitLines() throws {
        XCTAssertEqual(try parse("雪糕\r\n西醫\r亞裔").phrases, ["雪糕", "西醫", "亞裔"])
    }

    func testLineNumbersCountEveryLineEndingStyleAlike() throws {
        // Line 3 is invalid whichever way the lines are ended.
        for ending in ["\n", "\r\n", "\r"] {
            let text = ["雪糕", "", "abc", "西醫"].joined(separator: ending)
            XCTAssertEqual(try parse(text).skippedLines, [3], "ending \(ending.debugDescription)")
        }
    }

    func testDecomposedTextReadsTheSameAsComposed() throws {
        // 雪 followed by "é" written as e + U+0301 is normalised to U+00E9 before it is read.
        let decomposed = "雪cafe\u{0301}"
        XCTAssertEqual(try parse(decomposed).phrases, ["雪caf\u{00E9}"])
    }

    func testBytesThatAreNotUTF8AreRefused() {
        // 雪糕 in Big5.
        let big5 = Data([0xB3, 0xB7, 0xBF, 0x7C, 0x0A])
        XCTAssertThrowsError(try UserPhraseList(data: big5)) { error in
            XCTAssertEqual(error as? UserPhraseList.ReadError, .notUTF8)
        }
    }

    // MARK: comments and blank lines

    func testHashAndPercentCommentsAreSkippedEvenAfterBlanks() throws {
        let list = try parse("# 我的聯想詞\n  # indented\n%chardef begin\n\t% gen_inp\n雪糕\n")
        XCTAssertEqual(list.phrases, ["雪糕"])
        XCTAssertEqual(list.skippedLines, [])
    }

    func testBlankLinesCountAsNeitherPhrasesNorSkippedLines() throws {
        let list = try parse("\n   \n\u{3000}\n雪糕\n\n")
        XCTAssertEqual(list.phrases, ["雪糕"])
        XCTAssertEqual(list.skippedLines, [])
    }

    func testAHashAfterAPhraseMakesTheLineInvalid() throws {
        let list = try parse("雪糕 # note\n雪糕#\n")
        XCTAssertEqual(list.phrases, [])
        XCTAssertEqual(list.skippedLines, [1, 2])
    }

    // MARK: invalid lines

    func testEachInvalidKindIsSkippedWithItsLineNumber() throws {
        let text = [
            "雪糕",                                      // 1 ok
            "雪 糕 x",                                   // 2 three columns
            "雪糕 糕",                                   // 3 two columns, first is two characters
            "金",                                        // 4 one character, nothing to suggest
            "this line is invalid",                     // 5 more than two columns
            "T恤",                                       // 6 first character not Han
            "ab",                                        // 7 first character not Han
            "雪\u{0007}糕",                              // 8 a control character
            "雪" + String(repeating: "糕", count: 32),   // 9 33 characters
            "雪" + String(repeating: "糕", count: 31),   // 10 exactly 32, ok
            "西醫",                                      // 11 ok
        ].joined(separator: "\n")
        let list = try parse(text)
        XCTAssertEqual(list.phrases, ["雪糕", "雪" + String(repeating: "糕", count: 31), "西醫"])
        XCTAssertEqual(list.skippedLines, [2, 3, 4, 5, 6, 7, 8, 9])
    }

    func testSkippedLinesNeverStopTheLoad() throws {
        XCTAssertEqual(try parse("x\ny\n雪糕\nz\n西醫").phrases, ["雪糕", "西醫"])
    }

    // MARK: duplicates

    func testADuplicateKeepsItsFirstPositionAndIsNotCounted() throws {
        let list = try parse("雪糕\n西醫\n雪 糕\n雪糕\n")
        XCTAssertEqual(list.phrases, ["雪糕", "西醫"])
        XCTAssertEqual(list.skippedLines, [])
    }

    // MARK: limits

    func testTheLimitsAreTwoMegabytesAndTwoHundredThousandLines() {
        XCTAssertEqual(UserPhraseList.maxFileBytes, 2 * 1024 * 1024)
        XCTAssertEqual(UserPhraseList.maxLines, 200_000)
    }

    func testLinesAfterTheLimitAreNotReadAndTheFileIsCutShort() throws {
        var lines = Array(repeating: "# comment", count: UserPhraseList.maxLines - 1)
        lines.append("雪糕")   // line 200,000: read
        lines.append("西醫")   // line 200,001: not read
        let list = try parse(lines.joined(separator: "\n") + "\n")
        XCTAssertEqual(list.phrases, ["雪糕"])
        XCTAssertTrue(list.wasCutShort)
    }

    func testExactlyTheLimitWithATrailingNewlineIsNotCutShort() throws {
        var lines = Array(repeating: "# comment", count: UserPhraseList.maxLines - 1)
        lines.append("雪糕")
        let list = try parse(lines.joined(separator: "\n") + "\n")
        XCTAssertEqual(list.phrases, ["雪糕"])
        XCTAssertFalse(list.wasCutShort)
    }

    func testAnEmptyFileHasNothing() throws {
        let list = try parse("")
        XCTAssertEqual(list.phrases, [])
        XCTAssertEqual(list.skippedLines, [])
        XCTAssertFalse(list.wasCutShort)
    }

    // MARK: the typing-check fixture from the spec

    func testTheSpecFixtureReadsFourPhrasesAndSkipsLinesSixAndSeven() throws {
        let fixture = "# typing-check fixture\n日甲乙丙\n日 丁戊\n日本\n月\u{3000}己庚\nthis line is invalid\n金\n"
        let list = try parse(fixture)
        XCTAssertEqual(list.phrases, ["日甲乙丙", "日丁戊", "日本", "月己庚"])
        XCTAssertEqual(list.skippedLines, [6, 7])
    }
}
