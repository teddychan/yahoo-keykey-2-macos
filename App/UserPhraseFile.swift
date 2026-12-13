import Foundation
import Observation
import KeyKeyEngine

// My own 聯想 phrases (issue #188): a plain text file in KeyKey's own support folder whose
// phrases come before the built-in ones in the 聯想 list, or replace them with 只用我的詞語.
//
// In every build since item 772 (Debug only before, until the owner tested it by hand). The
// parser and the merge are in KeyKeyEngine (UserPhraseList, AssociatedPhrases.merging): pure
// functions. What is here finds the file, reads it, keeps the merged table SharedResources hands
// out, and feeds the Settings rows.
enum UserPhraseFile {
    static let fileName = "我的聯想詞.txt"

    /// The built-in 聯想 list keeps this many phrases per character in every build, with or
    /// without a phrase file, instead of the engine's default 20, so 亞裔 (rank 27) and 西醫
    /// (rank 28) can be reached at all.
    static let builtInPhrasesPerCharacter = 60

    /// The built-in 聯想 list from data.txt's lines, at `builtInPhrasesPerCharacter`.
    static func builtInAssociations(lines: [Substring]) -> AssociatedPhrases {
        AssociatedPhrases(lines: lines, maxPerCharacter: builtInPhrasesPerCharacter)
    }

    /// KeyKey's own support folder: the release IME's is
    /// ~/Library/Application Support/YahooKeyKey2, and a Debug build gets its own (the reasoning
    /// is on CandidateUsageStore.supportDirectory(named:)), so it never reads or writes a release
    /// user's phrase file or learning files. SharedResources.supportDirectory is this.
    static func supportDirectory(isDebugBuild: Bool) -> URL {
        CandidateUsageStore.supportDirectory(named: isDebugBuild ? "YahooKeyKey2 Debug" : "YahooKeyKey2")
    }

    /// What 開啟檔案 writes when there is no file yet. Every line is a comment.
    static let template = """
    # Yahoo! KeyKey 2 我的聯想詞
    # 每行一個詞語，例如：
    # 雪糕
    # 或首字與接續分開，中間加空格：
    # 雪 糕
    # 以 # 或 % 開頭的行會略過。檔案需為 UTF-8 編碼。
    # 修改後到「設定… ▸ 一般」按「重新載入」。

    """

    /// The file in `directory`, which is SharedResources.supportDirectory in the app (see
    /// `supportDirectory(isDebugBuild:)`).
    static func url(in directory: URL) -> URL {
        directory.appendingPathComponent(fileName, isDirectory: false)
    }

    static func read(at url: URL) -> UserPhraseReading {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else {
            return UserPhraseReading(outcome: .missing, modificationDate: nil)
        }
        // Through a symlink to what it points at, so the size and date are the file's own.
        let attributes = try? fileManager.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        let modified = attributes?[.modificationDate] as? Date
        // Only a regular file is opened: opening a named pipe would block until something wrote
        // to it, holding up SharedResources and every input controller waiting on it.
        guard attributes?[.type] as? FileAttributeType == .typeRegular else {
            return UserPhraseReading(outcome: .unreadable, modificationDate: modified)
        }
        // Checked from the size before reading, so a huge file is never read into memory.
        if let size = attributes?[.size] as? Int, size > UserPhraseList.maxFileBytes {
            return UserPhraseReading(outcome: .tooLarge, modificationDate: modified)
        }
        // Read at most one byte past the limit: the file may have grown, or been replaced, since
        // the size check.
        let data: Data
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            data = try handle.read(upToCount: UserPhraseList.maxFileBytes + 1) ?? Data()
        } catch {
            return UserPhraseReading(outcome: .unreadable, modificationDate: modified)
        }
        if data.count > UserPhraseList.maxFileBytes {
            return UserPhraseReading(outcome: .tooLarge, modificationDate: modified)
        }
        guard let list = try? UserPhraseList(data: data) else {
            return UserPhraseReading(outcome: .notUTF8, modificationDate: modified)
        }
        return UserPhraseReading(outcome: .read(list), modificationDate: modified)
    }

    /// Writes the commented template when there is no file yet. KeyKey never writes the file
    /// otherwise.
    static func createTemplateIfMissing(at url: URL) throws {
        let fileManager = FileManager.default
        guard !fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(template.utf8).write(to: url, options: .withoutOverwriting)
    }
}

/// One read of the phrase file: what came of it, and the file's modification date then, so
/// the 一般 pane can tell whether it changed since.
struct UserPhraseReading: Equatable {
    enum Outcome: Equatable {
        case missing
        case notUTF8
        case tooLarge
        case unreadable
        case read(UserPhraseList)
    }

    let outcome: Outcome
    let modificationDate: Date?

    /// The phrases read, in file order; none unless the file was read.
    var phrases: [String] {
        if case .read(let list) = outcome { return list.phrases }
        return []
    }

    /// The status line under 我的聯想詞. `localized` resolves a Localizable.strings key (L() in
    /// the app); `locale` formats the counts.
    func status(onlyMine: Bool, locale: Locale, localized: (String) -> String) -> String {
        func string(_ name: String) -> String { localized("keykey.general.userPhrasesStatus." + name) }
        func number(_ value: Int) -> String { value.formatted(.number.locale(locale)) }

        var sentences: [String]
        switch outcome {
        case .missing: sentences = [string("missing")]
        case .notUTF8: sentences = [string("notUTF8")]
        case .tooLarge: sentences = [string("tooLarge")]
        case .unreadable: sentences = [string("unreadable")]
        case .read(let list):
            let count = number(list.phrases.count)
            let skipped = list.skippedLines
            if skipped.isEmpty {
                sentences = [String(format: string("read"), count)]
            } else {
                // At most 5 line numbers, then an ellipsis.
                let shown = skipped.prefix(5).map(String.init).joined(separator: string("lineSeparator"))
                let format = skipped.count > 5 ? string("readSkippedMore") : string("readSkipped")
                sentences = [String(format: format, count, number(skipped.count), shown)]
            }
            if list.wasCutShort { sentences.append(string("cutShort")) }
        }
        // 只用我的詞語 with nothing usable falls back to the built-in list; say so.
        if onlyMine && phrases.isEmpty { sentences.append(string("fallback")) }
        return sentences.dropFirst().reduce(sentences[0]) { String(format: string("join"), $0, $1) }
    }
}

/// The 聯想 table SharedResources hands out, built from the built-in list and the last read
/// of the phrase file. A reload reads the file outside the lock and publishes the reading and
/// both tables in one step, so a controller never sees a table from one read and a status from
/// another.
final class UserPhraseStore: @unchecked Sendable {
    let fileURL: URL
    private let builtIn: AssociatedPhrases
    private let lock = NSLock()
    private var current: Snapshot

    private struct Snapshot {
        let reading: UserPhraseReading
        let merged: AssociatedPhrases
        let onlyMine: AssociatedPhrases
    }

    /// Reads the file now: SharedResources makes this on its prewarm thread at launch.
    init(builtIn: AssociatedPhrases, fileURL: URL) {
        self.builtIn = builtIn
        self.fileURL = fileURL
        current = Self.snapshot(of: UserPhraseFile.read(at: fileURL), builtIn: builtIn)
        Self.log(current.reading)
    }

    var reading: UserPhraseReading {
        lock.withLock { current.reading }
    }

    /// The table for one commit. Copy-on-write, so handing it out copies nothing.
    func associations(onlyMine: Bool) -> AssociatedPhrases {
        lock.withLock { onlyMine ? current.onlyMine : current.merged }
    }

    func reload() {
        reloadLock.withLock { readAndPublish() }
    }

    /// Reloads only when the file's modification date differs from the last read (a file that
    /// appeared or disappeared counts). True when it reloaded.
    @discardableResult
    func reloadIfFileChanged() -> Bool {
        reloadLock.withLock {
            // The same resolved file UserPhraseFile.read takes its date from.
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: fileURL.resolvingSymlinksInPath().path)
            let modified = attributes?[.modificationDate] as? Date
            let exists = attributes != nil
            let last = reading
            let existed = last.outcome != .missing
            guard exists != existed || modified != last.modificationDate else { return false }
            readAndPublish()
            return true
        }
    }

    // Reloads run one at a time, each reading the file only once the one before has published.
    // Two overlapping reads (the pane appearing while 重新載入 runs) could otherwise publish in
    // the order they finished, leaving an older read of the file in place. `lock` stays separate
    // so a commit's table read never waits on a file read.
    private let reloadLock = NSLock()

    private func readAndPublish() {
        let next = Self.snapshot(of: UserPhraseFile.read(at: fileURL), builtIn: builtIn)
        lock.withLock { current = next }
        Self.log(next.reading)
    }

    private static func snapshot(of reading: UserPhraseReading, builtIn: AssociatedPhrases) -> Snapshot {
        Snapshot(reading: reading,
                 merged: builtIn.merging(userPhrases: reading.phrases, onlyUser: false),
                 onlyMine: builtIn.merging(userPhrases: reading.phrases, onlyUser: true))
    }

    private static func log(_ reading: UserPhraseReading) {
        switch reading.outcome {
        case .read(let list):
            NSLog("YahooKeyKey: user phrases: %ld read, %ld lines skipped%@",
                  list.phrases.count, list.skippedLines.count, list.wasCutShort ? ", cut short" : "")
        default:
            NSLog("YahooKeyKey: user phrases: none (%@)", String(describing: reading.outcome))
        }
    }
}

/// The 我的聯想詞 row's state. The file work runs off the main thread; the reading updates in
/// place when it finishes.
@MainActor
@Observable
final class UserPhrasesModel {
    @ObservationIgnored private let store: UserPhraseStore
    private(set) var reading: UserPhraseReading

    init(store: UserPhraseStore) {
        self.store = store
        reading = store.reading
    }

    var fileURL: URL { store.fileURL }

    /// 重新載入.
    func reload() async {
        let store = self.store
        await Task.detached { store.reload() }.value
        reading = store.reading
    }

    /// The 一般 pane appeared: reload if the file changed since the last load, and show the
    /// latest reading either way (the launch load may have finished since the model was made).
    func paneAppeared() async {
        let store = self.store
        _ = await Task.detached { store.reloadIfFileChanged() }.value
        reading = store.reading
    }

    /// 開啟檔案: the file to open, created from the template first if there is none.
    func fileToOpen() throws -> URL {
        try UserPhraseFile.createTemplateIfMissing(at: store.fileURL)
        return store.fileURL
    }
}
