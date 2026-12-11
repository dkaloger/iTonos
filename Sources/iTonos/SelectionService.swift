import AppKit

/// Reads and replaces the selected text in the frontmost app.
///
/// Reading tries the Accessibility API first and falls back to a synthetic
/// ⌘C. Writing always uses ⌘V, which every app understands. The clipboard is
/// restored afterwards.
enum SelectionService {
    static func grab(_ completion: @escaping (String?) -> Void) {
        KeySender.whenModifiersReleased {
            if let text = TextAccess.selectedText() {
                completion(text)
                return
            }
            let pb = NSPasteboard.general
            let snapshot = PasteboardSnapshot(pb)
            let before = pb.changeCount
            KeySender.copy()
            waitForChange(of: pb, from: before, attempts: 25) { changed in
                guard changed else { completion(nil); return }
                let text = pb.string(forType: .string)
                snapshot.restore(pb)
                completion(text?.isEmpty == false ? text : nil)
            }
        }
    }

    static func paste(_ text: String) {
        KeySender.whenModifiersReleased {
            let pb = NSPasteboard.general
            let snapshot = PasteboardSnapshot(pb)
            pb.clearContents()
            pb.setString(text, forType: .string)
            KeySender.paste()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { snapshot.restore(pb) }
        }
    }

    private static func waitForChange(of pb: NSPasteboard, from count: Int, attempts: Int,
                                      _ done: @escaping (Bool) -> Void) {
        if pb.changeCount != count { done(true); return }
        if attempts <= 0 { done(false); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            waitForChange(of: pb, from: count, attempts: attempts - 1, done)
        }
    }
}
