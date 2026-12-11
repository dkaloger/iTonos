/// Collapses letters that sound the same in Modern Greek, so that words that
/// are commonly confused land on the same "phonetic key":
///
///  * ει, οι, υι, η, υ  ->  ι
///  * αι                ->  ε
///  * ω                 ->  ο
///  * ου, αυ, ευ, ηυ keep their υ (it is not an "i" sound there)
///  * doubled letters collapse (λλ -> λ, σσ -> σ ...)
///
/// Input is a key (lowercase, unaccented, σ for ς).
/// Must stay identical to `phonetic_key` in tools/build_dictionary.py,
/// because the dictionary's phonetic index is sorted with it.
enum Phonetics {
    static func key(_ k: [UInt8]) -> [UInt8] {
        let a = Greek.alpha, e = Greek.epsilon, h = Greek.eta, i = Greek.iota
        let o = Greek.omicron, u = Greek.upsilon, w = Greek.omega
        var out: [UInt8] = []
        out.reserveCapacity(k.count)
        var idx = 0
        let n = k.count
        while idx < n {
            let c = k[idx]
            let next: UInt8 = idx + 1 < n ? k[idx + 1] : 0
            if next == i && (c == e || c == o || c == u) {
                out.append(i); idx += 2; continue
            }
            if c == a && next == i {
                out.append(e); idx += 2; continue
            }
            if next == u && (c == o || c == a || c == e || c == h) {
                out.append(c == h ? i : c); out.append(u); idx += 2; continue
            }
            if c == h || c == u {
                out.append(i)
            } else if c == w {
                out.append(o)
            } else {
                out.append(c)
            }
            idx += 1
        }
        var collapsed: [UInt8] = []
        collapsed.reserveCapacity(out.count)
        for c in out where collapsed.last != c { collapsed.append(c) }
        return collapsed
    }
}
