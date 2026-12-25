import XCTest
@testable import iosdevctl

/// `ui type` used to send the bare key for every character, so "Ab@" arrived as "ab2".
final class TypingEventsTests: XCTestCase {

    /// Replays the events on a US keyboard and returns the text a field would receive.
    private func typed(_ text: String) -> String {
        let plain: [UInt64: Character] = Dictionary(uniqueKeysWithValues:
            zip(UInt64(0x04)...0x1D, "abcdefghijklmnopqrstuvwxyz").map { ($0, $1) }
            + zip(UInt64(0x1E)...0x27, "1234567890").map { ($0, $1) }
            + zip([0x2C, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38] as [UInt64], " -=[]\\;'`,./").map { ($0, $1) })
        let shifted = Dictionary(uniqueKeysWithValues: zip("1234567890-=[]\\;'`,./", "!@#$%^&*()_+{}|:\"~<>?").map { ($0, $1) })
        var out = "", shift = false
        for event in IDBClient.typingEvents(for: text) {
            guard case .press(let press)? = event.event, case .key(let key)? = press.action.action else { continue }
            if key.keycode == 0xE1 { shift = press.direction == .down; continue }
            guard press.direction == .down, let c = plain[key.keycode] else { continue }
            out += shift ? (shifted[c].map(String.init) ?? c.uppercased()) : String(c)
        }
        XCTAssertFalse(shift, "Shift must not stay held")
        return out
    }

    func test_everyPrintableASCIICharacter_arrivesAsWritten() {
        let ascii = String((0x20...0x7E).map { Character(UnicodeScalar($0)) })
        XCTAssertEqual(typed(ascii), ascii)
    }

    func test_emailAndPassword_arriveAsWritten() {
        XCTAssertEqual(typed("Test.User@example.com"), "Test.User@example.com")
        XCTAssertEqual(typed("aB3!_x"), "aB3!_x")
    }

    func test_charactersWithoutAKey_areReported() {
        XCTAssertEqual(IDBClient.untypeable(in: "Žluťák 1"), "Žťá")
        XCTAssertEqual(IDBClient.untypeable(in: "Hello, World!\n"), "")
    }
}
