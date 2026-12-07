import AppKit
import Carbon.HIToolbox
import XCTest

final class KeyboardOutputTests: XCTestCase {
    func testReadingContainsMatchingTextAndPhysicalKeysFollowedByReturn() throws {
        let reading = "01234.56789"
        let events = try KeyboardOutput.events(for: reading)
        let codes = [kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3,
                     kVK_ANSI_Keypad4, kVK_ANSI_KeypadDecimal, kVK_ANSI_Keypad5, kVK_ANSI_Keypad6,
                     kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9, kVK_Return]
        XCTAssertEqual(events.count, codes.count * 2)
        let characters = Array(reading + "\r")
        for (index, event) in events.enumerated() {
            XCTAssertEqual(event.type, index.isMultiple(of: 2) ? .keyDown : .keyUp)
            XCTAssertEqual(event.getIntegerValueField(.keyboardEventKeycode), Int64(codes[index / 2]))
            let key = try XCTUnwrap(NSEvent(cgEvent: event))
            XCTAssertEqual(key.characters, String(characters[index / 2]))
        }
        XCTAssertThrowsError(try KeyboardOutput.events(for: "12a"))
    }
}
