import Foundation
import LayoutFixCore
import XCTest

final class KeyboardPreferenceTests: XCTestCase {
    func testRepeatedEditsRestoreAnAbsentScalar() throws {
        try withPreference(members: []) { setting, domain in
            XCTAssertNil(try setting.read())
            XCTAssertTrue(try setting.apply(1))
            XCTAssertTrue(try setting.apply(3))
            XCTAssertEqual(try setting.read() as? Int, 3)
            XCTAssertTrue(try setting.restore())
            XCTAssertNil(try setting.read())
            XCTAssertFalse(setting.canRestore)
        }
    }

    func testUndoPreservesUnrelatedEntriesAndExternalChanges() throws {
        try withPreference(members: ["60", "61"]) { setting, domain in
            write(["60": 1, "61": 2, "190": 1], domain: domain)
            XCTAssertTrue(try setting.apply(["60": 2, "61": 1]))
            write(["60": 2, "61": 1, "190": 0], domain: domain)
            XCTAssertTrue(try setting.restore())
            XCTAssertEqual(read(domain), ["60": 1, "61": 2, "190": 0])
        }
    }

    func testUndoRefusesToOverwriteAnExternalEditToManagedValues() throws {
        try withPreference(members: ["60", "61"]) { setting, domain in
            write(["60": 1, "61": 2], domain: domain)
            XCTAssertTrue(try setting.apply(["60": 2, "61": 1]))
            write(["60": 2, "61": 3], domain: domain)
            XCTAssertThrowsError(try setting.restore())
            XCTAssertTrue(setting.canRestore)
            XCTAssertEqual(read(domain), ["60": 2, "61": 3])
        }
    }

    func testAcceptExternalChangesUsesSystemValuesForNextUndo() throws {
        try withPreference(members: ["60", "61"]) { setting, domain in
            write(["60": 1, "61": 2, "190": 1], domain: domain)
            XCTAssertTrue(try setting.apply(["60": 2, "61": 1]))
            XCTAssertFalse(try setting.acceptExternalChanges())
            XCTAssertTrue(setting.canRestore)

            let external = ["60": 2, "61": 3, "190": 0]
            write(external, domain: domain)
            XCTAssertThrowsError(try setting.apply(["60": 4, "61": 3]))
            XCTAssertTrue(try setting.acceptExternalChanges())
            XCTAssertFalse(setting.canRestore)
            XCTAssertEqual(read(domain), external)

            XCTAssertTrue(try setting.apply(["60": 4, "61": 3]))
            XCTAssertTrue(try setting.restore())
            XCTAssertEqual(read(domain), external)
        }
    }

    private func withPreference(members: [String],
                                _ run: (KeyboardPreference, CFString) throws -> Void) throws {
        let domain = "org.swiftglobe.tests.\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
        defer {
            write(nil, domain: domain as CFString)
            try? FileManager.default.removeItem(at: directory)
        }
        let setting = KeyboardPreference(
            domain: domain, key: "Settings", members: members,
            backup: directory.appendingPathComponent("Backup.plist")
        )
        try run(setting, domain as CFString)
    }

    private func write(_ entries: [String: Int]?, domain: CFString) {
        CFPreferencesSetValue("Settings" as CFString, entries as CFDictionary?, domain,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        XCTAssertTrue(CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost))
    }

    private func read(_ domain: CFString) -> [String: Int]? {
        CFPreferencesCopyValue("Settings" as CFString, domain,
                               kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Int]
    }
}
