import XCTest
@testable import DiscordVoiceHotkeyCore

final class SpeechEndpointTests: XCTestCase {
    func testDefaultIsPrivateOwnerAddressAndRejectsPublicPlainHTTP() throws {
        XCTAssertEqual(SpeechEndpoint.defaultURL, "http://100.81.16.55:18778")
        XCTAssertNoThrow(try SpeechEndpoint.validate(SpeechEndpoint.defaultURL))
        for value in ["http://example.com", "http://127.0.0.1:80", "http://100.81.16.55.evil.test", "https://user:secret@example.com", "https://example.com/?token=secret", "file:///secret"] {
            XCTAssertThrowsError(try SpeechEndpoint.validate(value), value)
        }
        XCTAssertNoThrow(try SpeechEndpoint.validate("https://speech.example.com"))
    }
}
