import Foundation
import ITonosCore

/// Words the user taught iTonos, one per line in
/// ~/Library/Application Support/iTonos/dictionary.txt
final class UserDictionary {
    private let lexicon: Lexicon
    private(set) var words: [String] = []

    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("iTonos", isDirectory: true).appendingPathComponent("dictionary.txt")
    }

    init(lexicon: Lexicon) {
        self.lexicon = lexicon
        reload()
    }

    func reload() {
        let text = (try? String(contentsOf: Self.fileURL, encoding: .utf8)) ?? ""
        words = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        lexicon.setUserWords(words)
    }

    func add(_ word: String) {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !w.isEmpty, !words.contains(w) else { return }
        words.append(w)
        lexicon.addUserWord(w)
        save()
    }

    func remove(_ word: String) {
        words.removeAll { $0 == word }
        lexicon.removeUserWord(word)
        save()
    }

    func replaceAll(with text: String) {
        try? write(text)
        reload()
    }

    private func save() { try? write(words.joined(separator: "\n") + "\n") }

    private func write(_ text: String) throws {
        let url = Self.fileURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
