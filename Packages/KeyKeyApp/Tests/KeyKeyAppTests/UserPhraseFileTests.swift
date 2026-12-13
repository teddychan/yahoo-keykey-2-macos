import XCTest
import Observation
import KeyKeyEngine
@testable import KeyKeyApp

// My own 聯想 phrases (issue #188), the App side: the file, its status line, the store
// SharedResources reads from on each commit, and the Settings model. Every file the tests write
// lives in a temporary folder, never in the real Library.
final class UserPhraseFileTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("UserPhraseFileTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let folder {
            // Undo the unreadable test's chmod first, or the folder can't be removed.
            try? FileManager.default.setAttributes([.posixPermissions: 0o644],
                                                   ofItemAtPath: UserPhraseFile.url(in: folder).path)
            try? FileManager.default.removeItem(at: folder)
        }
        try super.tearDownWithError()
    }

    private var fileURL: URL { UserPhraseFile.url(in: folder) }

    private func write(_ text: String) throws {
        try Data(text.utf8).write(to: fileURL)
    }

    private static let builtIn = AssociatedPhrases(text: """
    ㄒㄩㄝˇ-ㄏㄨㄚ 雪花 -3.00000000
    ㄒㄩㄝˇ-ㄉㄧˋ 雪地 -4.00000000
    ㄒㄧ-ㄈㄤ 西方 -3.00000000
    """)

    // MARK: where the file lives

    func testTheFileIsNamedMyPhrasesInTheGivenFolder() {
        XCTAssertEqual(UserPhraseFile.fileName, "我的聯想詞.txt")
        XCTAssertEqual(UserPhraseFile.url(in: folder),
                       folder.appendingPathComponent("我的聯想詞.txt", isDirectory: false))
    }

    // MARK: reading the file

    func testAMissingFileReadsAsMissing() {
        XCTAssertEqual(UserPhraseFile.read(at: fileURL).outcome, .missing)
    }

    func testABig5FileIsNotRead() throws {
        try Data([0xB3, 0xB7, 0xBF, 0x7C, 0x0A]).write(to: fileURL)
        XCTAssertEqual(UserPhraseFile.read(at: fileURL).outcome, .notUTF8)
    }

    func testAFileOverTwoMegabytesIsNotRead() throws {
        // Valid UTF-8 phrases, one byte over the limit: refused from its size alone.
        let line = "雪糕\n"
        let count = UserPhraseList.maxFileBytes / line.utf8.count + 1
        try write(String(repeating: line, count: count))
        XCTAssertGreaterThan(try Data(contentsOf: fileURL).count, UserPhraseList.maxFileBytes)
        XCTAssertEqual(UserPhraseFile.read(at: fileURL).outcome, .tooLarge)
    }

    func testExactlyTwoMegabytesIsRead() throws {
        let line = "雪糕\n"   // 7 bytes
        var text = String(repeating: line, count: UserPhraseList.maxFileBytes / line.utf8.count)
        text += String(repeating: "#", count: UserPhraseList.maxFileBytes - text.utf8.count)
        try write(text)
        XCTAssertEqual(try Data(contentsOf: fileURL).count, UserPhraseList.maxFileBytes)
        guard case .read(let list) = UserPhraseFile.read(at: fileURL).outcome else {
            return XCTFail("a 2 MB file should be read")
        }
        XCTAssertEqual(list.phrases, ["雪糕"])
    }

    func testAFileThatCannotBeOpenedIsUnreadable() throws {
        try write("雪糕\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: fileURL.path)
        XCTAssertEqual(UserPhraseFile.read(at: fileURL).outcome, .unreadable)
    }

    // A named pipe would block the open until something writes to it, holding up SharedResources
    // and so the first input controller. Anything but a regular file is refused without opening it.
    func testANamedPipeIsRefusedWithoutBlocking() throws {
        let url = fileURL
        XCTAssertEqual(mkfifo(url.path, 0o644), 0)
        let done = expectation(description: "read returned")
        let result = UnsafeSendableBox<UserPhraseReading.Outcome?>(nil)
        Thread.detachNewThread {
            result.value = UserPhraseFile.read(at: url).outcome
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(result.value, .unreadable)
    }

    func testASymlinkToAPhraseFileIsReadThroughTheLink() throws {
        let target = folder.appendingPathComponent("elsewhere.txt")
        try Data("雪糕\n".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: fileURL, withDestinationURL: target)
        XCTAssertEqual(UserPhraseFile.read(at: fileURL).phrases, ["雪糕"])
    }

    func testAnEmptyFileIsReadWithNothingInIt() throws {
        try write("")
        XCTAssertEqual(UserPhraseFile.read(at: fileURL).outcome, .read(try UserPhraseList(data: Data())))
    }

    func testAGoodFileIsReadWithItsModificationDate() throws {
        try write("雪糕\n西 醫\n")
        let reading = UserPhraseFile.read(at: fileURL)
        guard case .read(let list) = reading.outcome else { return XCTFail("not read") }
        XCTAssertEqual(list.phrases, ["雪糕", "西醫"])
        XCTAssertNotNil(reading.modificationDate)
        XCTAssertEqual(reading.phrases, ["雪糕", "西醫"])
    }

    // MARK: the template 開啟檔案 creates

    func testOpeningAMissingFileCreatesTheTemplateThatReadsAsNothing() throws {
        try FileManager.default.removeItem(at: folder)   // the support folder may not exist yet
        try UserPhraseFile.createTemplateIfMissing(at: fileURL)
        let text = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertEqual(text, UserPhraseFile.template)
        XCTAssertTrue(text.contains("雪 糕"))
        XCTAssertTrue(text.contains("#"))
        XCTAssertTrue(text.contains("%"))
        guard case .read(let list) = UserPhraseFile.read(at: fileURL).outcome else { return XCTFail("not read") }
        XCTAssertEqual(list.phrases, [])
        XCTAssertEqual(list.skippedLines, [])
    }

    func testOpeningAnExistingFileLeavesItAlone() throws {
        try write("雪糕\n")
        try UserPhraseFile.createTemplateIfMissing(at: fileURL)
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), "雪糕\n")
    }

    // MARK: the status line (Jony's strings, exactly)

    private static func localized(_ locale: String) throws -> (String) -> String {
        var dir = URL(fileURLWithPath: #filePath)
        for _ in 0..<8 {
            dir = dir.deletingLastPathComponent()
            let url = dir.appendingPathComponent("App/\(locale).lproj/Localizable.strings")
            if let table = NSDictionary(contentsOf: url) as? [String: String] {
                return { table[$0] ?? $0 }
            }
        }
        throw XCTSkip("App/\(locale).lproj not present above this package")
    }

    /// A reading of `phrases` unique phrases with the given lines skipped.
    private static func reading(phrases count: Int, skipped: [Int] = []) throws -> UserPhraseReading {
        var lines: [String] = []
        var next = 1
        while lines.count < count + skipped.count {
            if skipped.contains(lines.count + 1) {
                lines.append("x")
            } else {
                lines.append("雪\(next)")
                next += 1
            }
        }
        let list = try UserPhraseList(data: Data(lines.joined(separator: "\n").utf8))
        XCTAssertEqual(list.phrases.count, count)
        XCTAssertEqual(list.skippedLines, skipped)
        return UserPhraseReading(outcome: .read(list), modificationDate: nil)
    }

    private func status(_ reading: UserPhraseReading, onlyMine: Bool = false,
                        locale: String = "zh-Hant") throws -> String {
        reading.status(onlyMine: onlyMine, locale: Locale(identifier: locale),
                       localized: try Self.localized(locale))
    }

    func testStatusForEachOutcomeInTraditionalChinese() throws {
        XCTAssertEqual(try status(UserPhraseReading(outcome: .missing, modificationDate: nil)),
                       "尚未建立檔案。按「開啟檔案」建立。")
        XCTAssertEqual(try status(try Self.reading(phrases: 1_204)),
                       "已讀取 1,204 個詞語。")
        XCTAssertEqual(try status(try Self.reading(phrases: 1_204, skipped: [12, 40, 41])),
                       "已讀取 1,204 個詞語，略過 3 行（第 12、40、41 行）。")
        let many = [3, 9, 15, 21, 30] + (1...22).map { 100 + $0 }
        XCTAssertEqual(try status(try Self.reading(phrases: 44_571, skipped: many)),
                       "已讀取 44,571 個詞語，略過 27 行（第 3、9、15、21、30 行…）。")
        XCTAssertEqual(try status(UserPhraseReading(outcome: .notUTF8, modificationDate: nil)),
                       "檔案不是 UTF-8 編碼，未載入。請在「文字編輯」中以 UTF-8 重新儲存。")
        XCTAssertEqual(try status(UserPhraseReading(outcome: .tooLarge, modificationDate: nil)),
                       "檔案超過 2 MB，未載入。")
        XCTAssertEqual(try status(UserPhraseReading(outcome: .unreadable, modificationDate: nil)),
                       "無法開啟檔案。")
    }

    func testExactlyFiveSkippedLinesAreAllListedWithNoEllipsis() throws {
        XCTAssertEqual(try status(try Self.reading(phrases: 2, skipped: [1, 2, 3, 4, 5])),
                       "已讀取 2 個詞語，略過 5 行（第 1、2、3、4、5 行）。")
    }

    func testACutShortFileSaysSoAfterTheCount() throws {
        var lines = Array(repeating: "# comment", count: UserPhraseList.maxLines - 1)
        lines += ["雪糕", "西醫"]
        let list = try UserPhraseList(data: Data(lines.joined(separator: "\n").utf8))
        XCTAssertEqual(try status(UserPhraseReading(outcome: .read(list), modificationDate: nil)),
                       "已讀取 1 個詞語。檔案超過 200,000 行，只讀取了前 200,000 行。")
    }

    func testOnlyMineWithNothingReadSaysTheBuiltInListIsUsed() throws {
        XCTAssertEqual(try status(UserPhraseReading(outcome: .missing, modificationDate: nil), onlyMine: true),
                       "尚未建立檔案。按「開啟檔案」建立。目前改用內建詞語。")
        XCTAssertEqual(try status(try Self.reading(phrases: 0, skipped: [1]), onlyMine: true),
                       "已讀取 0 個詞語，略過 1 行（第 1 行）。目前改用內建詞語。")
        XCTAssertEqual(try status(UserPhraseReading(outcome: .notUTF8, modificationDate: nil), onlyMine: true),
                       "檔案不是 UTF-8 編碼，未載入。請在「文字編輯」中以 UTF-8 重新儲存。目前改用內建詞語。")
        // With phrases read, only-mine uses them and says nothing more.
        XCTAssertEqual(try status(try Self.reading(phrases: 3), onlyMine: true), "已讀取 3 個詞語。")
    }

    func testStatusInEnglishJoinsSentencesWithASpace() throws {
        XCTAssertEqual(try status(try Self.reading(phrases: 1_204, skipped: [12, 40, 41]), locale: "en"),
                       "Phrases read: 1,204. Lines skipped: 3 (12, 40, 41).")
        XCTAssertEqual(try status(UserPhraseReading(outcome: .missing, modificationDate: nil),
                                  onlyMine: true, locale: "en"),
                       "No file yet. Click Open File to create it. Using the built-in phrases for now.")
    }

    // MARK: the store SharedResources reads on each commit

    func testTheStoreReadsTheFileWhenMadeAndPutsTheUsersPhrasesFirst() throws {
        try write("雪糕\n西 醫\n")
        let store = UserPhraseStore(builtIn: Self.builtIn, fileURL: fileURL)
        XCTAssertEqual(store.associations(onlyMine: false).associations(for: "雪"), ["雪糕", "雪花", "雪地"])
        XCTAssertEqual(store.associations(onlyMine: true).associations(for: "雪"), ["雪糕"])
        XCTAssertEqual(store.reading.phrases, ["雪糕", "西醫"])
    }

    func testOnlyMineWithNoUsablePhrasesFallsBackToTheBuiltInList() throws {
        for setUp in [{ }, { try self.write("# nothing\nabc\n") }, {
            try Data([0xB3, 0xB7, 0xBF, 0x7C]).write(to: self.fileURL)
        }] as [() throws -> Void] {
            try? FileManager.default.removeItem(at: fileURL)
            try setUp()
            let store = UserPhraseStore(builtIn: Self.builtIn, fileURL: fileURL)
            XCTAssertEqual(store.associations(onlyMine: true).associations(for: "雪"), ["雪花", "雪地"])
            XCTAssertEqual(store.associations(onlyMine: true).associations(for: "西"), ["西方"])
        }
    }

    func testReloadSwapsTheTableAndTheReadingTogether() throws {
        try write("雪糕\n")
        let store = UserPhraseStore(builtIn: Self.builtIn, fileURL: fileURL)
        try write("雪人\n西醫\n")
        store.reload()
        XCTAssertEqual(store.reading.phrases, ["雪人", "西醫"])
        XCTAssertEqual(store.associations(onlyMine: false).associations(for: "雪"), ["雪人", "雪花", "雪地"])
        XCTAssertEqual(store.associations(onlyMine: false).associations(for: "西"), ["西醫", "西方"])
    }

    func testReloadIfChangedReadsOnlyAFileThatChanged() throws {
        try write("雪糕\n")
        let store = UserPhraseStore(builtIn: Self.builtIn, fileURL: fileURL)
        XCTAssertFalse(store.reloadIfFileChanged())

        try write("雪人\n")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)],
                                              ofItemAtPath: fileURL.path)
        XCTAssertTrue(store.reloadIfFileChanged())
        XCTAssertEqual(store.reading.phrases, ["雪人"])
        XCTAssertFalse(store.reloadIfFileChanged())

        try FileManager.default.removeItem(at: fileURL)
        XCTAssertTrue(store.reloadIfFileChanged())
        XCTAssertEqual(store.reading.outcome, .missing)
        XCTAssertEqual(store.associations(onlyMine: false).associations(for: "雪"), ["雪花", "雪地"])
    }

    // MARK: the Settings model

    @MainActor
    func testTheSettingsModelShowsTheStoresReadingAndReloadsOnRequest() async throws {
        let store = UserPhraseStore(builtIn: Self.builtIn, fileURL: fileURL)
        let model = UserPhrasesModel(store: store)
        XCTAssertEqual(model.reading.outcome, .missing)

        try write("雪糕\n")
        let changed = expectation(description: "the reading changed")
        withObservationTracking { _ = model.reading } onChange: { changed.fulfill() }
        await model.reload()
        await fulfillment(of: [changed], timeout: 1)
        XCTAssertEqual(model.reading.phrases, ["雪糕"])
        XCTAssertEqual(store.associations(onlyMine: false).associations(for: "雪").first, "雪糕")
    }

    @MainActor
    func testThePaneAppearingReloadsAFileThatChangedSinceTheLastLoad() async throws {
        let store = UserPhraseStore(builtIn: Self.builtIn, fileURL: fileURL)
        let model = UserPhrasesModel(store: store)
        try write("雪糕\n")
        await model.paneAppeared()
        XCTAssertEqual(model.reading.phrases, ["雪糕"])
        XCTAssertEqual(store.reading.phrases, ["雪糕"])
    }

    @MainActor
    func testOpenFileCreatesTheTemplateAndReturnsTheFile() throws {
        let model = UserPhrasesModel(store: UserPhraseStore(builtIn: Self.builtIn, fileURL: fileURL))
        XCTAssertEqual(try model.fileToOpen(), fileURL)
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), UserPhraseFile.template)
    }

    // Every string the feature shows, in every shipped locale. (ConfigContentTests checks the
    // locales agree with each other; this checks they include these.)
    func testEveryUserPhraseStringIsInEveryLocale() throws {
        let keys = ["keykey.general.userPhrases", "keykey.general.userPhrasesOpen",
                    "keykey.general.userPhrasesReveal", "keykey.general.userPhrasesReload",
                    "keykey.general.userPhrasesOnly", "keykey.general.userPhrasesHint",
                    "keykey.general.userPhrasesStatus.missing", "keykey.general.userPhrasesStatus.read",
                    "keykey.general.userPhrasesStatus.readSkipped",
                    "keykey.general.userPhrasesStatus.readSkippedMore",
                    "keykey.general.userPhrasesStatus.lineSeparator",
                    "keykey.general.userPhrasesStatus.notUTF8", "keykey.general.userPhrasesStatus.tooLarge",
                    "keykey.general.userPhrasesStatus.unreadable", "keykey.general.userPhrasesStatus.cutShort",
                    "keykey.general.userPhrasesStatus.fallback", "keykey.general.userPhrasesStatus.join",
                    "keykey.uninstall.item.learningSettingsAndPhrases"]
        for locale in ["en", "es", "fr", "ja", "ko", "ru", "zh-Hans", "zh-Hant"] {
            let localized = try Self.localized(locale)
            for key in keys {
                XCTAssertNotEqual(localized(key), key, "\(locale) is missing \(key)")
            }
        }
        let zhHant = try Self.localized("zh-Hant")
        XCTAssertEqual(zhHant("keykey.general.userPhrases"), "我的聯想詞")
        XCTAssertEqual(zhHant("keykey.general.userPhrasesOpen"), "開啟檔案")
        XCTAssertEqual(zhHant("keykey.general.userPhrasesReveal"), "在 Finder 中顯示")
        XCTAssertEqual(zhHant("keykey.general.userPhrasesReload"), "重新載入")
        XCTAssertEqual(zhHant("keykey.general.userPhrasesOnly"), "只用我的詞語")
        XCTAssertEqual(zhHant("keykey.general.userPhrasesHint"),
                       "每行一個詞語，例如「雪糕」。\n修改後按「重新載入」。備份不包括這個檔案。")
        XCTAssertEqual(zhHant("keykey.uninstall.item.learningSettingsAndPhrases"),
                       "刪除使用者學習資料、偏好設定與我的聯想詞")
    }

    // MARK: what every build ships (Debug and release alike since item 772)

    // Issue #188: the built-in 聯想 list keeps 60 phrases per character in every build, with or
    // without a phrase file, so 亞裔 and 西醫 (ranks 27 and 28 under 亞 and 西) can be reached.
    func testTheBuiltInListKeepsSixtyPerCharacterInEveryBuild() {
        XCTAssertEqual(UserPhraseFile.builtInPhrasesPerCharacter, 60)
        func phrase(_ index: Int) -> String {
            "甲" + String(Character(UnicodeScalar(0x4E00 + index)!))
        }
        let lines = (0..<70).map { index in
            Substring("ㄐㄧㄚˇ-x \(phrase(index)) -\(Double(index) + 1.0)")
        }
        let list = UserPhraseFile.builtInAssociations(lines: lines).associations(for: "甲")
        XCTAssertEqual(list.count, 60)
        // The best-scored ones are kept: the first line's phrase is in, the 61st line's is not.
        XCTAssertTrue(list.contains(phrase(0)))
        XCTAssertFalse(list.contains(phrase(60)))
    }

    // The release IME reads the file from its own support folder, the one its learning files and
    // the Uninstall pane use; a Debug build reads its own, so testing never touches a user's file.
    func testTheReleaseBuildReadsTheFileFromItsOwnSupportFolder() throws {
        let applicationSupport = try XCTUnwrap(FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        XCTAssertEqual(UserPhraseFile.supportDirectory(isDebugBuild: false),
                       applicationSupport.appendingPathComponent("YahooKeyKey2"))
        XCTAssertEqual(UserPhraseFile.supportDirectory(isDebugBuild: true),
                       applicationSupport.appendingPathComponent("YahooKeyKey2 Debug"))
        let release = UserPhraseFile.url(in: UserPhraseFile.supportDirectory(isDebugBuild: false))
        XCTAssertTrue(release.path.hasSuffix("/Library/Application Support/YahooKeyKey2/我的聯想詞.txt"),
                      release.path)
    }
}

private final class UnsafeSendableBox<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}
