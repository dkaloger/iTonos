# iTonos — Ελληνικός ορθογράφος & τονιστής για macOS

**iTonos** is a free, open-source Greek spellchecker and auto-accenter for macOS. It
works **system-wide, in every app**: Messages, Chrome, Slack, Discord, VS Code,
Word, Electron apps, even apps that ignore the macOS spellchecker.

It lives in the menu bar (ά) and fixes Greek words as you type, the moment you
press space or punctuation:

| You type | iTonos writes | What was wrong |
|---|---|---|
| `καλημερα` | **καλημέρα** | missing tonos |
| `προιον` | **προϊόν** | missing dialytika |
| `ποιό`, `γιά` | **ποιο**, **για** | tonos that shouldn't be there |
| `σιμερα` | **σήμερα** | ι ↔ η |
| `διορθωσης` | **διόρθωσης** (not διορθώσεις) | tonos always wins over letter swaps |
| `παρακαλο`, `θελο` | **παρακαλώ**, **θέλω** | ο ↔ ω |
| `δουλια`, `ηχα` | **δουλειά**, **είχα** | ι ↔ ει, η ↔ ει |
| `σκεφτομε` | **σκέφτομαι** | ε ↔ αι |
| `μαθιτης`, `κοριτσει` | **μαθητής**, **κορίτσι** | ι ↔ η, ει ↔ ι |
| `Ελαδα` | **Ελλάδα** | λ ↔ λλ |
| `ευχαρστώ` | *(suggests)* ευχαριστώ | ordinary typo |

Words it doesn't know are left unchanged; an optional popup (off by default)
can show suggestions for them. Correct words, ALL-CAPS words (Greek capitals take no accent), Latin
text and words glued to digits are left alone.

## Features

- **Auto-accent:** adds a missing tonos/dialytika and fixes one that's misplaced.
- **Sound-alike letters:** fixes ο/ω, ι/η/υ/ει/οι/υι, ε/αι and double
  consonants, but only when the letters you typed can't become a real word
  just by adding a tonos. **The tonos always has priority:** `διορθωσης` →
  **διόρθωσης** (not διορθώσεις), `καλει` → **καλεί** (not καλή). The
  letter-swapped words stay one **⌃⌥A** away. Even then, a swap only happens
  when one word is clearly the most likely.
- **Ambiguous words** (`αλλα` → αλλά/άλλα, `ποτε` → ποτέ/πότε): uses the more
  common form and shows the other one. Press **⌃⌥A** to switch.
- **Undo:** press **Delete** right after an automatic correction to get back
  exactly what you typed.
- **Suggestions popup** for unknown words (**off by default**; turn it on
  from the menu or Settings). Even with the popup off, **⌃⌥1…5** picks
  suggestion 1–5 for the last word.
- **Fix selection (⌃⌥T):** select any text in any app and every word gets
  accented and corrected at once. Handy for text you typed without accents or
  pasted from somewhere.
- **Check window (⌃⌥C):** opens the selection in a small editor. Problem words
  are underlined (orange = auto-fixable, red = unknown); right-click for
  suggestions, then **Replace in app** pastes the text back.
- **Personal dictionary:** **⌃⌥D** learns the last word (and undoes its
  correction). You can also edit the list in Settings.
- **Per-app exclusions:** password managers are excluded by default. Add any
  app from the menu or from Settings.
- Fully offline. No network access, no telemetry.

## Install

1. Download `iTonos-x.y.z.zip` from the
   [Releases](https://github.com/dkaloger/iTonos/releases) page, or from the
   latest **Build** run under the Actions tab, unzip it and move `iTonos.app`
   to `/Applications`.
2. The app is not notarized by Apple, so the first time, **right-click →
   Open**. Or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/iTonos.app
   ```
3. Grant permission when asked: **System Settings → Privacy & Security →
   Accessibility → iTonos ✓**. iTonos needs it to see keystrokes and to
   replace words. It never stores or sends what you type.
4. Look for **ά** in the menu bar. Optional: Settings → *Launch at login*.

> If you rebuild the app yourself, macOS may "forget" the permission because
> the signature changed. Remove iTonos from the Accessibility list and add it
> again.

## Shortcuts

| Keys | Action |
|---|---|
| ⌃⌥A | Cycle the last word through its alternatives (αλλά ↔ άλλα ↔ what you typed) |
| ⌃⌥1 … ⌃⌥5 | Pick a suggestion from the bubble |
| Delete | Right after an auto-correction: restore the original word |
| ⌃⌥D | Add the last word to your dictionary |
| ⌃⌥T | Accent / correct the selected text in any app |
| ⌃⌥C | Open the selected text in the check window |

## How it works

```
keystrokes ──► CGEventTap ──► current word buffer ──► Engine ──► verdict
                     ▲             (handles the ; tonos           │
                     │              dead key)                     ▼
            synthetic Delete + typing  ◄──── correction?   bubble with suggestions
```

- **Works in every app:** iTonos doesn't depend on each app's spellchecker. A
  system-wide keyboard tap sees what you type, and corrections are applied by
  sending Delete keystrokes and then typing the corrected word. Where the app
  supports the Accessibility API, iTonos first reads the text before the caret
  to make sure the word on screen matches what it is about to replace. If they
  differ, it does nothing.
- **Dictionary:** about 829,000 Greek word forms from the LibreOffice/Hunspell
  `el_GR` dictionary, ranked by frequency from the OpenSubtitles-based
  FrequencyWords list. Each letter takes one byte (ISO-8859-7), and two sorted
  indexes make every lookup a binary search:
  1. by **key**: lowercase with accents removed, so all accentuations of a
     word sit side by side;
  2. by **phonetic key**: ει/οι/υι/η/υ→ι, αι→ε, ω→ο, doubled letters
     collapsed, so words that *sound* the same sit side by side.
- **Decision rules** (see `Sources/ITonosCore/Engine.swift`):
  - If the word exists exactly, it's correct.
  - If only the accents differ, take the most common accentuation. This
    always wins over changing letters.
  - Only if no word has these letters: if one word that sounds the same is
    clearly the most common (≥ ~5× over any other sound-alike), use it.
  - Otherwise, offer edit-distance suggestions.

  On real subtitle text, unaccented words get the right accent about 97% of
  the time. Nearly all misses are truly ambiguous pairs (ποτέ/πότε,
  κάνεις/κανείς), which ⌃⌥A resolves.

## Build from source

Requirements: macOS 13+, Xcode 15+ (or the Swift 5.9+ toolchain).

```bash
swift build
```

```bash
swift test
```

```bash
swift run itonos-cli καλημερα σιμερα ευχαρστώ
```

```bash
echo "τι κανεις σιμερα;" | swift run itonos-cli -
```

```bash
scripts/build-app.sh
```

The last command produces `build/iTonos.app` (universal) and a zip. Then
`open build/iTonos.app`.

### Rebuilding the dictionary

`Sources/ITonosCore/Resources/el.itonos` is generated by
`tools/build_dictionary.py`:

```bash
python3 tools/build_dictionary.py \
  --dic /path/to/el_GR.dic \
  --freq /path/to/FrequencyWords/content/2018/el/el_full.txt \
  --out Sources/ITonosCore/Resources/el.itonos
```

The input files come from the LibreOffice `dictionaries/el_GR` (also packaged
as `hunspell-el`) and [FrequencyWords](https://github.com/hermitdave/FrequencyWords).
`tools/itonos_ref.py` is a Python mirror of the accent/sound-alike rules, for
experimenting with the thresholds on Linux.

## Project layout

```
Sources/ITonosCore/   engine: dictionary, accent & sound-alike rules, suggestions (no AppKit)
Sources/iTonos/       the menu bar app: keyboard tap, bubble, check window, settings
Sources/itonos-cli/   command-line front end to the engine
Tests/                unit tests for the engine
tools/                dictionary builder + Python reference implementation
scripts/build-app.sh  builds and signs iTonos.app
```

## Limitations / ideas

- Fixes are word-by-word with no sentence context, so truly ambiguous words
  (ποτέ/πότε) use the more common form. A bigram model could do better.
- Rarely, the keyboard tap can't see what you type: secure fields, some remote
  desktops, games. Also, if you click to move the caret mid-word, the buffer
  resets and that word is skipped.
- Greeklish → Greek conversion, polytonic Greek and grammar checks are not
  implemented (yet). Contributions welcome!

## License

Code: [MIT](LICENSE). Data has its own licenses, see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md): the dictionary is from
LibreOffice el_GR (MPL 1.1 / GPL 2 / LGPL 2.1) and the frequency ranks come
from FrequencyWords (CC BY-SA 4.0).
