import AppKit
import ApplicationServices
import ITonosCore

/// Accessibility permission (needed for the keyboard tap and for reading
/// the text around the caret in other apps).
enum Permissions {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Reading text from the focused field of any app via the Accessibility API.
/// Many apps (Electron, some web views, terminals) only partly support it, so
/// every function may return nil and callers must have a fallback.
enum TextAccess {
    private static let systemWide: AXUIElement = {
        let e = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(e, 0.08)
        return e
    }()

    static func focusedElement() -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.08)
        return element
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func isSecureField(_ element: AXUIElement? = focusedElement()) -> Bool {
        guard let element else { return false }
        return (attribute(element, kAXSubroleAttribute) as? String) == (kAXSecureTextFieldSubrole as String)
    }

    static func selectedRange(_ element: AXUIElement) -> CFRange? {
        guard let value = attribute(element, kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range) else { return nil }
        return range
    }

    private static func parameterized(_ element: AXUIElement, _ name: String, range: CFRange) -> CFTypeRef? {
        var r = range
        guard let param = AXValueCreate(.cfRange, &r) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, name as CFString, param, &value) == .success else {
            return nil
        }
        return value
    }

    /// Up to `maxLength` UTF-16 units of text just before the caret.
    static func textBeforeCaret(maxLength: Int = 48) -> String? {
        guard let element = focusedElement(), let sel = selectedRange(element), sel.location >= 0 else { return nil }
        let start = max(0, sel.location - maxLength)
        let range = CFRange(location: start, length: sel.location - start)
        if range.length == 0 { return "" }
        if let s = parameterized(element, kAXStringForRangeParameterizedAttribute, range: range) as? String {
            return s
        }
        if let full = attribute(element, kAXValueAttribute) as? String {
            let ns = full as NSString
            guard range.location + range.length <= ns.length else { return nil }
            return ns.substring(with: NSRange(location: range.location, length: range.length))
        }
        return nil
    }

    /// The Greek word that ends right at the caret, if the app tells us.
    static func wordBeforeCaret() -> String? {
        guard let text = textBeforeCaret() else { return nil }
        var scalars = String.UnicodeScalarView()
        for s in text.unicodeScalars.reversed() {
            if Greek.isLetter(s) || (0x0300...0x036F).contains(s.value) { scalars.insert(s, at: scalars.startIndex) } else { break }
        }
        return String(scalars)
    }

    static func selectedText() -> String? {
        guard let element = focusedElement(),
              let s = attribute(element, kAXSelectedTextAttribute) as? String, !s.isEmpty
        else { return nil }
        return s
    }

    /// Screen rectangle of the caret, in Cocoa coordinates (origin bottom-left).
    static func caretRect() -> CGRect? {
        guard let element = focusedElement(), let sel = selectedRange(element) else { return nil }
        let candidates = [
            CFRange(location: max(0, sel.location - 1), length: sel.location > 0 ? 1 : 0),
            CFRange(location: sel.location, length: 0),
        ]
        for r in candidates {
            guard let value = parameterized(element, kAXBoundsForRangeParameterizedAttribute, range: r),
                  CFGetTypeID(value) == AXValueGetTypeID()
            else { continue }
            var rect = CGRect.zero
            guard AXValueGetValue(value as! AXValue, .cgRect, &rect), rect.width >= 0, rect.height > 0 else { continue }
            if rect.origin == .zero { continue }
            // AX uses top-left origin on the primary screen.
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            return CGRect(x: rect.origin.x, y: primaryHeight - rect.origin.y - rect.height,
                          width: rect.width, height: rect.height)
        }
        return nil
    }
}

/// Saves and restores the general pasteboard around copy / paste tricks.
struct PasteboardSnapshot {
    private var items: [[NSPasteboard.PasteboardType: Data]] = []

    init(_ pb: NSPasteboard = .general) {
        for item in pb.pasteboardItems ?? [] {
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types { if let data = item.data(forType: type) { dict[type] = data } }
            items.append(dict)
        }
    }

    func restore(_ pb: NSPasteboard = .general) {
        pb.clearContents()
        let restored = items.map { dict -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in dict { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pb.writeObjects(restored) }
    }
}
