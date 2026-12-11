#!/usr/bin/env python3
"""Build the compact Greek lexicon used by iTonos.

Inputs
  * A Hunspell Greek word list (el_GR.dic from LibreOffice, ISO-8859-7).
    The Greek .dic is already fully expanded (no affix flags), so every line
    is a complete word form.
  * Optionally a word-frequency list ("word count" per line, UTF-8), e.g.
    FrequencyWords/content/2018/el/el_full.txt by Hermit Dave.
  * Optionally a plain UTF-8 file with extra words (one per line).

Output: Sources/ITonosCore/Resources/el.itonos

File format (all text in ISO-8859-7, one byte per Greek letter):

    b"ITONOS-DICT 1 <count>\n"
    then <count> records, one per word:  <freq byte> <word bytes> b"\n"
    then <count> little-endian UInt32 record numbers, ordered by the
    phonetic key of each word (see phonetic_key), then by record number.

  * freq byte = 0x21 + frequency class (0 = unseen ... 90 = most frequent),
    the class is round(3.5 * log2(count + 1)), capped at 90.
  * Records are sorted by the "key" of the word (lowercase, no tonos,
    no dialytika, final sigma -> sigma), then by frequency (descending),
    then by the word itself. All forms that differ only in accents /
    case are therefore adjacent, which is what the accent engine needs,
    and a plain binary search over the keys finds them.

Usage:
    python3 tools/build_dictionary.py --dic /usr/share/hunspell/el_GR.dic \
        --freq el_full.txt --out Sources/ITonosCore/Resources/el.itonos
"""

import argparse
import math
import re
import sys
import unicodedata

GREEK_WORD = re.compile(r"^[Ά-ώ]+$")
MAX_CLASS = 90


def key_of(word: str) -> str:
    decomposed = unicodedata.normalize("NFD", word.lower())
    stripped = "".join(c for c in decomposed if not unicodedata.combining(c))
    return stripped.replace("ς", "σ")


def phonetic_key(key: str) -> str:
    """Collapse letters that sound the same in Modern Greek.

    Input is a key (see key_of). ει/οι/υι/η/υ -> ι, αι -> ε, ω -> ο,
    while ου, αυ, ευ, ηυ keep their υ; then runs of the same letter collapse
    (λλ -> λ). Must stay identical to Phonetics.swift.
    """
    out = []
    i, n = 0, len(key)
    while i < n:
        c = key[i]
        nxt = key[i + 1] if i + 1 < n else ""
        if nxt == "ι" and c in "εου":
            out.append("ι"); i += 2; continue
        if c == "α" and nxt == "ι":
            out.append("ε"); i += 2; continue
        if nxt == "υ" and c in "οαεη":
            out.append({"η": "ι"}.get(c, c)); out.append("υ"); i += 2; continue
        if c in "ηυ":
            out.append("ι")
        elif c == "ω":
            out.append("ο")
        else:
            out.append(c)
        i += 1
    collapsed = []
    for c in out:
        if not collapsed or collapsed[-1] != c:
            collapsed.append(c)
    return "".join(collapsed)


def freq_class(count: int) -> int:
    if count <= 0:
        return 0
    return min(MAX_CLASS, max(1, round(3.5 * math.log2(count + 1))))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dic", required=True, help="Hunspell el_GR.dic (ISO-8859-7)")
    ap.add_argument("--dic-encoding", default="iso-8859-7")
    ap.add_argument("--freq", help="frequency list: 'word count' per line, UTF-8")
    ap.add_argument("--extra", action="append", default=[], help="extra UTF-8 word lists")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    words = set()
    with open(args.dic, encoding=args.dic_encoding, errors="strict") as f:
        first = True
        for line in f:
            line = line.strip()
            if first:
                first = False
                if line.isdigit():  # hunspell word-count header
                    continue
            word = line.split("/", 1)[0]
            word = unicodedata.normalize("NFC", word)
            if GREEK_WORD.match(word):
                words.add(word)

    for path in args.extra:
        with open(path, encoding="utf-8") as f:
            for line in f:
                word = unicodedata.normalize("NFC", line.strip())
                if word and not word.startswith("#") and GREEK_WORD.match(word):
                    words.add(word)

    counts = {}
    if args.freq:
        with open(args.freq, encoding="utf-8") as f:
            for line in f:
                parts = line.split()
                if len(parts) != 2:
                    continue
                w = unicodedata.normalize("NFC", parts[0].lower())
                counts[w] = counts.get(w, 0) + int(parts[1])

    records = []
    for w in words:
        cls = freq_class(counts.get(w.lower(), 0))
        records.append((key_of(w).encode("iso-8859-7"), -cls, w.encode("iso-8859-7"), cls))
    records.sort()

    phon = sorted(range(len(records)),
                  key=lambda i: (phonetic_key(records[i][0].decode("iso-8859-7")).encode("iso-8859-7"), i))

    with open(args.out, "wb") as out:
        out.write(b"ITONOS-DICT 1 %d\n" % len(records))
        for _, _, wb, cls in records:
            out.write(bytes([0x21 + cls]))
            out.write(wb)
            out.write(b"\n")
        for i in phon:
            out.write(i.to_bytes(4, "little"))

    print(f"wrote {len(records)} words to {args.out}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
