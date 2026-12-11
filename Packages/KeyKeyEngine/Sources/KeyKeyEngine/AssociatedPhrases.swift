import Foundation

// Associated phrases (聯想詞): multi-character words indexed by their first character,
// loaded from the McBopomofo "sorted" LM. Format per line: "<reading> <phrase> <score>".
public struct AssociatedPhrases {
    // Each character's phrases in their static order: the user's own phrases first, in file
    // order (see merging(userPhrases:onlyUser:)), then the built-in ones by LM score, ties broken
    // by the order the lines were read. Ordering for display is decided per query:
    // `associations(for:usageCount:)` sorts by how often each phrase has been committed and falls
    // back to this order, and those counts change as the user types.
    private var table: [Character: [String]] = [:]

    /// Builds from already-split LM lines. Callers that already have the file split into
    /// lines (e.g. to also build `LanguageModel.characterScores` from the same lines) should
    /// use this to avoid re-splitting the same multi-MB text.
    ///
    /// `maxPerCharacter` caps each character's list at load, best scores kept. It bounds memory,
    /// and a phrase below the cap is never offered, so learning can never bring it up.
    public init(lines: [Substring], maxPerCharacter: Int = 20) {
        var scored: [Character: [(phrase: String, score: Double)]] = [:]
        scored.reserveCapacity(6_000)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: " ")
            guard parts.count == 3, let score = Double(parts[2]) else { continue }
            let phrase = String(parts[1])
            guard phrase.count >= 2, let first = phrase.first else { continue }
            scored[first, default: []].append((phrase, score))
        }
        table.reserveCapacity(scored.count)
        for (first, entries) in scored {
            var seen = Set<String>()
            var kept: [String] = []
            // Ties broken by the order the lines were read. `sorted(by:)` is NOT a stable sort, so
            // score alone left equal-scoring phrases in an arbitrary order — and because this sort
            // feeds the cap below, that arbitrariness decided WHICH phrases survive, i.e. which
            // ones the user can ever see. The offset makes the bucket reproducible.
            let ordered = entries.enumerated().sorted { lhs, rhs in
                if lhs.element.score != rhs.element.score { return lhs.element.score > rhs.element.score }
                return lhs.offset < rhs.offset
            }
            for (_, entry) in ordered {
                if seen.insert(entry.phrase).inserted {
                    kept.append(entry.phrase)
                    if kept.count == maxPerCharacter { break }
                }
            }
            table[first] = kept
        }
    }

    public init(text: String) {
        self.init(lines: text.split(separator: "\n", omittingEmptySubsequences: true))
    }

    public init(contentsOf url: URL) throws {
        try self.init(text: String(contentsOf: url, encoding: .utf8))
    }

    private init(table: [Character: [String]]) {
        self.table = table
    }

    /// This table with the user's own phrases (issue #188) put first.
    ///
    /// Each character's list becomes its user phrases in the order given, then its built-in
    /// phrases minus any the user already listed, so a phrase in both appears once, at the
    /// user's position. User phrases are never capped. With `onlyUser`, the built-in phrases are
    /// dropped, unless there are no user phrases at all: then the built-in table is returned
    /// unchanged, so an empty or unreadable file never leaves 聯想 silently empty.
    public func merging(userPhrases: [String], onlyUser: Bool) -> AssociatedPhrases {
        var mine: [Character: [String]] = [:]
        for phrase in userPhrases {
            guard let first = phrase.first else { continue }
            mine[first, default: []].append(phrase)
        }
        if mine.isEmpty { return self }
        if onlyUser { return AssociatedPhrases(table: mine) }
        var merged = table
        for (first, phrases) in mine {
            let listed = Set(phrases)
            merged[first] = phrases + (table[first] ?? []).filter { !listed.contains($0) }
        }
        return AssociatedPhrases(table: merged)
    }

    /// The phrases suggested after `first` was committed, best first.
    ///
    /// Ordered by how many times each phrase has been committed in THIS trigger's list, with the
    /// static order (user phrases in file order, then built-in ones by LM score) as the
    /// tie-breaker — the same frequency-first rule the 倉頡/速成 lists follow, and nothing added
    /// to or traded against the score.
    ///
    /// `usageCount` is asked about the WHOLE phrase — 關係, not the continuation 係 — because the
    /// phrase is what this list offers and what a pick commits. That stays true when the
    /// 聯想只顯示接續字 display option shows only 係: the row displayed is shortened, the candidate
    /// picked is not.
    ///
    /// With the default (zero) counts the static order is preserved exactly, so a caller that
    /// does not opt into learning sees what it always saw.
    public func associations(for first: Character,
                             usageCount: (String) -> Int = { _ in 0 }) -> [String] {
        guard let phrases = table[first] else { return [] }
        // Read each count ONCE (it reaches a locked store), then sort the tuples.
        return phrases.enumerated().map { offset, phrase in
            (offset: offset, phrase: phrase, count: usageCount(phrase))
        }.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.offset < rhs.offset
        }.map(\.phrase)
    }
}
