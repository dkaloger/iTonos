import AppKit
import Carbon.HIToolbox
import ITonosCore

/// Global hotkeys (all ⌃⌥ + key).
enum Hotkey: Equatable {
    case cycle            // ⌃⌥A: next alternative for the last word
    case choose(Int)      // ⌃⌥1…5: pick a suggestion for the last word
    case addToDictionary  // ⌃⌥D: learn the last word (and undo its correction)
    case fixSelection     // ⌃⌥T: accent / correct the selected text
    case checkSelection   // ⌃⌥C: open the check window with the selection

    static func from(keyCode: Int) -> Hotkey? {
        switch keyCode {
        case kVK_ANSI_A: return .cycle
        case kVK_ANSI_1: return .choose(0)
        case kVK_ANSI_2: return .choose(1)
        case kVK_ANSI_3: return .choose(2)
        case kVK_ANSI_4: return .choose(3)
        case kVK_ANSI_5: return .choose(4)
        case kVK_ANSI_D: return .addToDictionary
        case kVK_ANSI_T: return .fixSelection
        case kVK_ANSI_C: return .checkSelection
        default: return nil
        }
    }
}

/// What the suggestion bubble shows.
struct BubbleContent: Equatable {
    enum Style { case corrected, misspelled, info }
    var style: Style
    var title: String
    var options: [String] = []
    var current: Int? = nil
}

/// The last word that was finished, which hotkeys and Delete can still change.
private struct RecentWord {
    var original: String        // what the user typed
    var current: String         // what is on screen now
    var boundary: String        // the separator typed after it ("" if not undoable)
    var options: [String]       // alternatives, best first
    var index: Int              // index of `current` in options, or -1
    var wasCorrected: Bool
}

/// Watches keystrokes system-wide with a CGEventTap, keeps the current word,
/// and fixes it when a separator (space, punctuation, Return) is typed.
///
/// This works in every app, whether or not it uses the macOS spell checker,
/// because it only needs keyboard events. When the app supports the
/// Accessibility API, the text before the caret is read too, to make sure the
/// word we are about to replace is really there.
final class TypingMonitor {
    private let engine: Engine
    private let settings: Settings
    private let dictionary: UserDictionary
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private var buffer = WordBuffer()
    private var recent: RecentWord?
    private var skipNextCorrectionOf: String?

    var showBubble: (BubbleContent) -> Void = { _ in }
    var hideBubble: () -> Void = {}
    var onHotkey: (Hotkey) -> Void = { _ in }
    /// Clicks on our own bubble must not reset the word.
    var isOwnUI: (CGPoint) -> Bool = { _ in false }

    init(engine: Engine, settings: Settings, dictionary: UserDictionary) {
        self.engine = engine
        self.settings = settings
        self.dictionary = dictionary
    }

    var isRunning: Bool { tap != nil }

    /// Returns false when macOS refuses the tap (no Accessibility permission).
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<TypingMonitor>.fromOpaque(refcon).takeUnretainedValue()
            return monitor.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        self.tap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        reset()
    }

    func reset() {
        buffer.reset()
        recent = nil
    }

    // MARK: - Event handling

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if isOwnUI(event.location) { return pass }
            // The caret probably moved: forget the word.
            reset()
            return pass
        case .keyDown:
            break
        default:
            return pass
        }

        if event.getIntegerValueField(.eventSourceUserData) == KeySender.marker { return pass }
        guard settings.enabled, !isFrontmostAppExcluded() else { reset(); return pass }

        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        if flags.contains(.maskControl), flags.contains(.maskAlternate), !flags.contains(.maskCommand),
           let hotkey = Hotkey.from(keyCode: keyCode) {
            DispatchQueue.main.async { self.perform(hotkey) }
            return nil
        }
        if flags.contains(.maskCommand) || flags.contains(.maskControl) {
            reset()
            return pass
        }

        switch keyCode {
        case kVK_Delete:
            if revertLastCorrection() { return nil }
            buffer.deleteBackward()
            recent = nil
            hideBubble()
            return pass
        case kVK_Escape:
            reset(); hideBubble()
            return pass
        case kVK_ForwardDelete, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
             kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown:
            reset()
            return pass
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab:
            return finishWord(boundaryEvent: event, boundaryText: nil) ? nil : pass
        default:
            break
        }

        let text = unicodeString(of: event)
        if let accent = WordBuffer.deadAccent(for: text) {
            buffer.pendingAccent = accent
            return pass
        }
        if text.isEmpty {
            // Dead key without output: on the Greek layout ";" is the tonos key.
            if keyCode == kVK_ANSI_Semicolon {
                buffer.pendingAccent = flags.contains(.maskShift) ? .dialytika : .tonos
            }
            return pass
        }

        if text.unicodeScalars.allSatisfy({ $0.properties.isAlphabetic || (0x0300...0x036F).contains($0.value) }) {
            recent = nil
            buffer.append(text)
            return pass
        }
        return finishWord(boundaryEvent: event, boundaryText: text) ? nil : pass
    }

    private func unicodeString(of event: CGEvent) -> String {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &length, unicodeString: &chars)
        return String(utf16CodeUnits: chars, count: length)
    }

    private func isFrontmostAppExcluded() -> Bool {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return id == Bundle.main.bundleIdentifier || settings.excludedApps.contains(id)
    }

    // MARK: - Finishing a word

    /// Called when a separator is typed. Returns true if the separator event
    /// was swallowed (because we re-post it after fixing the word).
    private func finishWord(boundaryEvent: CGEvent, boundaryText: String?) -> Bool {
        var typed = buffer.text
        buffer.reset()
        recent = nil
        guard typed.unicodeScalars.count >= 2, Greek.isGreekWord(typed) else { hideBubble(); return false }

        if let skip = skipNextCorrectionOf {
            skipNextCorrectionOf = nil
            if skip == typed { return false }
        }

        var verdict = engine.check(typed, options: settings.typingOptions)
        switch verdict {
        case .correct, .ignored:
            hideBubble()
            return false
        default:
            break
        }

        // Make sure the screen agrees with our keystroke buffer.
        // (The app may lag behind fast typing, so a prefix of the word is fine.)
        if let raw = TextAccess.wordBeforeCaret(), !raw.isEmpty {
            let onScreen = raw.precomposedStringWithCanonicalMapping
            if Greek.sameLetters(onScreen, typed) {
                if onScreen != typed {
                    typed = onScreen   // e.g. accents typed with a dead key we did not see
                    verdict = engine.check(typed, options: settings.typingOptions)
                }
            } else if !Greek.lettersStart(typed, with: onScreen) {
                hideBubble()
                return false
            }
        }
        if TextAccess.isSecureField() { return false }

        // Only printable separators can be safely deleted again later.
        let undoableBoundary = boundaryText ?? ""

        switch verdict {
        case .correction(let c):
            KeySender.replace(count: typed.count, with: c.replacement)
            if let copy = boundaryEvent.copy() { KeySender.post(copy) }
            let options = uniqued(c.alternatives + [typed])
            recent = RecentWord(original: typed, current: c.replacement, boundary: undoableBoundary,
                                options: options, index: options.firstIndex(of: c.replacement) ?? -1,
                                wasCorrected: true)
            if settings.showCorrections || options.count > 2 {
                showBubble(BubbleContent(style: .corrected, title: "\(typed) → \(c.replacement)",
                                         options: options, current: recent?.index))
            }
            return true

        case .misspelled(let suggestions):
            recent = RecentWord(original: typed, current: typed, boundary: undoableBoundary,
                                options: suggestions, index: -1, wasCorrected: false)
            if settings.soundOnError { NSSound.beep() }
            if settings.showSuggestions {
                showBubble(BubbleContent(style: .misspelled,
                                         title: suggestions.isEmpty ? "«\(typed)»: άγνωστη λέξη" : "«\(typed)»;",
                                         options: Array(suggestions.prefix(5))))
            }
            return false

        case .correct, .ignored:
            return false
        }
    }

    private func uniqued(_ a: [String]) -> [String] {
        var seen = Set<String>()
        return a.filter { seen.insert($0).inserted }
    }

    // MARK: - Changing the last word

    /// Delete right after an automatic correction brings back what was typed.
    private func revertLastCorrection() -> Bool {
        guard settings.revertOnBackspace, let r = recent, r.wasCorrected, !r.boundary.isEmpty,
              r.current != r.original else { return false }
        KeySender.replace(count: r.current.count + r.boundary.count, with: r.original)
        skipNextCorrectionOf = r.original
        recent = nil
        buffer.reset()
        buffer.append(r.original)
        showBubble(BubbleContent(style: .info, title: "Αναίρεση: \(r.original)"))
        return true
    }

    /// Replaces the last word with `newWord`, keeping the separator after it.
    private func replaceRecent(with newWord: String, index: Int) {
        guard var r = recent, !r.boundary.isEmpty else { NSSound.beep(); return }
        KeySender.replace(count: r.current.count + r.boundary.count, with: newWord + r.boundary)
        r.current = newWord
        r.index = index
        r.wasCorrected = newWord != r.original
        recent = r
        showBubble(BubbleContent(style: .corrected, title: "\(r.original) → \(newWord)",
                                 options: r.options, current: index))
    }

    /// A suggestion in the bubble was clicked.
    func choose(_ index: Int) { perform(.choose(index)) }

    private func perform(_ hotkey: Hotkey) {
        switch hotkey {
        case .cycle:
            guard let r = recent, !r.options.isEmpty else { NSSound.beep(); return }
            let next = (r.index + 1) % r.options.count
            replaceRecent(with: r.options[next], index: next)
        case .choose(let i):
            guard let r = recent, i < r.options.count else { NSSound.beep(); return }
            replaceRecent(with: r.options[i], index: i)
        case .addToDictionary:
            guard let r = recent else { NSSound.beep(); return }
            dictionary.add(r.original)
            if r.current != r.original, !r.boundary.isEmpty {
                replaceRecent(with: r.original, index: r.options.firstIndex(of: r.original) ?? -1)
            }
            showBubble(BubbleContent(style: .info, title: "Προστέθηκε: \(r.original)"))
        case .fixSelection, .checkSelection:
            reset()
            onHotkey(hotkey)
        }
    }
}
