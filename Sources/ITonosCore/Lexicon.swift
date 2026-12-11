import Foundation

/// The Greek word list, loaded from the compact `el.itonos` file
/// (see tools/build_dictionary.py for the format).
///
/// Two sorted views make every lookup a binary search:
///  * records sorted by key (lowercase, unaccented) -> accent variants
///  * a phonetic index -> words that sound the same (ο/ω, ι/η/υ/ει/οι, ε/αι)
public final class Lexicon: @unchecked Sendable {
    public struct Entry: Hashable, Sendable {
        public let word: String
        /// 0 (not seen in the frequency corpus) ... 90 (most frequent)
        public let frequency: Int
        let bytes: [UInt8]
    }

    public enum LoadError: Error { case badHeader, truncated, notFound }

    private let bytes: [UInt8]
    private let starts: [Int32]     // record start (frequency byte) for each record
    private let phonetic: [UInt32]  // record numbers sorted by phonetic key

    private let userLock = NSLock()
    private var userWords: [[UInt8]: Set<[UInt8]>] = [:]   // key -> lowercase words

    public var count: Int { starts.count }

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        guard let nl = bytes.firstIndex(of: 0x0A),
              let header = String(bytes: bytes[0..<nl], encoding: .ascii),
              header.hasPrefix("ITONOS-DICT 1 "),
              let n = Int(header.dropFirst("ITONOS-DICT 1 ".count))
        else { throw LoadError.badHeader }

        var starts = [Int32]()
        starts.reserveCapacity(n)
        var pos = nl + 1
        for _ in 0..<n {
            guard pos < bytes.count else { throw LoadError.truncated }
            starts.append(Int32(pos))
            var end = pos + 1
            while end < bytes.count && bytes[end] != 0x0A { end += 1 }
            pos = end + 1
        }
        guard pos + 4 * n <= bytes.count else { throw LoadError.truncated }
        var phonetic = [UInt32](repeating: 0, count: n)
        for i in 0..<n {
            let p = pos + 4 * i
            phonetic[i] = UInt32(bytes[p]) | UInt32(bytes[p + 1]) << 8 | UInt32(bytes[p + 2]) << 16 | UInt32(bytes[p + 3]) << 24
        }
        self.bytes = bytes
        self.starts = starts
        self.phonetic = phonetic
    }

    public convenience init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    /// The dictionary shipped with iTonos. Looks in the app bundle first
    /// (Contents/Resources/el.itonos), then in the SwiftPM resource bundle.
    public static func bundled() throws -> Lexicon {
        if let url = Bundle.main.url(forResource: "el", withExtension: "itonos") {
            return try Lexicon(contentsOf: url)
        }
        guard let url = Bundle.module.url(forResource: "el", withExtension: "itonos") else {
            throw LoadError.notFound
        }
        return try Lexicon(contentsOf: url)
    }

    // MARK: - Records

    private func wordRange(_ record: Int) -> Range<Int> {
        let s = Int(starts[record]) + 1
        var e = s
        while bytes[e] != 0x0A { e += 1 }
        return s..<e
    }

    private func entry(_ record: Int) -> Entry {
        let r = wordRange(record)
        let b = Array(bytes[r])
        return Entry(word: Greek.decode(b), frequency: Int(bytes[Int(starts[record])]) - 0x21, bytes: b)
    }

    /// -1, 0, 1 comparing the key of a record with `key`.
    private func compareKey(_ record: Int, _ key: [UInt8]) -> Int {
        let r = wordRange(record)
        var i = r.lowerBound, j = 0
        while i < r.upperBound && j < key.count {
            let a = Greek.keyTable[Int(bytes[i])], b = key[j]
            if a != b { return a < b ? -1 : 1 }
            i += 1; j += 1
        }
        let la = r.count, lb = key.count
        return la == lb ? 0 : (la < lb ? -1 : 1)
    }

    private func comparePhonetic(_ position: Int, _ pkey: [UInt8]) -> Int {
        let record = Int(phonetic[position])
        let p = Phonetics.key(Greek.key(bytes[wordRange(record)]))
        if p == pkey { return 0 }
        return p.lexicographicallyPrecedes(pkey) ? -1 : 1
    }

    private func equalRange(count n: Int, _ cmp: (Int) -> Int) -> Range<Int> {
        var lo = 0, hi = n
        while lo < hi { let m = (lo + hi) / 2; if cmp(m) < 0 { lo = m + 1 } else { hi = m } }
        let start = lo
        hi = n
        while lo < hi { let m = (lo + hi) / 2; if cmp(m) <= 0 { lo = m + 1 } else { hi = m } }
        return start..<lo
    }

    // MARK: - Lookups

    /// All words with this key (same letters, any accents / case), most
    /// frequent first. Includes user words.
    func variants(ofKey key: [UInt8]) -> [Entry] {
        var out = equalRange(count: starts.count) { compareKey($0, key) }.map(entry)
        userLock.lock()
        if let extra = userWords[key] {
            for w in extra where !out.contains(where: { Greek.lower($0.bytes) == w }) {
                out.append(Entry(word: Greek.decode(w), frequency: 0, bytes: w))
            }
        }
        userLock.unlock()
        return out
    }

    /// True if any word has this key.
    func hasKey(_ key: [UInt8]) -> Bool {
        if !equalRange(count: starts.count, { compareKey($0, key) }).isEmpty { return true }
        userLock.lock(); defer { userLock.unlock() }
        return userWords[key] != nil
    }

    /// Words that sound like `key` (same phonetic key), most frequent first.
    func soundAlikes(ofKey key: [UInt8]) -> [Entry] {
        let pkey = Phonetics.key(key)
        let range = equalRange(count: phonetic.count) { comparePhonetic($0, pkey) }
        return range.map { entry(Int(phonetic[$0])) }.sorted { $0.frequency > $1.frequency }
    }

    /// Exact spelling check (case-insensitive, accent-sensitive).
    public func contains(_ word: String) -> Bool {
        guard let b = Greek.encode(word) else { return false }
        let lower = Greek.normalizedLower(b)
        return variants(ofKey: Greek.key(b)).contains { Greek.lower($0.bytes) == lower }
    }

    // MARK: - User dictionary

    public func addUserWord(_ word: String) {
        guard let b = Greek.encode(word) else { return }
        userLock.lock()
        userWords[Greek.key(b), default: []].insert(Greek.normalizedLower(b))
        userLock.unlock()
    }

    public func removeUserWord(_ word: String) {
        guard let b = Greek.encode(word) else { return }
        userLock.lock()
        let k = Greek.key(b)
        userWords[k]?.remove(Greek.normalizedLower(b))
        if userWords[k]?.isEmpty == true { userWords[k] = nil }
        userLock.unlock()
    }

    public func setUserWords(_ words: [String]) {
        userLock.lock()
        userWords = [:]
        userLock.unlock()
        words.forEach(addUserWord)
    }
}
