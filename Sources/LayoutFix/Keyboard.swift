import AppKit
import Carbon

struct InputSource: Identifiable {
    let id: String
    let name: String
    private let layout: Data?

    init?(_ source: TISInputSource) {
        guard let id = Self.property(source, kTISPropertyInputSourceID) as? String else { return nil }
        self.id = id
        name = Self.property(source, kTISPropertyLocalizedName) as? String ?? id
        layout = Self.property(source, kTISPropertyUnicodeKeyLayoutData) as? Data
    }

    static var current: InputSource? {
        TISCopyCurrentKeyboardInputSource().map { $0.takeRetainedValue() }.flatMap(InputSource.init)
    }

    private static var available: [TISInputSource] {
        let filter: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsEnabled as String: true
        ]
        return TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    static var enabled: [InputSource] { available.compactMap(InputSource.init) }

    static func select(id: String) -> Bool {
        guard let source = available.first(where: { property($0, kTISPropertyInputSourceID) as? String == id })
        else { return false }
        return TISSelectInputSource(source) == noErr
    }

    private static func property(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
        TISGetInputSourceProperty(source, key).map {
            Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue()
        }
    }

    var hasKeyLayout: Bool { layout != nil }

    func convert(_ text: String, to destination: InputSource) -> String {
        let keys: [UInt16] = [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21,
            22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 37, 38, 39, 40, 41, 42,
            43, 44, 45, 46, 47, 50
        ]
        var mapping: [Character: Character] = [:]
        var ambiguous = Set<Character>()
        for key in keys {
            for flags: NSEvent.ModifierFlags in [[], .shift] {
                guard let original = character(for: key, flags: flags), original.count == 1,
                      let converted = destination.character(for: key, flags: flags), converted.count == 1,
                      let from = original.first, let to = converted.first else { continue }
                if let existing = mapping[from], existing != to { ambiguous.insert(from) }
                mapping[from] = to
            }
        }
        return String(text.map { ambiguous.contains($0) ? $0 : mapping[$0] ?? $0 })
    }

    func character(for keyCode: UInt16, flags: NSEvent.ModifierFlags) -> String? {
        guard let layout else { return nil }
        var modifiers: Int = 0
        if flags.contains(.shift) { modifiers |= shiftKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.capsLock) { modifiers |= alphaLock }
        return layout.withUnsafeBytes { bytes in
            guard let address = bytes.baseAddress else { return nil }
            var deadKeyState: UInt32 = 0
            var length = 0
            var buffer = [UniChar](repeating: 0, count: 8)
            let error = UCKeyTranslate(
                address.assumingMemoryBound(to: UCKeyboardLayout.self), keyCode,
                UInt16(kUCKeyActionDown), UInt32(modifiers >> 8), UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState,
                buffer.count, &length, &buffer
            )
            guard error == noErr, length > 0 else { return nil }
            return String(decoding: buffer.prefix(length), as: UTF16.self)
                .precomposedStringWithCanonicalMapping
        }
    }
}

struct KeyboardShortcut: Equatable, Codable {
    private static let modifierMask: NSEvent.ModifierFlags = [.command, .control, .option, .shift, .function]
    let keyCode: UInt16
    let modifiers: UInt

    init?(entry: [String: Any]) {
        guard let enabled = entry["enabled"] as? NSNumber, enabled.boolValue,
              let value = entry["value"] as? [String: Any], value["type"] as? String == "standard",
              let parameters = value["parameters"] as? [NSNumber], parameters.count >= 3,
              let code = UInt16(exactly: parameters[1].intValue), code != UInt16.max else { return nil }
        keyCode = code
        modifiers = parameters[2].uintValue & Self.modifierMask.rawValue
    }

    init(event: NSEvent) {
        keyCode = event.keyCode
        modifiers = event.modifierFlags.intersection(Self.modifierMask.subtracting(.function)).rawValue
    }

    var hasTriggerModifier: Bool {
        !NSEvent.ModifierFlags(rawValue: modifiers).intersection([.command, .control, .option]).isEmpty
    }

    var carbonModifiers: UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        return [(NSEvent.ModifierFlags.command, cmdKey), (.control, controlKey),
                (.option, optionKey), (.shift, shiftKey)].reduce(0) { value, item in
            flags.contains(item.0) ? value | UInt32(item.1) : value
        }
    }

    func matches(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.keyCode == keyCode
            && event.modifierFlags.intersection(Self.modifierMask).rawValue == modifiers
    }

    var description: String {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        let symbols = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"), (.function, "Fn+")]
        let prefix = symbols.filter { flags.contains($0.0) }.map(\.1).joined()
        let special = [UInt16(kVK_Space): "Space", UInt16(kVK_Tab): "Tab", UInt16(kVK_Return): "Return",
                       UInt16(kVK_Escape): "Esc", UInt16(kVK_LeftArrow): "←", UInt16(kVK_RightArrow): "→",
                       UInt16(kVK_UpArrow): "↑", UInt16(kVK_DownArrow): "↓"]
        let character = InputSource.current?.character(for: keyCode, flags: [])?.uppercased()
        return prefix + (special[keyCode] ?? character ?? "Key \(keyCode)")
    }
}

struct KeyboardDiagnostics {
    let inputSources = InputSource.enabled
    let current = InputSource.current
    let shortcuts: [String: KeyboardShortcut]

    init() {
        let entries = CFPreferencesCopyAppValue(
            "AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString
        ) as? [String: [String: Any]] ?? [:]
        shortcuts = entries.compactMapValues(KeyboardShortcut.init)

    }

    var switchShortcuts: [KeyboardShortcut] { ["60", "61"].compactMap { shortcuts[$0] } }

    var conflictingSwitchShortcuts: Bool {
        ["60", "61"].contains { !shortcutConflicts(id: $0).isEmpty }
    }

    func shortcutConflicts(id: String) -> [String] {
        guard let shortcut = shortcuts[id] else { return [] }
        return shortcutConflicts(for: shortcut, ignoring: [id])
    }

    func shortcutConflicts(for shortcut: KeyboardShortcut, ignoring ignored: Set<String>) -> [String] {
        let names = ["60": "Previous input source", "61": "Next input source",
                     "64": "Spotlight", "65": "Finder search", "190": "Quick Note"]
        return shortcuts.keys.sorted()
            .filter { !ignored.contains($0) && shortcuts[$0] == shortcut }
            .map { names[$0] ?? "system shortcut #\($0)" }
    }

    func shortcutSummary(id: String) -> String {
        guard let shortcut = shortcuts[id] else { return "Disabled or unavailable" }
        return shortcut.description
    }
}
