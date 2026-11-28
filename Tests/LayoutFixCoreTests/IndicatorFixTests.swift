import Foundation
@testable import LayoutFixCore
import XCTest

final class IndicatorFixTests: XCTestCase {
    private final class Preference: IndicatorPreference {
        var value: Data?
        var failWrite = false

        func read() throws -> Data? { value }
        func write(_ value: Data?) throws {
            guard !failWrite else { throw FixError.saveFailed }
            self.value = value
        }
    }

    private var directory: URL!
    private var backup: URL!
    private var preference: Preference!
    private var fix: IndicatorFix!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        backup = directory.appendingPathComponent("OriginalIndicator.plist")
        preference = Preference()
        fix = try IndicatorFix(preference: preference, backupURL: backup)
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testRestoresAbsenceAndKeepsOriginalOnRepeatedApply() throws {
        XCTAssertFalse(try fix.status().isDisabled)
        XCTAssertTrue(try fix.apply())
        XCTAssertFalse(try fix.apply())
        XCTAssertTrue(try fix.status().isDisabled)
        XCTAssertTrue(try fix.status().canRestore)
        XCTAssertTrue(try fix.restore())
        XCTAssertNil(preference.value)
        XCTAssertFalse(try fix.status().canRestore)
    }

    func testRestoresExplicitBooleanExactly() throws {
        let original = try encoded(true)
        preference.value = original
        XCTAssertTrue(try fix.apply())
        let reopened = try IndicatorFix(preference: preference, backupURL: backup)
        XCTAssertTrue(try reopened.restore())
        XCTAssertEqual(preference.value, original)
    }

    func testAlreadyDisabledDoesNotCreateAFalseBackup() throws {
        preference.value = try encoded(false)
        XCTAssertTrue(try fix.status().isDisabled)
        XCTAssertFalse(try fix.apply())
        XCTAssertFalse(try fix.restore())
        XCTAssertFalse(try fix.status().canRestore)
    }

    func testSystemDefaultRemovesExistingOverrideWithoutCreatingBackup() throws {
        preference.value = try encoded(0)
        XCTAssertTrue(try fix.useSystemDefault())
        XCTAssertNil(preference.value)
        XCTAssertFalse(try fix.status().isDisabled)
        XCTAssertFalse(try fix.status().canRestore)
        XCTAssertFalse(try fix.useSystemDefault())
    }

    func testSystemDefaultHonorsBackupWhenAvailable() throws {
        let original = try encoded(true)
        preference.value = original
        try fix.apply()
        XCTAssertTrue(try fix.useSystemDefault())
        XCTAssertEqual(preference.value, original)
        XCTAssertFalse(try fix.status().canRestore)
    }

    func testFailedWriteCanBeRetriedWithOriginalBackup() throws {
        preference.failWrite = true
        XCTAssertThrowsError(try fix.apply())
        XCTAssertTrue(try fix.status().canRestore)
        preference.failWrite = false
        XCTAssertTrue(try fix.apply())
        XCTAssertTrue(try fix.restore())
        XCTAssertNil(preference.value)
    }

    func testExternalChangeDoesNotGetOverwritten() throws {
        XCTAssertTrue(try fix.apply())
        let externalValue = try encoded(17)
        preference.value = externalValue
        XCTAssertThrowsError(try fix.restore())
        XCTAssertThrowsError(try fix.apply())
        XCTAssertTrue(try fix.status().canRestore)
        XCTAssertEqual(preference.value, externalValue)
    }

    func testInvalidBackupCannotRemoveASetting() throws {
        XCTAssertTrue(try fix.apply())
        try Data("broken".utf8).write(to: backup)
        XCTAssertThrowsError(try fix.restore())
        XCTAssertEqual(preference.value, try encoded(0))
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
    }

    func testSystemPreferenceRoundTripWithAnIsolatedKey() throws {
        let system = SystemIndicatorPreference(key: "LayoutFix-Test-\(UUID().uuidString)")
        defer { try? system.write(nil) }
        XCTAssertNil(try system.read())
        try system.write(encoded(true))
        let integration = try IndicatorFix(preference: system, backupURL: backup)
        XCTAssertTrue(try integration.apply())
        XCTAssertTrue(try integration.status().isDisabled)
        XCTAssertTrue(try integration.restore())
        XCTAssertEqual(try system.read(), try encoded(true))
        try system.write(nil)
        XCTAssertNil(try system.read())
    }

    private func encoded(_ value: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0)
    }
}
