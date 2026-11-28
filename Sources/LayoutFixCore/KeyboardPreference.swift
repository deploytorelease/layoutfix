import Foundation

public struct KeyboardPreference {
    public static let globalDomain = kCFPreferencesAnyApplication as String

    private struct Backup: Codable {
        let original: Data?
        let applied: Data?
        let pending: Data?
        let applying: Bool
    }

    private let domain: CFString
    private let key: CFString
    private let members: [String]
    private let backup: URL

    public init(domain: String, key: String, members: [String] = [], backup: URL) {
        self.domain = domain == Self.globalDomain ? kCFPreferencesAnyApplication : domain as CFString
        self.key = key as CFString
        self.members = members
        self.backup = backup
    }

    public func read() throws -> Any? {
        let value = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard !members.isEmpty else { return value }
        let dictionary = try Self.dictionary(value)
        return dictionary.filter { members.contains($0.key) }
    }

    public var canRestore: Bool {
        FileManager.default.fileExists(atPath: backup.path)
    }

    @discardableResult
    public func apply(_ value: Any) throws -> Bool {
        let current = try read()
        let saved = try storedBackup()
        let applied = try Self.encode(value)
        if let saved { try checkCurrent(current, against: saved) }
        guard try !Self.same(current, value) else { return false }
        let original = try saved.map(\.original) ?? Self.encode(current)
        let previous = try Self.encode(current)
        try save(Backup(original: original, applied: previous, pending: applied, applying: true))
        try write(value)
        guard try Self.same(read(), value) else { throw FixError.verificationFailed }
        try save(Backup(original: original, applied: applied, pending: nil, applying: false))
        return true
    }

    @discardableResult
    public func restore() throws -> Bool {
        guard let saved = try storedBackup() else { return false }
        let current = try read()
        try checkCurrent(current, against: saved)
        let original = try saved.original.map(SystemIndicatorPreference.decode)
        let changed = try !Self.same(current, original)
        if changed {
            try write(original)
            guard try Self.same(read(), original) else { throw FixError.verificationFailed }
        }
        try FileManager.default.removeItem(at: backup)
        return changed
    }

    private func checkCurrent(_ current: Any?, against saved: Backup) throws {
        var candidates = [saved.original, saved.applied]
        if saved.applying { candidates.append(saved.pending) }
        for candidate in candidates {
            if try Self.same(current, candidate.map(SystemIndicatorPreference.decode)) { return }
        }
        throw FixError.changedOutsideApp
    }

    // Leave the system value in place. The next edit backs it up as usual.
    @discardableResult
    public func acceptExternalChanges() throws -> Bool {
        guard let saved = try storedBackup() else { return false }
        let current = try read()
        do {
            try checkCurrent(current, against: saved)
        } catch FixError.changedOutsideApp {
            try FileManager.default.removeItem(at: backup)
            return true
        }
        return false
    }

    private func write(_ value: Any?) throws {
        var replacement = value
        if !members.isEmpty {
            let current = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            var merged = try Self.dictionary(current)
            let edited = try Self.dictionary(value)
            for member in members { merged[member] = edited[member] }
            replacement = merged.isEmpty ? nil : merged
        }
        CFPreferencesSetValue(key, replacement as CFPropertyList?, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            throw FixError.saveFailed
        }
    }

    private func save(_ record: Backup) throws {
        try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListEncoder().encode(record).write(to: backup, options: .atomic)
    }

    private func storedBackup() throws -> Backup? {
        do {
            return try PropertyListDecoder().decode(Backup.self, from: Data(contentsOf: backup))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            throw FixError.invalidBackup
        }
    }

    private static func encode(_ value: Any?) throws -> Data? {
        guard let value else { return nil }
        return try PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0)
    }

    private static func dictionary(_ value: Any?) throws -> [String: Any] {
        guard let value else { return [:] }
        guard let dictionary = value as? [String: Any] else { throw FixError.verificationFailed }
        return dictionary
    }

    private static func same(_ left: Any?, _ right: Any?) throws -> Bool {
        switch (left, right) {
        case (nil, nil): return true
        case let (left?, right?):
            let a = left as CFPropertyList
            let b = right as CFPropertyList
            return CFGetTypeID(a) == CFGetTypeID(b) && CFEqual(a, b)
        default: return false
        }
    }
}
