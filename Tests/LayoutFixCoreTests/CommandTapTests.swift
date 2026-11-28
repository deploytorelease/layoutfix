import LayoutFixCore
import XCTest

final class CommandTapTests: XCTestCase {
    func testIsolatedTapChoosesTheCorrectSideOnRelease() {
        var detector = CommandTap()
        detector.pressed(.left, at: 1, alone: true)
        XCTAssertEqual(detector.released(.left, at: 1.08, alone: true), .left)
        detector.pressed(.right, at: 2, alone: true)
        XCTAssertEqual(detector.released(.right, at: 2.09, alone: true), .right)
    }

    func testKeyPressOrClickCancelsAChord() {
        var detector = CommandTap()
        detector.pressed(.left, at: 1, alone: true)
        detector.cancel()
        XCTAssertNil(detector.released(.left, at: 1.10, alone: true))
    }

    func testLongHoldAndOverlappingCommandKeysDoNotSwitch() {
        var detector = CommandTap()
        detector.pressed(.left, at: 1, alone: true)
        XCTAssertNil(detector.released(.left, at: 1.50, alone: true))
        detector.pressed(.left, at: 2, alone: true)
        detector.pressed(.right, at: 2.05, alone: false)
        XCTAssertNil(detector.released(.left, at: 2.10, alone: false))
        XCTAssertNil(detector.released(.right, at: 2.15, alone: true))
    }

    func testAnotherModifierPreventsTap() {
        var detector = CommandTap()
        detector.pressed(.right, at: 1, alone: false)
        XCTAssertNil(detector.released(.right, at: 1.10, alone: true))
        detector.pressed(.right, at: 2, alone: true)
        XCTAssertNil(detector.released(.right, at: 2.10, alone: false))
        detector.pressed(.right, at: 3, alone: true)
        XCTAssertNil(detector.released(.left, at: 3.10, alone: true))
    }
}
