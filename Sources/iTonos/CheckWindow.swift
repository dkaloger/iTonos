import AppKit
import ITonosCore

/// A window that shows a piece of text with every problem underlined:
/// orange = will be auto-fixed (accent / confused letters), red = unknown word.
/// Right-click a word for suggestions. "Fix all" applies every confident fix,
/// "Replace in app" pastes the text back where it came from.
final class CheckWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    private let engine: Engine
    private let settings: Settings
    private let dictionary: UserDictionary
    private let textView: CheckTextView
    private let status = NSTextField(labelWithString: "")
    private var sourceApp: NSRunningApplication?
    private var recheckWork: DispatchWorkItem?

    init(engine: Engine, settings: Settings, dictionary: UserDictionary) {
        self.engine = engine
        self.settings = settings
        self.dictionary = dictionary

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "iTonos — Έλεγχος κειμένου"
        window.isReleasedWhenClosed = false
        window.center()

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 620, height: 360))
        textView = CheckTextView(frame: NSRect(x: 0, y: 0, width: 620, height: 360))
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = NSFont.systemFont(ofSize: 15)
        textView.isContinuousSpellCheckingEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
        scroll.hasVerticalScroller = true

        super.init(window: window)
        window.delegate = self
        textView.delegate = self
        textView.owner = self

        let fixAll = NSButton(title: "Διόρθωση όλων", target: self, action: #selector(fixAll))
        let copy = NSButton(title: "Αντιγραφή", target: self, action: #selector(copyAll))
        let replace = NSButton(title: "Αντικατάσταση στην εφαρμογή", target: self, action: #selector(replaceInApp))
        replace.keyEquivalent = "\r"
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail

        let buttons = NSStackView(views: [status, NSView(), fixAll, copy, replace])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        let stack = NSStackView(views: [scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 10, right: 10)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        buttons.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -18),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -18),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 200),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows the window with `text`, remembering which app it came from.
    func present(text: String, from app: NSRunningApplication?) {
        sourceApp = app
        textView.string = text
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(textView)
        recheck()
    }

    // MARK: - Checking

    func textDidChange(_ notification: Notification) {
        recheckWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.recheck() }
        recheckWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private(set) var issues: [Engine.Issue] = []

    func recheck() {
        guard let lm = textView.layoutManager else { return }
        let text = textView.string
        let full = NSRange(location: 0, length: (text as NSString).length)
        lm.removeTemporaryAttribute(.underlineStyle, forCharacterRange: full)
        lm.removeTemporaryAttribute(.underlineColor, forCharacterRange: full)
        issues = engine.issues(in: text, options: settings.batchOptions)
        var fixable = 0, unknown = 0
        for issue in issues {
            let color: NSColor
            if case .correction = issue.verdict { color = .systemOrange; fixable += 1 } else { color = .systemRed; unknown += 1 }
            let range = NSRange(location: issue.location, length: issue.length)
            lm.addTemporaryAttributes([
                .underlineStyle: NSUnderlineStyle.thick.rawValue | NSUnderlineStyle.patternDot.rawValue,
                .underlineColor: color,
            ], forCharacterRange: range)
        }
        status.stringValue = issues.isEmpty
            ? "✓ Δεν βρέθηκαν λάθη"
            : "\(fixable) διορθώσιμα (πορτοκαλί) · \(unknown) άγνωστες λέξεις (κόκκινο) — δεξί κλικ για προτάσεις"
    }

    func issue(at index: Int) -> Engine.Issue? {
        issues.first { index >= $0.location && index <= $0.location + $0.length }
    }

    func suggestions(for issue: Engine.Issue) -> [String] {
        switch issue.verdict {
        case .correction(let c): return Array(c.alternatives.prefix(8))
        case .misspelled(let s): return Array(s.prefix(8))
        default: return []
        }
    }

    func replace(issue: Engine.Issue, with word: String) {
        let range = NSRange(location: issue.location, length: issue.length)
        if textView.shouldChangeText(in: range, replacementString: word) {
            textView.replaceCharacters(in: range, with: word)
            textView.didChangeText()
        }
        recheck()
    }

    func learn(_ word: String) {
        dictionary.add(word)
        recheck()
    }

    // MARK: - Actions

    @objc private func fixAll() {
        let result = engine.correct(textView.string, options: settings.batchOptions)
        let full = NSRange(location: 0, length: (textView.string as NSString).length)
        if textView.shouldChangeText(in: full, replacementString: result.text) {
            textView.replaceCharacters(in: full, with: result.text)
            textView.didChangeText()
        }
        recheck()
    }

    @objc private func copyAll() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(textView.string, forType: .string)
    }

    @objc private func replaceInApp() {
        let text = textView.string
        window?.orderOut(nil)
        guard let app = sourceApp else { copyAll(); return }
        app.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            SelectionService.paste(text)
        }
    }
}

/// NSTextView with a suggestions context menu.
final class CheckTextView: NSTextView {
    weak var owner: CheckWindowController?

    override func menu(for event: NSEvent) -> NSMenu? {
        let base = super.menu(for: event) ?? NSMenu()
        guard let owner else { return base }
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        guard let issue = owner.issue(at: index) else { return base }

        let menu = NSMenu()
        let suggestions = owner.suggestions(for: issue)
        if suggestions.isEmpty {
            menu.addItem(NSMenuItem(title: "Καμία πρόταση", action: nil, keyEquivalent: ""))
        }
        for s in suggestions {
            let item = NSMenuItem(title: s, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.tag = issue.location
            item.representedObject = s
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let learn = NSMenuItem(title: "Προσθήκη «\(issue.word)» στο λεξικό", action: #selector(learn(_:)), keyEquivalent: "")
        learn.target = self
        learn.representedObject = issue.word
        menu.addItem(learn)
        menu.addItem(.separator())
        for item in base.items { base.removeItem(item); menu.addItem(item) }
        return menu
    }

    @objc private func pick(_ sender: NSMenuItem) {
        guard let word = sender.representedObject as? String,
              let issue = owner?.issues.first(where: { $0.location == sender.tag }) else { return }
        owner?.replace(issue: issue, with: word)
    }

    @objc private func learn(_ sender: NSMenuItem) {
        if let w = sender.representedObject as? String { owner?.learn(w) }
    }
}
