/// Tracks the word currently being typed, from individual keystrokes.
///
/// Handles the Greek dead keys: on the Greek keyboard ";" is the tonos key
/// and Shift-";" the dialytika key; the vowel typed next receives the mark.
public struct WordBuffer: Sendable {
    public enum Accent: Sendable { case tonos, dialytika, both }

    public private(set) var scalars: [Unicode.Scalar] = []
    public var pendingAccent: Accent?
    public let maxLength: Int

    public init(maxLength: Int = 64) { self.maxLength = maxLength }

    public var text: String {
        var v = String.UnicodeScalarView()
        v.append(contentsOf: scalars)
        return String(v)
    }

    public var isEmpty: Bool { scalars.isEmpty }

    public mutating func append(_ scalar: Unicode.Scalar) {
        var s = scalar
        if let accent = pendingAccent {
            switch accent {
            case .tonos: s = Greek.withTonos(s) ?? s
            case .dialytika: s = Greek.withDialytika(s) ?? s
            case .both: s = Greek.withTonos(Greek.withDialytika(s) ?? s) ?? s
            }
            pendingAccent = nil
        }
        if scalars.count >= maxLength { scalars.removeFirst() }
        scalars.append(s)
    }

    public mutating func append(_ string: String) {
        for s in string.unicodeScalars { append(s) }
    }

    public mutating func deleteBackward() {
        if pendingAccent != nil { pendingAccent = nil; return }
        if !scalars.isEmpty { scalars.removeLast() }
    }

    public mutating func reset() {
        scalars.removeAll(keepingCapacity: true)
        pendingAccent = nil
    }

    /// Classifies the text produced by a dead key, if it is one.
    public static func deadAccent(for text: String) -> Accent? {
        switch text {
        case "\u{0384}", "\u{00B4}", "\u{0301}": return .tonos
        case "\u{00A8}", "\u{0308}": return .dialytika
        case "\u{0385}", "\u{1FEE}": return .both
        default: return nil
        }
    }
}
