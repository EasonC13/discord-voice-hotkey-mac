import XCTest
@testable import DiscordVoiceHotkeyCore

final class RecentRecordingsTests: XCTestCase {
    func testKeepsNewestTenInMemory() {
        let store = RecentRecordingStore()
        for i in 0..<12 { store.add(data: Data([UInt8(i)]), fileExtension: "ogg", duration: Double(i)) }
        XCTAssertEqual(store.items.count, 10)
        XCTAssertEqual(store.latest?.data, Data([11]))
        XCTAssertEqual(store.items.last?.data, Data([2]))
    }

    func testIgnoresEmptyAudioAndFindsById() {
        let store = RecentRecordingStore()
        XCTAssertNil(store.add(data: Data(), fileExtension: "ogg", duration: 3))
        let item = store.add(data: Data([1]), fileExtension: "", duration: 3)
        XCTAssertEqual(item?.fileExtension, "m4a")
        XCTAssertEqual(store.item(id: item!.id), item)
        store.removeAll(); XCTAssertNil(store.latest)
    }

    func testMenuTitleShowsTimeAndLength() {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
        let store = RecentRecordingStore()
        let item = store.add(data: Data([1]), fileExtension: "ogg", duration: 75.4, at: Date(timeIntervalSince1970: 3723))!
        XCTAssertEqual(RecentRecordingStore.menuTitle(for: item, calendar: calendar), "01:02:03 · 1m 15s")
    }

    func testCancelledRecordingIsKeptAndLabelled() {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
        let store = RecentRecordingStore()
        let item = store.add(data: Data([1]), fileExtension: "m4a", duration: 8, at: Date(timeIntervalSince1970: 0), cancelled: true)!
        XCTAssertEqual(store.latest, item)
        XCTAssertEqual(RecentRecordingStore.menuTitle(for: item, calendar: calendar), "00:00:00 · 8s · cancelled")
    }

    func testPasteLastShortcutIsControlCommandR() {
        XCTAssertTrue(PasteLastRecordingShortcut.matches(keyCode: 15, modifiers: 4352))
        XCTAssertFalse(PasteLastRecordingShortcut.matches(keyCode: 15, modifiers: 4096))
    }
}
