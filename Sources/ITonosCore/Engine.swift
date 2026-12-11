import Foundation

/// What iTonos thinks of a word.
public enum Verdict: Equatable, Sendable {
    /// Not something we check: not Greek, a single letter, or ALL CAPS.
    case ignored
    /// Spelled correctly.
    case correct
    /// A confident fix that may be applied automatically.
    case correction(Correction)
    /// Not a known word; here are the best guesses (may be empty).
    case misspelled(suggestions: [String])
}

public struct Correction: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// The tonos (or dialytika) was missing: καλημερα -> καλημέρα
        case missingAccent
        /// The tonos was on the wrong letter, or not needed: ποιό -> ποιο
        case wrongAccent
        /// Letters that sound alike were confused: ο/ω, ι/η/υ/ει/οι, ε/αι,
        /// double consonants: σιμερα -> σήμερα, παρακαλο -> παρακαλώ
        case soundAlike
        /// An ordinary typo (one letter off): καλημεαρ -> καλημέρα
        case typo
    }

    public let kind: Kind
    public let original: String
    public let replacement: String
    /// Other plausible words, best first (the replacement is first).
    public let alternatives: [String]
}

public struct EngineOptions: Sendable {
    /// Fix a missing or misplaced tonos.
    public var fixAccents = true
    /// Fix ο/ω, ι/η/υ/ει/οι, ε/αι and double-consonant confusions.
    public var fixSoundAlikes = true
    /// Also fix one-letter typos when there is a single clear candidate.
    public var fixTypos = false
    /// When a word has several valid accentuations (αλλά / άλλα), use the
    /// most common one instead of only suggesting.
    public var pickMostCommonWhenAmbiguous = true

    /// How many frequency classes (~1.2x each) the most common accent variant
    /// must lead by to count as unambiguous (10 ≈ 7x more common).
    public var accentDominance = 10
    /// How many classes a sound-alike word must beat the best accent-only fix
    /// by before we prefer it (κανο -> κάνω rather than κανό).
    public var soundAlikePenalty = 20
    /// How many classes the best sound-alike must lead the runner-up by.
    public var soundAlikeDominance = 8
    /// How many classes a typo fix must lead the runner-up by.
    public var typoDominance = 12

    public init() {}
}

/// The spell checking / accenting engine. Thread-safe once created.
public final class Engine: @unchecked Sendable {
    public let lexicon: Lexicon

    public init(lexicon: Lexicon) { self.lexicon = lexicon }

    public convenience init() throws { self.init(lexicon: try Lexicon.bundled()) }

    // MARK: - Single words

    public func check(_ word: String, options: EngineOptions = EngineOptions()) -> Verdict {
        guard let typed = Greek.encode(word), typed.count >= 2, !Greek.isAllCaps(typed) else { return .ignored }
        let lower = Greek.normalizedLower(typed)
        let key = Greek.key(typed)
        let group = dedupe(lexicon.variants(ofKey: key))

        if group.contains(where: { Greek.lower($0.bytes) == lower }) { return .correct }
        if isValidWithEnclitic(lower) { return .correct }

        let sound = dedupe(lexicon.soundAlikes(ofKey: key).filter { Greek.key($0.bytes) != key })
        let bestAccent = group.first
        let accentForms = group.map { render(typed, $0.bytes) }
        let soundForms = sound.map { render(typed, $0.bytes) }
        let alternatives = unique(accentForms + soundForms)

        // 1. Sound-alike letters (ο/ω, ι/η/υ/ει/οι, ε/αι, λλ/λ).
        if let s0 = sound.first, s0.frequency > 0,
           bestAccent.map({ s0.frequency >= $0.frequency + options.soundAlikePenalty }) ?? true {
            let s0Key = Greek.key(s0.bytes)
            var runner = sound.first(where: { Greek.key($0.bytes) != s0Key })?.frequency ?? -99
            if let b = bestAccent { runner = max(runner, b.frequency) }
            if s0.frequency - runner >= options.soundAlikeDominance {
                let replacement = render(typed, s0.bytes)
                if options.fixSoundAlikes {
                    return .correction(Correction(kind: .soundAlike, original: word, replacement: replacement,
                                                  alternatives: unique([replacement] + alternatives)))
                }
                return .misspelled(suggestions: unique([replacement] + alternatives))
            }
        }

        // 2. Same letters, accents differ.
        if let best = bestAccent {
            let kind: Correction.Kind = Greek.accentCount(lower) == 0 ? .missingAccent : .wrongAccent
            let unambiguous = group.count == 1 || best.frequency - group[1].frequency >= options.accentDominance
            let confident = unambiguous || (kind == .missingAccent && options.pickMostCommonWhenAmbiguous)
            if options.fixAccents && confident {
                return .correction(Correction(kind: kind, original: word, replacement: accentForms[0],
                                              alternatives: alternatives))
            }
            return .misspelled(suggestions: alternatives)
        }

        // 3. Anything else: typo candidates.
        let ranked = rankedSuggestions(typed: typed, key: key, limit: 8)
        if options.fixTypos, let top = ranked.first, top.cost <= 3 {
            let runner = ranked.dropFirst().first?.score ?? -999
            if top.score - runner >= options.typoDominance && top.frequency > 0 {
                return .correction(Correction(kind: .typo, original: word, replacement: top.word,
                                              alternatives: ranked.map(\.word)))
            }
        }
        return .misspelled(suggestions: unique(alternatives + ranked.map(\.word)))
    }

    /// Spelling suggestions for any word, best first.
    public func suggestions(for word: String, limit: Int = 6) -> [String] {
        guard let typed = Greek.encode(word) else { return [] }
        let key = Greek.key(typed)
        return Array(rankedSuggestions(typed: typed, key: key, limit: limit).map(\.word).prefix(limit))
    }

    // MARK: - Whole texts

    public struct Issue: Sendable {
        /// Range of the word in the text, in UTF-16 units (NSRange-compatible).
        public let location: Int
        public let length: Int
        public let word: String
        public let verdict: Verdict
    }

    /// Checks every Greek word in `text`. Only words that are not `.correct`
    /// / `.ignored` are returned.
    public func issues(in text: String, options: EngineOptions = EngineOptions()) -> [Issue] {
        Tokenizer.greekWords(in: text).compactMap { token in
            let v = check(token.word, options: options)
            switch v {
            case .correct, .ignored: return nil
            default: return Issue(location: token.location, length: token.length, word: token.word, verdict: v)
            }
        }
    }

    /// Applies every confident correction to `text` and returns the result.
    public func correct(_ text: String, options: EngineOptions = EngineOptions()) -> (text: String, changes: [Correction]) {
        let nsText = NSMutableString(string: text)
        var changes: [Correction] = []
        for issue in issues(in: text, options: options).reversed() {
            if case .correction(let c) = issue.verdict {
                nsText.replaceCharacters(in: NSRange(location: issue.location, length: issue.length), with: c.replacement)
                changes.append(c)
            }
        }
        return (nsText as String, changes.reversed())
    }

    // MARK: - Internals

    /// "βοήθησέ" in "βοήθησέ με": a second tonos from an enclitic pronoun.
    private func isValidWithEnclitic(_ lower: [UInt8]) -> Bool {
        guard Greek.accentCount(lower) == 2, let last = lower.lastIndex(where: Greek.hasTonos) else { return false }
        var w = lower
        w[last] = Greek.stripTable[Int(w[last])]
        return lexicon.variants(ofKey: Greek.key(w)).contains { Greek.lower($0.bytes) == w }
    }

    /// Keeps the first (most frequent) of entries that only differ in case.
    private func dedupe(_ entries: [Lexicon.Entry]) -> [Lexicon.Entry] {
        var seen = Set<[UInt8]>()
        return entries.filter { seen.insert(Greek.lower($0.bytes)).inserted }
    }

    private func unique(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { seen.insert($0).inserted }
    }

    /// A dictionary word written with the capitalisation the user typed.
    private func render(_ typed: [UInt8], _ dictWord: [UInt8]) -> String {
        Greek.decode(Greek.applyCase(of: typed, to: dictWord))
    }

    struct Ranked { let word: String; let frequency: Int; let cost: Int; let score: Int }

    private func rankedSuggestions(typed: [UInt8], key: [UInt8], limit: Int) -> [Ranked] {
        var best: [[UInt8]: Ranked] = [:]
        func add(_ entries: [Lexicon.Entry], cost: Int) {
            for e in entries {
                let lower = Greek.lower(e.bytes)
                let r = Ranked(word: render(typed, e.bytes), frequency: e.frequency, cost: cost,
                               score: e.frequency - 12 * cost)
                if let old = best[lower], old.score >= r.score { continue }
                best[lower] = r
            }
        }
        add(lexicon.variants(ofKey: key), cost: 0)
        add(lexicon.soundAlikes(ofKey: key), cost: 1)

        let d1 = Self.edits(key)
        for e in d1 where lexicon.hasKey(e) { add(lexicon.variants(ofKey: e), cost: 2) }
        if best.count < limit {
            for e in d1 { add(lexicon.soundAlikes(ofKey: e), cost: 3) }
        }
        if best.isEmpty && key.count <= 12 {
            var seen = Set<[UInt8]>()
            for e1 in d1 {
                for e2 in Self.edits(e1) where seen.insert(e2).inserted && lexicon.hasKey(e2) {
                    add(lexicon.variants(ofKey: e2), cost: 4)
                }
            }
        }
        let typedLower = Greek.normalizedLower(typed)
        return best.filter { $0.key != typedLower }.values
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.word < $1.word }
            .prefix(limit).map { $0 }
    }

    /// Keys one edit away: deletions, transpositions, substitutions, insertions.
    static func edits(_ key: [UInt8]) -> Set<[UInt8]> {
        var out = Set<[UInt8]>()
        let n = key.count
        for i in 0..<n {
            var d = key; d.remove(at: i); if !d.isEmpty { out.insert(d) }
            if i + 1 < n { var t = key; t.swapAt(i, i + 1); out.insert(t) }
            for c in Greek.baseLetters where c != key[i] { var r = key; r[i] = c; out.insert(r) }
        }
        for i in 0...n {
            for c in Greek.baseLetters { var ins = key; ins.insert(c, at: i); out.insert(ins) }
        }
        out.remove(key)
        return out
    }
}

/// Splits text into runs of Greek letters (with UTF-16 offsets).
public enum Tokenizer {
    public struct Token: Equatable, Sendable {
        public let word: String
        public let location: Int
        public let length: Int
    }

    public static func greekWords(in text: String) -> [Token] {
        var tokens: [Token] = []
        var current = String.UnicodeScalarView()
        var start = 0, offset = 0
        var touchesOther = false   // glued to Latin letters / digits: skip
        var prevWasOther = false

        func flush(nextIsOther: Bool) {
            if !current.isEmpty && !touchesOther && !nextIsOther {
                tokens.append(Token(word: String(current), location: start, length: offset - start))
            }
            current = String.UnicodeScalarView()
            touchesOther = false
        }

        for s in text.unicodeScalars {
            let len = s.utf16.count
            let isCombining = (0x0300...0x036F).contains(s.value)
            if Greek.isLetter(s) || (isCombining && !current.isEmpty) {
                if current.isEmpty { start = offset; touchesOther = prevWasOther }
                current.append(s)
                prevWasOther = false
            } else {
                let other = s.properties.isAlphabetic || s.properties.numericType != nil || s == "_"
                flush(nextIsOther: other)
                prevWasOther = other
            }
            offset += len
        }
        flush(nextIsOther: false)
        return tokens
    }
}
