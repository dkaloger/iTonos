import AppKit
import ITonosCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var engine: Engine!
    private var dictionary: UserDictionary!
    private var monitor: TypingMonitor!
    private let bubble = BubbleController()
    private let settings = Settings.shared
    private var settingsWindow: SettingsWindowController?
    private var checkWindow: CheckWindowController?
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            engine = try Engine()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Δεν βρέθηκε το λεξικό του iTonos"
            alert.informativeText = "\(error)"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        dictionary = UserDictionary(lexicon: engine.lexicon)

        monitor = TypingMonitor(engine: engine, settings: settings, dictionary: dictionary)
        monitor.showBubble = { [weak self] content in self?.popup(content) }
        monitor.hideBubble = { [weak self] in self?.bubble.hide() }
        monitor.isOwnUI = { [weak self] point in self?.bubble.contains(cgPoint: point) ?? false }
        monitor.onHotkey = { [weak self] hotkey in self?.handle(hotkey) }
        bubble.onChoose = { [weak self] index in self?.monitor.choose(index) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "ά"
        statusItem.button?.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        statusItem.button?.toolTip = "iTonos — Ελληνικός ορθογράφος"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        startMonitoring(prompt: true)
    }

    /// Shows the bubble only if popups are turned on.
    private func popup(_ content: BubbleContent, beepIfHidden: Bool = false) {
        if settings.showPopups {
            bubble.show(content)
        } else if beepIfHidden {
            NSSound.beep()
        }
    }

    // MARK: - Permission & tap

    private func startMonitoring(prompt: Bool) {
        if Permissions.isTrusted && monitor.start() {
            permissionTimer?.invalidate()
            permissionTimer = nil
            updateIcon()
            return
        }
        if prompt { Permissions.requestTrust() }
        updateIcon()
        // macOS does not notify us when permission is granted; poll.
        if permissionTimer == nil {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                self?.startMonitoring(prompt: false)
            }
        }
    }

    private func updateIcon() {
        let active = monitor.isRunning && settings.enabled
        statusItem.button?.alphaValue = active ? 1 : 0.4
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !monitor.isRunning {
            menu.addItem(item("⚠︎ Χρειάζεται άδεια Προσβασιμότητας…", #selector(openPermissions)))
            menu.addItem(.separator())
        }
        menu.addItem(item("Ενεργό", #selector(toggleEnabled), state: settings.enabled))
        menu.addItem(.separator())
        menu.addItem(item("Αυτόματοι τόνοι", #selector(toggleAccent), state: settings.autoAccent))
        menu.addItem(item("Ομόηχα γράμματα (ο/ω, ι/η/υ/ει/οι, ε/αι)", #selector(toggleSound), state: settings.autoSoundAlike))
        menu.addItem(item("Διόρθωση ορθογραφικών λαθών", #selector(toggleTypos), state: settings.autoTypos))
        menu.addItem(item("Αναδυόμενο παράθυρο (popup)", #selector(togglePopups), state: settings.showPopups))
        menu.addItem(.separator())
        menu.addItem(item("Διόρθωση επιλογής  (⌃⌥T)", #selector(fixSelection)))
        menu.addItem(item("Έλεγχος επιλογής…  (⌃⌥C)", #selector(checkSelection)))
        if let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
           id != Bundle.main.bundleIdentifier {
            let excluded = settings.excludedApps.contains(id)
            let title = excluded ? "Ενεργό στο «\(app.localizedName ?? id)»" : "Όχι στο «\(app.localizedName ?? id)»"
            let mi = item(title, #selector(toggleExclusion(_:)))
            mi.representedObject = id
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        menu.addItem(item("Ρυθμίσεις…", #selector(openSettings), key: ","))
        menu.addItem(item("Σχετικά με το iTonos", #selector(about)))
        menu.addItem(item("Έξοδος", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, state: Bool? = nil, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        if let state { mi.state = state ? .on : .off }
        return mi
    }

    @objc private func openPermissions() { Permissions.requestTrust(); Permissions.openAccessibilitySettings() }
    @objc private func toggleEnabled() { settings.enabled.toggle(); monitor.reset(); updateIcon() }
    @objc private func toggleAccent() { settings.autoAccent.toggle() }
    @objc private func toggleSound() { settings.autoSoundAlike.toggle() }
    @objc private func toggleTypos() { settings.autoTypos.toggle() }
    @objc private func togglePopups() { settings.showPopups.toggle(); if !settings.showPopups { bubble.hide() } }
    @objc private func fixSelection() { handle(.fixSelection) }
    @objc private func checkSelection() { handle(.checkSelection) }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func toggleExclusion(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        if settings.excludedApps.contains(id) { settings.excludedApps.removeAll { $0 == id } } else { settings.excludedApps.append(id) }
    }

    @objc private func openSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(settings: settings, dictionary: dictionary) }
        settingsWindow?.present()
    }

    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string:
                "Ελεύθερο λογισμικό ανοιχτού κώδικα (MIT).\n" +
                "Λεξικό: LibreOffice el_GR (MPL/GPL/LGPL). Συχνότητες: FrequencyWords (CC BY-SA 4.0)."),
        ])
    }

    // MARK: - Selection commands

    private func handle(_ hotkey: Hotkey) {
        switch hotkey {
        case .fixSelection:
            SelectionService.grab { [weak self] text in
                guard let self else { return }
                guard let text else {
                    self.popup(BubbleContent(style: .info, title: "Επιλέξτε πρώτα κείμενο"), beepIfHidden: true)
                    return
                }
                let result = self.engine.correct(text, options: self.settings.batchOptions)
                let unknown = self.engine.issues(in: result.text, options: self.settings.batchOptions).count
                if result.changes.isEmpty {
                    let title = unknown == 0 ? "✓ Καμία αλλαγή" : "Καμία αυτόματη αλλαγή · \(unknown) άγνωστες λέξεις (⌃⌥C)"
                    self.popup(BubbleContent(style: unknown == 0 ? .info : .misspelled, title: title))
                    return
                }
                SelectionService.paste(result.text)
                var title = "Διορθώθηκαν \(result.changes.count) λέξεις"
                if unknown > 0 { title += " · \(unknown) άγνωστες (⌃⌥C)" }
                self.popup(BubbleContent(style: .corrected, title: title))
            }
        case .checkSelection:
            let app = NSWorkspace.shared.frontmostApplication
            SelectionService.grab { [weak self] text in
                guard let self else { return }
                if self.checkWindow == nil {
                    self.checkWindow = CheckWindowController(engine: self.engine, settings: self.settings,
                                                             dictionary: self.dictionary)
                }
                let fromOtherApp = app?.bundleIdentifier != Bundle.main.bundleIdentifier ? app : nil
                self.checkWindow?.present(text: text ?? "", from: text == nil ? nil : fromOtherApp)
            }
        default:
            break
        }
    }
}
