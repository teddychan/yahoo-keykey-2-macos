import Cocoa
import DragonKit
import KeyKeyEngine

// Process-wide, load-once store for the heavy IME resources. IMK creates one
// InputController per client (per app), so loading these per instance duplicated
// ~55–80 MB across every app. This singleton loads each resource exactly once and
// every controller reads from it; the engine types are value-type structs (and
// CandidateUsageStore is a shared class), so reads do not copy.
final class SharedResources {
    static let shared = SharedResources()

    // Where KeyKey's own on-disk data lives: the per-list adaptive-ordering store used by
    // 倉頡/速成/聯想, and the per-character store 拼音 still ranks by. A local debug build gets its OWN directory
    // rather than sharing the installed IME's — the reasoning is on
    // CandidateUsageStore.supportDirectory(named:). The Uninstall pane removes this exact URL,
    // which is what sweeps up BOTH learning files, so the directory must be named in one place
    // (AppMenuController.uninstallConfig reads it here).
    static let supportDirectory = CandidateUsageStore.supportDirectory(
        named: DragonAbout.isDebugBuild() ? "YahooKeyKey2 Debug" : "YahooKeyKey2"
    )

    // Single-character LM ranking (higher = more common) the 倉頡/速成 engines sort by, in both
    // 倉頡版本: wildcard and completion lists always, and an exact code's list in 五代. Computed once.
    let characterRank: [Character: Double]
    // The 聯想 table. InputController reads it here on every commit rather than keeping a copy, so
    // a reload of the user's phrase file reaches controllers that are already open.
    #if KEYKEY_USER_PHRASES
    // Debug builds only (issue #188): the built-in list merged with the user's phrase file, or
    // only the user's phrases with 只用我的詞語. Both tables are kept, so the setting needs no rebuild.
    let userPhrases: UserPhraseStore
    var associatedPhrases: AssociatedPhrases {
        userPhrases.associations(onlyMine: Preferences.userPhrasesOnlyEnabled)
    }
    #else
    let associatedPhrases: AssociatedPhrases
    #endif
    let hanConvertFilter: HanConvertFilter
    // One shared adaptive-ordering store across all controllers: per-candidate-list commit counts,
    // used by 倉頡/速成 and 聯想字詞.
    let candidateUsage: CandidateUsageStore
    // The per-character store, still the one 拼音 ranks by — 拼音 is out of the per-list change,
    // so it must keep reading and writing exactly what it did before (see InputController).
    let userFreq: UserFrequency
    // Small pinyin→zhuyin syllable map (eager; ~422 rows, tiny). Backs the Pinyin segmenter.
    let pinyinSyllableTable: PinyinSyllableTable
    // The heavy Pinyin LM index (~55–80 MB), resident ONLY while at least one controller is in
    // Pinyin mode (ref-counted). Built lazily from data.txt on the first acquire.
    let pinyinIndexCache: RefCountedResource<TonelessLanguageModelIndex>
    // The same LM keyed by full readings, tones kept, for 智慧注音. Same cost, same lifecycle:
    // resident only while a controller is in 注音 with 智慧選字 on.
    let zhuyinSmartIndexCache: RefCountedResource<TonelessLanguageModelIndex>

    // The 注音 (ㄅ半) character table, behind its OWN lock: it shares nothing with the 倉頡 set
    // below and must not be serialized behind a 倉頡版本 reload. Built on first use (see
    // `zhuyinTable`), which is why it is a var rather than a `let` set in init.
    private let zhuyinLock = NSLock()
    private var cachedZhuyinTable: ZhuyinTable?

    // The selected 倉頡版本, the table it loads, and the two indexes derived from them are ONE
    // piece of state that has to change together, so a single lock guards the whole set and
    // loadCangjieTables() publishes it in one step. Previously the two caches were each locked but
    // the table they derive from was not — the mixed discipline left a version change observable
    // half-applied.
    //
    // SharedResources is prewarmed off the main thread and read from every input controller, so
    // the lock is what makes that safe. NSLock is NOT recursive: code holding `tablesLock` must
    // read these stored properties directly and never call back through the accessors below.
    private let tablesLock = NSLock()
    private var loadedVersion: CangjieVersion
    private var loadedCangjieTable: CangjieTable
    // Both are built lazily on first access rather than at launch: the 速成 table arrays + sorts
    // every Cangjie entry, and the reverse (char → 倉頡 code) index is only read when 反查提示 is
    // on (off by default). Cleared — not rebuilt — by loadCangjieTables() on a version change;
    // the next access rebuilds against whatever was just loaded.
    private var cachedSimplexTable: SimplexTable?
    private var cachedCodeIndex: CangjieCodeIndex?

    // The Cangjie table for the selected 倉頡版本.
    var cangjieTable: CangjieTable {
        tablesLock.lock()
        defer { tablesLock.unlock() }
        return loadedCangjieTable
    }

    // Whether an exact code's candidate list keeps the table's own order: true for 三代, whose
    // Yahoo! KeyKey table (and 速成 table) carries Yahoo's order for each code. A wildcard or
    // completion list has no such order — it is gathered from many codes — so the engines rank it
    // by `characterRank` in both versions. User-learning applies on top either way.
    var cangjieKeepsTableOrder: Bool {
        tablesLock.lock()
        defer { tablesLock.unlock() }
        return loadedVersion == .v3
    }

    private init() {
        // Read data.txt to a String ONCE, split it into lines ONCE, then build both the LM
        // ranking and the associated phrases from that SAME line array (the previous code
        // split and tokenized data.txt twice — once per consumer).
        let dataText: String?
        if let url = Bundle.main.url(forResource: "data", withExtension: "txt") {
            dataText = try? String(contentsOf: url, encoding: .utf8)
        } else {
            dataText = nil
        }

        let builtInAssociations: AssociatedPhrases
        if let text = dataText {
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            // Derive the character ranking straight from the lines WITHOUT building the full
            // LM: nothing at runtime needs the whole model, and streaming avoids the transient
            // ~55–80 MB table (lower launch peak memory + faster startup).
            characterRank = LanguageModel.characterScores(fromLines: lines)
            #if KEYKEY_USER_PHRASES
            builtInAssociations = AssociatedPhrases(
                lines: lines, maxPerCharacter: UserPhraseFile.builtInPhrasesPerCharacter)
            #else
            builtInAssociations = AssociatedPhrases(lines: lines)
            #endif
        } else {
            NSLog("YahooKeyKey: data.txt missing; running with empty character ranking")
            characterRank = [:]
            NSLog("YahooKeyKey: data.txt missing; running with empty associated phrases")
            builtInAssociations = AssociatedPhrases(text: "")
        }
        #if KEYKEY_USER_PHRASES
        // Reads the phrase file now, on the prewarm thread, never on a key press.
        userPhrases = UserPhraseStore(builtIn: builtInAssociations,
                                      fileURL: UserPhraseFile.url(in: Self.supportDirectory))
        #else
        associatedPhrases = builtInAssociations
        #endif

        // Placeholder empties satisfy Swift's two-phase init; the real table for the
        // selected version is loaded by loadCangjieTables() at the end of init (once every
        // stored property is set, so an instance method may be called).
        loadedVersion = .v5
        loadedCangjieTable = CangjieTable(text: "")

        // Load the bundled TC→SC table for the "輸出簡體字" toggle; fail safe to an empty
        // (pass-through) table if missing, so the toggle simply leaves text unchanged.
        let hanConvertTable: HanConvertTable
        if let url = Bundle.main.url(forResource: "opencc-TSCharacters", withExtension: "txt"),
           let loaded = try? HanConvertTable(contentsOf: url) {
            hanConvertTable = loaded
        } else {
            NSLog("YahooKeyKey: opencc-TSCharacters.txt missing; Simplified output disabled (pass-through)")
            hanConvertTable = HanConvertTable(text: "")
        }
        hanConvertFilter = HanConvertFilter(direction: .traditionalToSimplified, table: hanConvertTable)

        // Load the persisted adaptive-ordering store once (fail-safe to empty if absent/corrupt).
        // Explicit directory, not a default: a debug build must not read or write the installed
        // IME's counts.
        candidateUsage = CandidateUsageStore(
            fileURL: CandidateUsageStore.defaultFileURL(directory: Self.supportDirectory))
        // Same directory, and still live: 拼音 ranks by this store, so it is neither retired nor
        // frozen. Explicit directory, not a default, for the reason above.
        userFreq = UserFrequency(fileURL: UserFrequency.defaultFileURL(directory: Self.supportDirectory))

        // Pinyin syllable map: small, always loaded; fail-safe to empty if the resource is missing.
        if let url = Bundle.main.url(forResource: "pinyin-zhuyin", withExtension: "txt"),
           let loaded = try? PinyinSyllableTable(contentsOf: url) {
            pinyinSyllableTable = loaded
        } else {
            NSLog("YahooKeyKey: pinyin-zhuyin.txt missing; Pinyin input unavailable")
            pinyinSyllableTable = PinyinSyllableTable(text: "")
        }
        // Pinyin LM index: built lazily on first acquire (i.e. when a controller enters Pinyin),
        // by re-reading data.txt. Released when no controller holds Pinyin (see InputController).
        pinyinIndexCache = RefCountedResource {
            if let url = Bundle.main.url(forResource: "data", withExtension: "txt"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                return TonelessLanguageModelIndex(text: text)
            }
            NSLog("YahooKeyKey: data.txt missing; Pinyin index empty")
            return TonelessLanguageModelIndex(text: "")
        }

        zhuyinSmartIndexCache = RefCountedResource {
            if let url = Bundle.main.url(forResource: "data", withExtension: "txt"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                return TonelessLanguageModelIndex(text: text, keepTones: true)
            }
            NSLog("YahooKeyKey: data.txt missing; 智慧注音 index empty")
            return TonelessLanguageModelIndex(text: "", keepTones: true)
        }

        // All stored properties are now set: load the real Cangjie table for the selected
        // version. simplexTable/cangjieCodeIndex are lazy and build on first access.
        loadCangjieTables(version: Preferences.cangjieVersion)
    }

    // Load the Cangjie table for the given version. 五代 uses the bundled ibus table; 三代 uses
    // the Yahoo! KeyKey table (cj-ext), whose exact codes keep its native line order (see
    // cangjieKeepsTableOrder).
    private func loadCangjieTables(version: CangjieVersion) {
        // Read the file OUTSIDE the lock — no reason to hold readers off during disk I/O.
        let table: CangjieTable
        switch version {
        case .v5:
            table = Self.loadCangjie(resource: "cangjie")
        case .v3:
            table = Self.loadCangjie(resource: "cangjie-yahoo")
        }
        // Publish the whole set in one step, dropping the derived caches along with it: both
        // are built from this table and version, so they must rebuild against what was just
        // loaded. Rebuilding is deferred to the next access rather than done eagerly here.
        tablesLock.lock()
        loadedVersion = version
        loadedCangjieTable = table
        cachedSimplexTable = nil
        cachedCodeIndex = nil
        tablesLock.unlock()
    }

    // Builds the Simplex table for `version`. 五代 derives it from the Cangjie table; 三代 loads
    // the Yahoo 速成 table's own native order directly, falling back to deriving from Cangjie if
    // simplex-yahoo.txt is missing.
    private static func buildSimplexTable(version: CangjieVersion, cangjieTable: CangjieTable) -> SimplexTable {
        switch version {
        case .v5:
            return SimplexTable(cangjie: cangjieTable)
        case .v3:
            if let url = Bundle.main.url(forResource: "simplex-yahoo", withExtension: "txt"),
               let loaded = try? SimplexTable(quickCodeContentsOf: url) {
                return loaded
            }
            NSLog("YahooKeyKey: simplex-yahoo.txt missing; deriving Simplex from Cangjie")
            return SimplexTable(cangjie: cangjieTable)
        }
    }

    // The Simplex (速成) table for the currently-selected 倉頡版本, built lazily on first access
    // and cached until the version changes (see loadCangjieTables). Thread-safe via tablesLock.
    var simplexTable: SimplexTable {
        tablesLock.lock()
        defer { tablesLock.unlock() }
        if let cached = cachedSimplexTable { return cached }
        // Built from the version PUBLISHED WITH this table, not from a fresh Preferences read:
        // the two could disagree if the user switched 倉頡版本 between the load and this access,
        // which would derive a 三代 Simplex table from the 五代 Cangjie table.
        let built = Self.buildSimplexTable(version: loadedVersion, cangjieTable: loadedCangjieTable)
        cachedSimplexTable = built
        return built
    }

    // The reverse (char → 倉頡 code) index for the 反查/拆碼提示 hint, built lazily on first
    // access (it's only read when Preferences.codeHintEnabled is true) and cached until the
    // 倉頡版本 changes (see loadCangjieTables). Thread-safe via tablesLock.
    var cangjieCodeIndex: CangjieCodeIndex {
        tablesLock.lock()
        defer { tablesLock.unlock() }
        if let cached = cachedCodeIndex { return cached }
        let built = CangjieCodeIndex(table: loadedCangjieTable)
        cachedCodeIndex = built
        return built
    }

    // The 注音 (ㄅ半) table for the 注音 input method, built on FIRST USE and kept.
    //
    // Not loaded at launch: it is ~1.2 MB of text that only a 注音 typist ever reads, and a
    // 倉頡/速成/拼音 user should not pay to parse it. Not ref-counted like the Pinyin index
    // either: what it holds after the renderable filter is ~35k single characters — small enough
    // that dropping it on every mode switch would cost more parses than it saves memory, and far
    // from the ~55–80 MB that made the Pinyin index worth releasing.
    //
    // The lock is HELD across the parse, unlike loadCangjieTables() which reads its file outside
    // one. That is deliberate at this call site: the alternative lets two controllers entering 注音
    // at once each build a table and one of them throw its copy away, and the wait it can cause is
    // the other controller's first composition only.
    var zhuyinTable: ZhuyinTable {
        zhuyinLock.lock()
        defer { zhuyinLock.unlock() }
        if let cachedZhuyinTable { return cachedZhuyinTable }
        let built: ZhuyinTable
        if let url = Bundle.main.url(forResource: "zhuyin-yahoo", withExtension: "txt"),
           let loaded = try? ZhuyinTable(contentsOf: url) {
            built = loaded
        } else {
            NSLog("YahooKeyKey: zhuyin-yahoo.txt missing; 注音 input unavailable")
            built = ZhuyinTable(text: "")
        }
        cachedZhuyinTable = built
        return built
    }

    // The currently-resident Pinyin index (non-nil while a controller holds Pinyin), or an empty
    // index when none is resident. The Pinyin module's makeEngine reads this; the controller
    // manages acquire/release so the index is built only while Pinyin is actually in use.
    var pinyinIndexOrEmpty: TonelessLanguageModelIndex {
        pinyinIndexCache.current ?? TonelessLanguageModelIndex(text: "")
    }

    // The resident 智慧注音 index, or an empty one when no controller holds it (see pinyinIndexOrEmpty).
    var zhuyinSmartIndexOrEmpty: TonelessLanguageModelIndex {
        zhuyinSmartIndexCache.current ?? TonelessLanguageModelIndex(text: "", keepTones: true)
    }

    private static func loadCangjie(resource: String) -> CangjieTable {
        if let url = Bundle.main.url(forResource: resource, withExtension: "txt"),
           let loaded = try? CangjieTable(contentsOf: url) {
            return loaded
        }
        NSLog("YahooKeyKey: \(resource).txt missing; running with empty Cangjie table")
        return CangjieTable(text: "")
    }

    // Rebuild the table for the currently-selected version and notify controllers to
    // rebuild their live engines. Called when the user changes 倉頡版本 in Settings.
    func reloadCangjieTables() {
        loadCangjieTables(version: Preferences.cangjieVersion)
        NotificationCenter.default.post(name: .cangjieVersionChanged, object: nil)
    }
}
