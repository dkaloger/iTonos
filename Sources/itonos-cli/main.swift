import Foundation
import ITonosCore

// Command-line access to the engine:
//   itonos-cli καλημερα σιμερα        check words
//   echo "κειμενο" | itonos-cli -     correct text from stdin
let engine: Engine
do { engine = try Engine() } catch {
    FileHandle.standardError.write("cannot load dictionary: \(error)\n".data(using: .utf8)!)
    exit(1)
}

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty || args == ["-"] {
    let input = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) ?? ""
    print(engine.correct(input).text, terminator: "")
    for issue in engine.issues(in: engine.correct(input).text) {
        if case .misspelled(let s) = issue.verdict {
            FileHandle.standardError.write("? \(issue.word): \(s.prefix(5).joined(separator: ", "))\n".data(using: .utf8)!)
        }
    }
} else {
    for word in args {
        switch engine.check(word) {
        case .ignored: print("\(word)\t(ignored)")
        case .correct: print("\(word)\t✓")
        case .correction(let c): print("\(word)\t→ \(c.replacement)\t[\(c.kind.rawValue)]\t\(c.alternatives.joined(separator: ", "))")
        case .misspelled(let s): print("\(word)\t✗\t\(s.joined(separator: ", "))")
        }
    }
}
