import Foundation
import PadrawModels
import Testing

@Suite("KeyCombo defaults, display formatting, and Codable")
struct KeyComboTests {
    @Test("Default hotkey is Option+Space (keyCode 49, optionKey 2048)")
    func defaultHotkeyIsOptionSpace() {
        let hotkey = KeyCombo.defaultHotkey

        #expect(hotkey.keyCode == 49)
        #expect(hotkey.carbonModifiers == 2048)
        #expect(hotkey.displayString == "⌥Space")
    }

    @Test("Formats modifiers in canonical macOS order (Control, Option, Shift, Command)")
    func formatsModifiersInCanonicalOrder() {
        // Control (4096) + Option (2048) + Shift (512) + Command (256) + D (keyCode 2)
        let allModifiers = KeyCombo(keyCode: 2, carbonModifiers: 4096 | 2048 | 512 | 256)
        #expect(allModifiers.displayString == "⌃⌥⇧⌘D")

        // Command (256) + Shift (512) + 5 (keyCode 23)
        let cmdShiftFive = KeyCombo(keyCode: 23, carbonModifiers: 256 | 512)
        #expect(cmdShiftFive.displayString == "⇧⌘5")
    }

    @Test("Formats special keys and falls back cleanly for unknown key codes")
    func formatsSpecialAndUnknownKeyCodes() {
        let cmdReturn = KeyCombo(keyCode: 36, carbonModifiers: 256)
        let optF5 = KeyCombo(keyCode: 96, carbonModifiers: 2048)
        let unknown = KeyCombo(keyCode: 999, carbonModifiers: 2048)

        #expect(cmdReturn.displayString == "⌘↩")
        #expect(optF5.displayString == "⌥F5")
        #expect(unknown.displayString == "⌥Key(999)")
    }

    @Test("Round-trips through JSON encoding and decoding")
    func codableRoundTrip() throws {
        let original = KeyCombo(keyCode: 2, carbonModifiers: 2048)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(KeyCombo.self, from: data)

        #expect(decoded == original)
    }
}
