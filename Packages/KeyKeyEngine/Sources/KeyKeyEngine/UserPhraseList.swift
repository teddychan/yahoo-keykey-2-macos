import Foundation

// The user's own 聯想 phrases (issue #188), read from a plain UTF-8 text file, one phrase per
// line. Pure parsing: the App finds the file, checks its size and reads its bytes.
//
// A line is either the whole phrase (雪糕) or its first character and the rest in two columns
// (雪 糕), separated by spaces, tabs or full-width spaces. A line whose first non-blank character
// is # or % is a comment (% covers .cin headers such as %chardef begin). Blank lines count for
// nothing. Any other line that can't be a phrase is skipped and its 1-based number recorded.
// File order is the ranking, and a phrase written twice keeps its first position.
public struct UserPhraseList: Equatable {
    public static let maxFileBytes = 2 * 1024 * 1024
    public static let maxLines = 200_000
    static let maxPhraseLength = 32

    public enum ReadError: Error, Equatable {
        case notUTF8
    }

    /// Unique phrases, in file order.
    public let phrases: [String]
    /// 1-based numbers of the lines that were skipped as invalid.
    public let skippedLines: [Int]
    /// True when the file had more than `maxLines` lines and the rest were not read.
    public let wasCutShort: Bool

    public init(data: Data) throws {
        guard var text = String(data: data, encoding: .utf8) else { throw ReadError.notUTF8 }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        self.init(text: text)
    }

    init(text: String) {
        // "\r\n" is one Character in Swift, so this splits LF, CRLF and CR alike. At most maxLines
        // splits, so a file of two million blank lines never becomes two million substrings: the
        // last piece is then everything after line maxLines.
        var lines = text.split(maxSplits: Self.maxLines, omittingEmptySubsequences: false) {
            $0 == "\n" || $0 == "\r" || $0 == "\r\n"
        }
        // A final line ending ends the last line; it does not start one more.
        if lines.last?.isEmpty == true { lines.removeLast() }
        wasCutShort = lines.count > Self.maxLines
        if wasCutShort { lines.removeLast() }

        var phrases: [String] = []
        var seen = Set<String>()
        var skipped: [Int] = []
        var hanCache: [Character: Bool] = [:]
        for (index, rawLine) in lines.enumerated() {
            let line = String(rawLine).precomposedStringWithCanonicalMapping
            let columns = line.split(whereSeparator: Self.isSeparator)
            guard let firstColumn = columns.first else { continue }   // blank
            if firstColumn.first == "#" || firstColumn.first == "%" { continue }
            guard let phrase = Self.phrase(from: columns, hanCache: &hanCache) else {
                skipped.append(index + 1)
                continue
            }
            if seen.insert(phrase).inserted { phrases.append(phrase) }
        }
        self.phrases = phrases
        self.skippedLines = skipped
    }

    private static func isSeparator(_ c: Character) -> Bool {
        c == " " || c == "\t" || c == "\u{3000}"
    }

    /// The phrase a non-blank, non-comment line stands for, or nil when the line is invalid.
    private static func phrase(from columns: [Substring], hanCache: inout [Character: Bool]) -> String? {
        let phrase: String
        switch columns.count {
        case 1:
            phrase = String(columns[0])
        case 2:
            guard columns[0].count == 1 else { return nil }
            phrase = String(columns[0] + columns[1])
        default:
            return nil
        }
        guard phrase.count >= 2, phrase.count <= maxPhraseLength, let first = phrase.first else { return nil }
        let isHan = hanCache[first] ?? {
            let result = String(first).range(of: #"^\p{Script=Han}$"#, options: .regularExpression) != nil
            hanCache[first] = result
            return result
        }()
        guard isHan else { return nil }
        // There are no end-of-line comments, so a # after a phrase makes the line invalid
        // rather than quietly becoming part of the phrase.
        if phrase.contains("#") { return nil }
        if phrase.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { return nil }
        return phrase
    }
}
