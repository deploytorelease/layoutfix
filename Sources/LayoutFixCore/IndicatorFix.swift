import Foundation

public protocol IndicatorPreference {
    func read() throws -> Data?
    func write(_ value: Data?) throws
}

public struct SystemIndicatorPreference: IndicatorPreference {
    private let key: CFString

    public init() { self.init(key: "TSMLanguageIndicatorEnabled") }

    init(key: String) { self.key = key as CFString }

    public func read() throws -> Data? {
        guard let value = CFPreferencesCopyValue(
            key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        ) else { return nil }
        return try PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0)
    }

    public func write(_ value: Data?) throws {
        let decoded = try value.map(Self.decode)
        CFPreferencesSetValue(
            key, decoded as CFPropertyList?, kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
        guard CFPreferencesSynchronize(
            kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        ) else { throw FixError.saveFailed }
    }

    static func decode(_ data: Data) throws -> Any {
        guard let values = try PropertyListSerialization.propertyList(
            from: data, format: nil
        ) as? [Any], values.count == 1 else { throw FixError.invalidBackup }
        return values[0]
    }
}

public enum FixError: LocalizedError {
    case saveFailed, invalidBackup, changedOutsideApp, verificationFailed

    public var errorDescription: String? {
        switch self {
        case .saveFailed: return "macOS could not save the indicator preference."
        case .invalidBackup: return "SwiftGlobe could not read the saved original preference."
        case .changedOutsideApp: return "The preference changed outside SwiftGlobe. The backup was kept."
        case .verificationFailed: return "The saved preference could not be verified. The backup was kept."
        }
    }
}

public struct IndicatorFix {
    private struct Backup: Codable {
        let version: Int
        let original: Data?
    }

    public struct Status {
        public let isDisabled: Bool
        public let canRestore: Bool
    }

    private let preference: any IndicatorPreference
    private let backupURL: URL
    private let disabledValue: Data

    public init(preference: any IndicatorPreference, backupURL: URL) throws {
        self.preference = preference
        self.backupURL = backupURL
        self.disabledValue = try PropertyListSerialization.data(
            fromPropertyList: [0], format: .binary, options: 0
        )
    }

    public func status() throws -> Status {
        Status(isDisabled: try isDisabled(preference.read()), canRestore: try backup() != nil)
    }

    @discardableResult
    public func apply() throws -> Bool {
        let original = try preference.read()
        let saved = try backup()
        guard try !isDisabled(original) else { return false }
        if let saved, try !Self.equal(original, saved.original) { throw FixError.changedOutsideApp }
        if saved == nil {
            try FileManager.default.createDirectory(
                at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            let data = try PropertyListEncoder().encode(Backup(version: 1, original: original))
            try data.write(to: backupURL, options: [.atomic])
        }
        try preference.write(disabledValue)
        guard try isDisabled(preference.read()) else { throw FixError.verificationFailed }
        return true
    }

    @discardableResult
    public func restore() throws -> Bool {
        guard let saved = try backup() else { return false }
        let current = try preference.read()
        let changed = try !Self.equal(current, saved.original)
        if changed {
            guard try isDisabled(current) else { throw FixError.changedOutsideApp }
            try preference.write(saved.original)
            guard try Self.equal(preference.read(), saved.original) else {
                throw FixError.verificationFailed
            }
        }
        try FileManager.default.removeItem(at: backupURL)
        return changed
    }

    @discardableResult
    public func useSystemDefault() throws -> Bool {
        if try backup() != nil { return try restore() }
        guard try isDisabled(preference.read()) else { return false }
        try preference.write(nil)
        guard try preference.read() == nil else { throw FixError.verificationFailed }
        return true
    }

    private func backup() throws -> Backup? {
        do {
            let saved = try PropertyListDecoder().decode(Backup.self, from: Data(contentsOf: backupURL))
            guard saved.version == 1 else { throw FixError.invalidBackup }
            if let original = saved.original { _ = try SystemIndicatorPreference.decode(original) }
            return saved
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            throw FixError.invalidBackup
        }
    }

    private func isDisabled(_ data: Data?) throws -> Bool {
        guard let data else { return false }
        let value = try SystemIndicatorPreference.decode(data)
        // Both the integer and Boolean forms of this setting are in common use.
        return (value as? NSNumber)?.compare(0) == .orderedSame
    }

    private static func equal(_ first: Data?, _ second: Data?) throws -> Bool {
        switch (first, second) {
        case (nil, nil): return true
        case let (first?, second?):
            let left = try SystemIndicatorPreference.decode(first) as CFPropertyList
            let right = try SystemIndicatorPreference.decode(second) as CFPropertyList
            return CFGetTypeID(left) == CFGetTypeID(right) && CFEqual(left, right)
        default: return false
        }
    }
}
