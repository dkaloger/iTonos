import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings
    let dictionary: UserDictionary
    @State private var dictionaryText = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var newExclusion = ""

    var body: some View {
        TabView {
            Form {
                Section("Αυτόματα, καθώς γράφετε") {
                    Toggle("Τόνοι: προσθήκη τόνου που λείπει / διόρθωση λάθος τόνου (καλημερα → καλημέρα)", isOn: $settings.autoAccent)
                    Toggle("Ομόηχα γράμματα: ο/ω, ι/η/υ/ει/οι, ε/αι, διπλά σύμφωνα (σιμερα → σήμερα)", isOn: $settings.autoSoundAlike)
                    Toggle("Ορθογραφικά λάθη ενός γράμματος, όταν υπάρχει μία σαφής πρόταση", isOn: $settings.autoTypos)
                    Toggle("Όταν υπάρχουν δύο σωστοί τονισμοί (αλλά/άλλα), επιλογή του πιο συχνού", isOn: $settings.pickMostCommon)
                }
                Section("Εμφάνιση") {
                    Toggle("Αναδυόμενο παράθυρο (popup) δίπλα στον κέρσορα", isOn: $settings.showPopups)
                    Group {
                        Toggle("…με προτάσεις για άγνωστες λέξεις", isOn: $settings.showSuggestions)
                        Toggle("…όταν διορθώνεται μια λέξη", isOn: $settings.showCorrections)
                    }
                    .disabled(!settings.showPopups)
                    Toggle("Το Delete αμέσως μετά από διόρθωση την αναιρεί", isOn: $settings.revertOnBackspace)
                    Toggle("Ήχος για άγνωστες λέξεις", isOn: $settings.soundOnError)
                }
                Section("Γενικά") {
                    Toggle("Εκκίνηση κατά τη σύνδεση", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { on in
                            do {
                                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            } catch {
                                launchAtLogin = SMAppService.mainApp.status == .enabled
                            }
                        }
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Γενικά", systemImage: "gearshape") }

            VStack(alignment: .leading) {
                Text("Λέξεις που το iTonos θα θεωρεί σωστές (μία ανά γραμμή):").font(.callout)
                TextEditor(text: $dictionaryText).font(.system(size: 13)).border(Color.secondary.opacity(0.3))
                HStack {
                    Spacer()
                    Button("Αποθήκευση") { dictionary.replaceAll(with: dictionaryText) }
                }
            }
            .padding()
            .onAppear { dictionaryText = dictionary.words.joined(separator: "\n") }
            .tabItem { Label("Λεξικό", systemImage: "book") }

            VStack(alignment: .leading) {
                Text("Εφαρμογές όπου το iTonos δεν κάνει τίποτα:").font(.callout)
                List {
                    ForEach(settings.excludedApps, id: \.self) { id in
                        HStack {
                            Text(appName(id)); Spacer()
                            Text(id).foregroundColor(.secondary).font(.caption)
                            Button { settings.excludedApps.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
                HStack {
                    Button("Προσθήκη εφαρμογής…") { pickApp() }
                    Spacer()
                }
            }
            .padding()
            .tabItem { Label("Εξαιρέσεις", systemImage: "nosign") }

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Συντομεύσεις").font(.headline)
                    shortcut("⌃⌥A", "Εναλλαγή μεταξύ των εναλλακτικών για την τελευταία λέξη (π.χ. αλλά ↔ άλλα)")
                    shortcut("⌃⌥1 … ⌃⌥5", "Επιλογή πρότασης (1 = η καλύτερη), και χωρίς popup")
                    shortcut("Delete", "Αμέσως μετά από αυτόματη διόρθωση: επαναφορά της λέξης όπως γράφτηκε")
                    shortcut("⌃⌥D", "Προσθήκη της τελευταίας λέξης στο λεξικό")
                    shortcut("⌃⌥T", "Τονισμός / διόρθωση του επιλεγμένου κειμένου, σε οποιαδήποτε εφαρμογή")
                    shortcut("⌃⌥C", "Άνοιγμα του επιλεγμένου κειμένου στο παράθυρο ελέγχου")
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .tabItem { Label("Συντομεύσεις", systemImage: "keyboard") }
        }
        .frame(width: 620, height: 440)
    }

    private func shortcut(_ keys: String, _ text: String) -> some View {
        HStack(alignment: .top) {
            Text(keys).font(.system(.body, design: .monospaced)).frame(width: 110, alignment: .leading)
            Text(text)
        }
    }

    private func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path)
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !settings.excludedApps.contains(id) {
                settings.excludedApps.append(id)
            }
        }
    }
}

final class SettingsWindowController: NSWindowController {
    convenience init(settings: Settings, dictionary: UserDictionary) {
        let host = NSHostingController(rootView: SettingsView(settings: settings, dictionary: dictionary))
        let window = NSWindow(contentViewController: host)
        window.title = "Ρυθμίσεις iTonos"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        self.init(window: window)
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
