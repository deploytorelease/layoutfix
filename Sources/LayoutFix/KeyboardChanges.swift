import AppKit
import Carbon
import LayoutFixCore

enum KeyboardChange: String, CaseIterable {
    case capsLock, globe, documents, quickNote, shortcuts

    private static let hitoolbox = "com.apple.HIToolbox"
    private static let shortcutDomain = "com.apple.symbolichotkeys"
    private static let shortcutKey = "AppleSymbolicHotKeys"
    private static let documentKey = "TextInputGlobalPropertyPerContextInput"

    var title: String {
        switch self {
        case .capsLock: return "Caps Lock"
        case .globe: return "Fn/Globe"
        case .documents: return "Per-document switching"
        case .quickNote: return "Quick Note"
        case .shortcuts: return "Input source shortcuts"
        }
    }

    var preference: KeyboardPreference {
        // Keep backups alongside those from earlier builds.
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let backup = support.appendingPathComponent("LayoutFix/\(rawValue).plist")
        switch self {
        case .capsLock:
            return KeyboardPreference(domain: KeyboardPreference.globalDomain, key: "TISRomanSwitchState", backup: backup)
        case .globe:
            return KeyboardPreference(domain: Self.hitoolbox, key: "AppleFnUsageType", backup: backup)
        case .documents:
            return KeyboardPreference(domain: Self.hitoolbox, key: "AppleGlobalTextInputProperties",
                                      members: [Self.documentKey], backup: backup)
        case .quickNote, .shortcuts:
            return KeyboardPreference(domain: Self.shortcutDomain, key: Self.shortcutKey,
                                      members: self == .quickNote ? ["190"] : ["60", "61"], backup: backup)
        }
    }

    func value() throws -> Int? {
        let stored = try preference.read()
        switch self {
        case .capsLock:
            return (stored as? NSNumber)?.intValue
        case .globe:
            return (stored as? NSNumber)?.intValue ?? 2
        case .documents:
            return ((stored as? [String: Any])?[Self.documentKey] as? NSNumber)?.intValue ?? 0
        case .quickNote:
            let entry = (stored as? [String: [String: Any]])?["190"]
            return (entry?["enabled"] as? NSNumber)?.intValue ?? 1
        case .shortcuts:
            return nil
        }
    }

    func set(_ value: Int) throws {
        switch self {
        case .capsLock, .globe:
            try preference.apply(value)
        case .documents:
            try preference.apply([Self.documentKey: value != 0])
        case .quickNote:
            var entries = try shortcutEntries()
            var quickNote = entries["190"] ?? [:]
            if value != 0 && quickNote["value"] == nil {
                quickNote["value"] = [
                    "type": "standard",
                    "parameters": [113, kVK_ANSI_Q, Int(NSEvent.ModifierFlags.function.rawValue)]
                ]
            }
            quickNote["enabled"] = value != 0
            entries["190"] = quickNote
            try preference.apply(entries)
        case .shortcuts:
            break
        }
    }

    static func preferNextShortcut(diagnostics: KeyboardDiagnostics) throws {
        var entries = try Self.shortcuts.shortcutEntries()
        guard let previous = entries["60"], let previousShortcut = KeyboardShortcut(entry: previous) else {
            throw ChangeError.previousShortcutUnavailable
        }
        try ensureAvailable(previousShortcut, diagnostics: diagnostics, ignoring: ["60", "61"])
        if let next = entries["61"], let nextShortcut = KeyboardShortcut(entry: next), nextShortcut != previousShortcut {
            try ensureAvailable(nextShortcut, diagnostics: diagnostics, ignoring: ["60", "61"])
            entries["60"] = next
        } else {
            var disabled = entries["61"] ?? previous
            disabled["enabled"] = false
            entries["60"] = disabled
        }
        entries["61"] = previous
        try Self.shortcuts.preference.apply(entries)
    }

    static func assign(_ preset: ShortcutPreset, to id: String, diagnostics: KeyboardDiagnostics) throws {
        let entry: [String: Any] = [
            "enabled": true,
            "value": ["type": "standard", "parameters": [32, kVK_Space, Int(preset.flags.rawValue)]]
        ]
        guard let shortcut = KeyboardShortcut(entry: entry) else { throw ChangeError.invalidShortcut }
        try ensureAvailable(shortcut, diagnostics: diagnostics, ignoring: [id])
        var entries = try Self.shortcuts.shortcutEntries()
        entries[id] = entry
        try Self.shortcuts.preference.apply(entries)
    }

    private func shortcutEntries() throws -> [String: [String: Any]] {
        guard let entries = try preference.read() as? [String: [String: Any]] else {
            throw FixError.verificationFailed
        }
        return entries
    }

    private static func ensureAvailable(_ shortcut: KeyboardShortcut, diagnostics: KeyboardDiagnostics,
                                        ignoring ignored: Set<String>) throws {
        let names = diagnostics.shortcutConflicts(for: shortcut, ignoring: ignored)
        if !names.isEmpty { throw ChangeError.shortcutInUse(names.joined(separator: ", ")) }
    }
}

enum ShortcutPreset: String, CaseIterable, Identifiable {
    case controlSpace = "⌃Space"
    case controlOptionSpace = "⌃⌥Space"
    case optionShiftSpace = "⌥⇧Space"
    case controlShiftSpace = "⌃⇧Space"

    var id: Self { self }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .controlSpace: return [.control]
        case .controlOptionSpace: return [.control, .option]
        case .optionShiftSpace: return [.option, .shift]
        case .controlShiftSpace: return [.control, .shift]
        }
    }
}

private enum ChangeError: LocalizedError {
    case previousShortcutUnavailable, invalidShortcut, shortcutInUse(String)

    var errorDescription: String? {
        switch self {
        case .previousShortcutUnavailable:
            return "Assign and enable a Previous input source shortcut first."
        case .invalidShortcut:
            return "This shortcut could not be saved."
        case .shortcutInUse(let owner):
            return "This combination is already assigned to \(owner)."
        }
    }
}
