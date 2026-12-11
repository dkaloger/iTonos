import Foundation

/// Helpers for Modern Greek text.
///
/// Internally every Greek letter is one byte in ISO-8859-7 (the encoding of
/// the bundled dictionary), so a word is a small `[UInt8]` and all lookups are
/// plain byte comparisons. ISO-8859-7 maps U+0386...U+03CE to 0xB6...0xFE,
/// i.e. `byte = scalar - 0x2D0`.
public enum Greek {
    // Lowercase base letters (bytes).
    static let alpha: UInt8 = 0xE1, epsilon: UInt8 = 0xE5, eta: UInt8 = 0xE7, iota: UInt8 = 0xE9
    static let omicron: UInt8 = 0xEF, upsilon: UInt8 = 0xF5, omega: UInt8 = 0xF9
    static let finalSigma: UInt8 = 0xF2, sigma: UInt8 = 0xF3

    /// The 24 base letters used to generate typo candidates (σ stands for ς too).
    static let baseLetters: [UInt8] = (0xE1...0xF9).filter { $0 != 0xF2 }

    /// byte -> lowercase byte (identity for non-letters).
    static let lowerTable: [UInt8] = {
        var t = (0...255).map { UInt8($0) }
        for b in 0xC1...0xD9 where b != 0xD2 { t[b] = UInt8(b + 0x20) }
        t[0xB6] = 0xDC; t[0xB8] = 0xDD; t[0xB9] = 0xDE; t[0xBA] = 0xDF
        t[0xBC] = 0xFC; t[0xBE] = 0xFD; t[0xBF] = 0xFE; t[0xDA] = 0xFA; t[0xDB] = 0xFB
        return t
    }()

    /// byte -> uppercase byte. ΐ, ΰ and ς have no single-letter uppercase in
    /// ISO-8859-7; ς -> Σ, the other two stay lowercase.
    static let upperTable: [UInt8] = {
        var t = (0...255).map { UInt8($0) }
        for (b, l) in lowerTable.enumerated() where l != UInt8(b) { t[Int(l)] = UInt8(b) }
        t[0xF2] = 0xD3
        return t
    }()

    /// lowercase byte -> same letter without tonos / dialytika.
    static let stripTable: [UInt8] = {
        var t = (0...255).map { UInt8($0) }
        t[0xDC] = alpha; t[0xDD] = epsilon; t[0xDE] = eta; t[0xDF] = iota; t[0xC0] = iota
        t[0xE0] = upsilon; t[0xFA] = iota; t[0xFB] = upsilon; t[0xFC] = omicron
        t[0xFD] = upsilon; t[0xFE] = omega
        return t
    }()

    /// byte -> key byte: lowercase, no accents, ς -> σ.
    static let keyTable: [UInt8] = {
        var t = [UInt8](repeating: 0, count: 256)
        for b in 0...255 {
            var k = stripTable[Int(lowerTable[b])]
            if k == finalSigma { k = sigma }
            t[b] = k
        }
        return t
    }()

    /// lowercase base vowel -> with tonos.
    static let tonosTable: [UInt8: UInt8] = [
        alpha: 0xDC, epsilon: 0xDD, eta: 0xDE, iota: 0xDF, omicron: 0xFC, upsilon: 0xFD, omega: 0xFE,
        0xFA: 0xC0, 0xFB: 0xE0,
    ]
    /// lowercase base vowel -> with dialytika.
    static let dialytikaTable: [UInt8: UInt8] = [iota: 0xFA, upsilon: 0xFB, 0xDF: 0xC0, 0xFD: 0xE0]

    /// Bytes that are lowercase letters carrying tonos (ά έ ή ί ό ύ ώ ΐ ΰ).
    static func hasTonos(_ lower: UInt8) -> Bool {
        switch lower {
        case 0xDC, 0xDD, 0xDE, 0xDF, 0xFC, 0xFD, 0xFE, 0xC0, 0xE0: return true
        default: return false
        }
    }

    static func isUpper(_ b: UInt8) -> Bool { lowerTable[Int(b)] != b }

    /// True if the scalar is a Greek letter in the monotonic range (with or
    /// without tonos / dialytika).
    public static func isLetter(_ s: Unicode.Scalar) -> Bool {
        let v = s.value
        guard v >= 0x0386 && v <= 0x03CE else { return false }
        return v != 0x0387 && v != 0x038B && v != 0x038D && v != 0x03A2
    }

    static func byte(_ s: Unicode.Scalar) -> UInt8? {
        isLetter(s) ? UInt8(s.value - 0x2D0) : nil
    }

    static func scalar(_ b: UInt8) -> Unicode.Scalar {
        Unicode.Scalar(UInt32(b) + 0x2D0)!
    }

    /// Encodes a word made only of Greek letters. Returns nil otherwise.
    /// Decomposed input (letter + combining accent) is composed first.
    public static func encode(_ word: String) -> [UInt8]? {
        let nfc = word.precomposedStringWithCanonicalMapping
        var out: [UInt8] = []
        out.reserveCapacity(nfc.unicodeScalars.count)
        for s in nfc.unicodeScalars {
            guard let b = byte(s) else { return nil }
            out.append(b)
        }
        return out.isEmpty ? nil : out
    }

    public static func decode<C: Collection>(_ bytes: C) -> String where C.Element == UInt8 {
        var s = String.UnicodeScalarView()
        for b in bytes { s.append(scalar(b)) }
        return String(s)
    }

    static func key<C: Collection>(_ bytes: C) -> [UInt8] where C.Element == UInt8 {
        bytes.map { keyTable[Int($0)] }
    }

    static func lower(_ bytes: [UInt8]) -> [UInt8] { bytes.map { lowerTable[Int($0)] } }

    /// Lowercased, with a trailing σ turned into ς (people often type σ).
    static func normalizedLower(_ bytes: [UInt8]) -> [UInt8] {
        var l = lower(bytes)
        if l.count > 1, l[l.count - 1] == sigma { l[l.count - 1] = finalSigma }
        return l
    }

    static func accentCount(_ bytes: [UInt8]) -> Int {
        bytes.reduce(0) { $0 + (hasTonos(lowerTable[Int($1)]) ? 1 : 0) }
    }

    /// Number of vowel groups, a rough syllable count (diphthongs count once).
    static func syllableCount(_ bytes: [UInt8]) -> Int {
        let k = key(bytes)
        var count = 0
        var prevVowel = false
        for (i, b) in k.enumerated() {
            let vowel = [alpha, epsilon, eta, iota, omicron, upsilon, omega].contains(b)
            if vowel {
                let isDiphthongTail = prevVowel && i > 0 &&
                    ((b == iota && [alpha, epsilon, omicron, upsilon].contains(k[i - 1])) ||
                     (b == upsilon && [alpha, epsilon, omicron, eta].contains(k[i - 1])))
                let lower = lowerTable[Int(bytes[i])]
                let hiatus = lower == 0xFA || lower == 0xFB || lower == 0xC0 || lower == 0xE0
                if !isDiphthongTail || hiatus { count += 1 }
            }
            prevVowel = vowel
        }
        return count
    }

    /// All letters uppercase (and more than one letter): Greek drops accents
    /// in capitals, so such words are never "missing" a tonos.
    static func isAllCaps(_ bytes: [UInt8]) -> Bool {
        bytes.count > 1 && bytes.allSatisfy { isUpper($0) || $0 == 0xC0 || $0 == 0xE0 }
    }

    /// Writes `target` (a dictionary word) using the capitalisation the user
    /// typed in `typed`. Both must have the same key length when
    /// `positional` is true; otherwise only an initial capital is copied.
    static func applyCase(of typed: [UInt8], to target: [UInt8]) -> [UInt8] {
        var out = lower(target)
        if typed.count == target.count {
            for i in 0..<out.count where isUpper(typed[i]) { out[i] = upperTable[Int(out[i])] }
        } else if let first = typed.first, isUpper(first), !out.isEmpty {
            out[0] = upperTable[Int(out[0])]
            if isAllCaps(typed) { out = out.map { upperTable[Int($0)] } }
        }
        return out
    }

    /// True if both words have the same letters, ignoring accents and case.
    public static func sameLetters(_ a: String, _ b: String) -> Bool {
        guard let x = encode(a), let y = encode(b) else { return a == b }
        return key(x) == key(y)
    }

    /// True if `word` starts with the letters of `prefix`, ignoring accents and case.
    public static func lettersStart(_ word: String, with prefix: String) -> Bool {
        guard let w = encode(word), let p = encode(prefix), p.count <= w.count else { return false }
        return key(w).starts(with: key(p))
    }

    /// True if the string consists only of Greek letters.
    public static func isGreekWord(_ s: String) -> Bool { encode(s) != nil }

    /// Adds tonos to a base vowel (any case). Returns nil if not possible.
    public static func withTonos(_ s: Unicode.Scalar) -> Unicode.Scalar? {
        guard let b = byte(s) else { return nil }
        let lowerB = lowerTable[Int(b)]
        guard let t = tonosTable[lowerB] else { return nil }
        return scalar(isUpper(b) ? upperTable[Int(t)] : t)
    }

    /// Adds dialytika to ι / υ (or ί / ύ). Returns nil if not possible.
    public static func withDialytika(_ s: Unicode.Scalar) -> Unicode.Scalar? {
        guard let b = byte(s) else { return nil }
        let lowerB = lowerTable[Int(b)]
        guard let t = dialytikaTable[lowerB] else { return nil }
        return scalar(isUpper(b) ? upperTable[Int(t)] : t)
    }
}
