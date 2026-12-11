#!/usr/bin/env python3
"""Reference implementation of the iTonos engine (mirror of ITonosCore).

Handy for tuning rules on Linux and for quick checks from a terminal:

    python3 tools/itonos_ref.py καλημερα ειπα κανο
    echo "τι κανεις σημερα" | python3 tools/itonos_ref.py -

Keep the decision logic in sync with Sources/ITonosCore/Engine.swift.
"""

import os
import sys
import unicodedata

sys.path.insert(0, os.path.dirname(__file__))
from build_dictionary import key_of, phonetic_key  # noqa: E402

DEFAULT_DICT = os.path.join(os.path.dirname(__file__), "..", "Sources", "ITonosCore", "Resources", "el.itonos")

ACCENT_DOMINANCE = 10     # classes (~7x) the top accent variant must lead by
PHONETIC_PENALTY = 20     # classes (~50x) a sound-alike fix must beat an accent-only fix by
PHONETIC_DOMINANCE = 8    # classes a sound-alike fix must lead the runner-up by


class Lexicon:
    def __init__(self, path=DEFAULT_DICT):
        data = open(path, "rb").read()
        nl = data.index(b"\n")
        count = int(data[:nl].split()[2])
        pos = nl + 1
        self.words, self.freq, self.keys = [], [], []
        for _ in range(count):
            end = data.index(b"\n", pos)
            w = data[pos + 1:end].decode("iso-8859-7")
            self.freq.append(data[pos] - 0x21)
            self.words.append(w)
            self.keys.append(key_of(w))
            pos = end + 1
        self.phon = [int.from_bytes(data[pos + 4 * i:pos + 4 * i + 4], "little") for i in range(count)]
        self.phon_keys = [phonetic_key(self.keys[i]) for i in self.phon]

    @staticmethod
    def _range(arr, k, keyf=lambda x: x):
        import bisect
        lo = bisect.bisect_left(arr, k)
        hi = bisect.bisect_right(arr, k)
        return lo, hi

    def group(self, key):
        lo, hi = self._range(self.keys, key)
        return [(self.words[i], self.freq[i]) for i in range(lo, hi)]

    def sound_alikes(self, pkey):
        lo, hi = self._range(self.phon_keys, pkey)
        return [(self.words[self.phon[i]], self.freq[self.phon[i]]) for i in range(lo, hi)]


def is_greek_word(w):
    return all("Ά" <= c <= "ώ" for c in w) and len(w) > 0


def has_accent(w):
    return any(unicodedata.combining(c) for c in unicodedata.normalize("NFD", w))


def is_all_caps(w):
    letters = [c for c in w if c.isalpha()]
    return len(letters) > 1 and all(c.isupper() for c in letters)


def match_case(template, word):
    """Mirror of Greek.applyCase."""
    out = word.lower()
    if len(template) == len(word):
        return "".join(o.upper() if t.isupper() else o for t, o in zip(template, out))
    if template[:1].isupper():
        return out.upper() if is_all_caps(template) else out[:1].upper() + out[1:]
    return out


def dedupe(entries):
    seen, out = set(), []
    for w, f in entries:
        if w.lower() not in seen:
            seen.add(w.lower()); out.append((w, f))
    return out


def decide(lex, word, fix_accents=True, fix_sound=True, pick_common=True):
    """Mirror of Engine.check. Returns (verdict, replacement, alternatives).

    verdict: 'ignored' | 'correct' | 'missingAccent' | 'wrongAccent' | 'soundAlike' | 'misspelled'
    """
    if not is_greek_word(word) or len(word) < 2 or is_all_caps(word):
        return "ignored", None, []
    lower = word.lower()
    if len(lower) > 1 and lower.endswith("σ"):
        lower = lower[:-1] + "ς"
    k = key_of(lower)
    group = dedupe(lex.group(k))
    if any(w.lower() == lower for w, _ in group):
        return "correct", None, []
    nfd = unicodedata.normalize("NFD", lower)
    if nfd.count("\u0301") == 2:
        i = nfd.rindex("\u0301")
        w2 = unicodedata.normalize("NFC", nfd[:i] + nfd[i + 1:])
        if any(w.lower() == w2 for w, _ in lex.group(key_of(w2))):
            return "correct", None, []
    sound = dedupe(sorted([(w, f) for w, f in lex.sound_alikes(phonetic_key(k)) if key_of(w) != k], key=lambda x: -x[1]))
    best = group[0] if group else None
    alts = [match_case(word, w) for w, _ in group] + [match_case(word, w) for w, _ in sound]
    if sound and sound[0][1] > 0 and (best is None or sound[0][1] >= best[1] + PHONETIC_PENALTY):
        s0k = key_of(sound[0][0])
        runner = next((f for w, f in sound if key_of(w) != s0k), -99)
        if best is not None:
            runner = max(runner, best[1])
        if sound[0][1] - runner >= PHONETIC_DOMINANCE:
            return ("soundAlike" if fix_sound else "misspelled"), match_case(word, sound[0][0]), alts
    if best is not None:
        kind = "wrongAccent" if has_accent(lower) else "missingAccent"
        unamb = len(group) == 1 or best[1] - group[1][1] >= ACCENT_DOMINANCE
        if fix_accents and (unamb or (kind == "missingAccent" and pick_common)):
            return kind, match_case(word, best[0]), alts
        return "misspelled", None, alts
    return "misspelled", None, alts


def main():
    lex = Lexicon()
    args = sys.argv[1:]
    if args == ["-"]:
        args = sys.stdin.read().split()
    for w in args:
        print(w, *decide(lex, w))


if __name__ == "__main__":
    main()
