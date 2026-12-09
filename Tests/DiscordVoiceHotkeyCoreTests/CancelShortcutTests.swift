import XCTest
@testable import DiscordVoiceHotkeyCore

final class CancelShortcutTests: XCTestCase {
    func testReservedShortcutUsesPhysicalControlEOnlyAndReleasesControlOne() {
        XCTAssertTrue(CancelShortcut.matches(keyCode: 14, modifiers: 1 << 12))
        XCTAssertFalse(CancelShortcut.matches(keyCode: 18, modifiers: 1 << 12))
        XCTAssertFalse(CancelShortcut.matches(keyCode: 15, modifiers: 1 << 12))
        XCTAssertFalse(CancelShortcut.matches(keyCode: 14, modifiers: (1 << 12) | (1 << 8)))
    }

    func testHeldKeyFiresOnceUntilRelease() {
        var gate = HotKeyPressGate()
        XCTAssertTrue(gate.handle(isPressed: true))
        XCTAssertFalse(gate.handle(isPressed: true))
        XCTAssertFalse(gate.handle(isPressed: false))
        XCTAssertTrue(gate.handle(isPressed: true))
    }
}
