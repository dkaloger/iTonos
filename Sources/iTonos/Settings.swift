import AppKit
import Combine
import ITonosCore

/// User preferences, persisted in UserDefaults.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "enabled") } }
    /// Fix missing / misplaced tonos while typing.
    @Published var autoAccent: Bool { didSet { d.set(autoAccent, forKey: "autoAccent") } }
    /// Fix ο/ω, ι/η/υ/ει/οι, ε/αι and double-letter confusions while typing.
    @Published var autoSoundAlike: Bool { didSet { d.set(autoSoundAlike, forKey: "autoSoundAlike") } }
    /// Also fix clear one-letter typos while typing.
    @Published var autoTypos: Bool { didSet { d.set(autoTypos, forKey: "autoTypos") } }
    /// For words with several valid accents (αλλά/άλλα) use the most common.
    @Published var pickMostCommon: Bool { didSet { d.set(pickMostCommon, forKey: "pickMostCommon") } }
    /// Master switch for the popup bubble near the caret (off by default).
    @Published var showPopups: Bool { didSet { d.set(showPopups, forKey: "showPopups") } }
    /// Show the suggestion bubble for unknown words.
    @Published var showSuggestions: Bool { didSet { d.set(showSuggestions, forKey: "showSuggestions") } }
    /// Show a small bubble when a word was corrected automatically.
    @Published var showCorrections: Bool { didSet { d.set(showCorrections, forKey: "showCorrections") } }
    /// Pressing Delete right after an automatic correction restores the original.
    @Published var revertOnBackspace: Bool { didSet { d.set(revertOnBackspace, forKey: "revertOnBackspace") } }
    /// Play a sound for unknown words.
    @Published var soundOnError: Bool { didSet { d.set(soundOnError, forKey: "soundOnError") } }
    /// Bundle identifiers of apps where iTonos stays out of the way.
    @Published var excludedApps: [String] { didSet { d.set(excludedApps, forKey: "excludedApps") } }

    private init() {
        d.register(defaults: [
            "enabled": true,
            "autoAccent": true,
            "autoSoundAlike": true,
            "autoTypos": false,
            "pickMostCommon": true,
            "showPopups": false,
            "showSuggestions": true,
            "showCorrections": true,
            "revertOnBackspace": true,
            "soundOnError": false,
            "excludedApps": [
                "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
                "com.apple.keychainaccess",
            ],
        ])
        enabled = d.bool(forKey: "enabled")
        autoAccent = d.bool(forKey: "autoAccent")
        autoSoundAlike = d.bool(forKey: "autoSoundAlike")
        autoTypos = d.bool(forKey: "autoTypos")
        pickMostCommon = d.bool(forKey: "pickMostCommon")
        showPopups = d.bool(forKey: "showPopups")
        showSuggestions = d.bool(forKey: "showSuggestions")
        showCorrections = d.bool(forKey: "showCorrections")
        revertOnBackspace = d.bool(forKey: "revertOnBackspace")
        soundOnError = d.bool(forKey: "soundOnError")
        excludedApps = d.stringArray(forKey: "excludedApps") ?? []
    }

    /// Options for live typing.
    var typingOptions: EngineOptions {
        var o = EngineOptions()
        o.fixAccents = autoAccent
        o.fixSoundAlikes = autoSoundAlike
        o.fixTypos = autoTypos
        o.pickMostCommonWhenAmbiguous = pickMostCommon
        return o
    }

    /// Options for "Fix selection": everything confident is fixed.
    var batchOptions: EngineOptions {
        var o = EngineOptions()
        o.fixTypos = autoTypos
        o.pickMostCommonWhenAmbiguous = pickMostCommon
        return o
    }
}
