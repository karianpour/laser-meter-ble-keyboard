import Carbon.HIToolbox
import CoreGraphics

enum KeyboardOutput {
    // Keypad codes keep the digits independent of the user's keyboard layout.
    private static let keyCodes: [Character: Int] = [
        "0": kVK_ANSI_Keypad0, "1": kVK_ANSI_Keypad1, "2": kVK_ANSI_Keypad2,
        "3": kVK_ANSI_Keypad3, "4": kVK_ANSI_Keypad4, "5": kVK_ANSI_Keypad5,
        "6": kVK_ANSI_Keypad6, "7": kVK_ANSI_Keypad7, "8": kVK_ANSI_Keypad8,
        "9": kVK_ANSI_Keypad9, ".": kVK_ANSI_KeypadDecimal
    ]

    static func events(for text: String) throws -> [CGEvent] {
        guard !text.isEmpty, let source = CGEventSource(stateID: .privateState) else {
            throw MeterError("Could not prepare numeric keyboard output.")
        }
        var events: [CGEvent] = []
        func appendKey(_ code: Int, character: UniChar) throws {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down) else {
                    throw MeterError("Could not prepare the measurement keystrokes.")
                }
                event.flags = code == kVK_Return ? [] : .maskNumericPad
                var unicode = character
                event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unicode)
                events.append(event)
            }
        }

        for character in text {
            guard let code = keyCodes[character], let ascii = character.asciiValue else {
                throw MeterError("The reading contains a character that cannot be typed.")
            }
            try appendKey(code, character: UInt16(ascii))
        }
        try appendKey(kVK_Return, character: 0x0D)
        return events
    }

    static func submit(_ text: String, to pid: pid_t) throws {
        for event in try events(for: text) {
            event.postToPid(pid)
        }
    }
}
