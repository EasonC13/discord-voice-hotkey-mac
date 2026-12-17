import XCTest
import AppKit
import Carbon
import DiscordVoiceHotkeyCore
@testable import DiscordVoiceHotkey

final class MuteHotKeyTests: XCTestCase {
    private func send(_ id: UInt32, kind: UInt32) throws -> OSStatus {
        var created: EventRef?
        XCTAssertEqual(CreateEvent(nil, OSType(kEventClassKeyboard), kind, 0, 0, &created), noErr)
        let event = try XCTUnwrap(created)
        defer { ReleaseEvent(event) }
        var identifier = EventHotKeyID(signature: OSType(0x4456484B), id: id)
        XCTAssertEqual(SetEventParameter(event, EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &identifier), noErr)
        return SendEventToEventTarget(event, GetApplicationEventTarget())
    }

    func testCommandMIsConsumedUniquelyAndHeldRepeatDoesNotToggleTwice() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        var toggles = 0; var recordings = 0
        let mute = try GlobalHotKey(configuration: .init(keyCode: 46, carbonModifiers: UInt32(cmdKey), displayName: "⌘M"), stage: .hotkeyMute) { toggles += 1 }
        let audio = try GlobalHotKey(configuration: .default) { recordings += 1 }
        XCTAssertNotEqual(mute.identifierID, audio.identifierID)
        XCTAssertEqual(try send(mute.identifierID, kind: UInt32(kEventHotKeyPressed)), noErr)
        XCTAssertEqual(try send(mute.identifierID, kind: UInt32(kEventHotKeyPressed)), noErr)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(toggles, 1); XCTAssertEqual(recordings, 0)
        XCTAssertEqual(try send(mute.identifierID, kind: UInt32(kEventHotKeyReleased)), noErr)
        XCTAssertEqual(try send(mute.identifierID, kind: UInt32(kEventHotKeyPressed)), noErr)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(toggles, 2); XCTAssertEqual(recordings, 0)
        XCTAssertTrue(MicrophoneMuteShortcut.matches(keyCode: 46, modifiers: UInt32(cmdKey)))
        XCTAssertFalse(MicrophoneMuteShortcut.matches(keyCode: 46, modifiers: UInt32(controlKey)))
    }
}
