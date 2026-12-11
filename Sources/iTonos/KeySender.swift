import AppKit
import Carbon.HIToolbox

/// Posts synthetic keyboard events. Every event carries `marker` so our own
/// keyboard tap ignores it.
enum KeySender {
    static let marker: Int64 = 0x69546F6E6F73   // "iTonos"
    private static let source = CGEventSource(stateID: .privateState)

    static func post(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        event.post(tap: .cghidEventTap)
    }

    static func key(_ code: Int, flags: CGEventFlags = []) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down) else { continue }
            e.flags = flags
            post(e)
        }
    }

    static func backspace(_ count: Int) {
        for _ in 0..<max(0, count) { key(kVK_Delete) }
    }

    /// Types any text, independent of the keyboard layout.
    static func type(_ text: String) {
        let units = Array(text.utf16)
        var i = 0
        while i < units.count {
            // Do not split a surrogate pair; some apps accept ≤ 20 units per event.
            var end = min(i + 16, units.count)
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
            let chunk = Array(units[i..<end])
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                e.flags = []
                chunk.withUnsafeBufferPointer { e.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: $0.baseAddress) }
                post(e)
            }
            i = end
        }
    }

    /// Deletes `count` characters before the caret and types `text`.
    static func replace(count: Int, with text: String) {
        backspace(count)
        type(text)
    }

    static func copy() { key(kVK_ANSI_C, flags: .maskCommand) }
    static func paste() { key(kVK_ANSI_V, flags: .maskCommand) }

    /// Calls `then` once ⌃ ⌥ ⌘ ⇧ are released (or after ~1 s), so synthetic
    /// shortcuts are not mixed with the keys of the user's hotkey.
    static func whenModifiersReleased(_ then: @escaping () -> Void, attempts: Int = 50) {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let held: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
        if flags.intersection(held).isEmpty || attempts <= 0 {
            then()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                whenModifiersReleased(then, attempts: attempts - 1)
            }
        }
    }
}
