public nonisolated struct KeyCombo: Hashable, Sendable, Codable {
    public let keyCode: UInt32
    public let carbonModifiers: UInt32

    public static let commandModifier: UInt32 = 256
    public static let shiftModifier: UInt32 = 512
    public static let optionModifier: UInt32 = 2048
    public static let controlModifier: UInt32 = 4096

    public static let defaultHotkey = KeyCombo(
        keyCode: 49,
        carbonModifiers: optionModifier
    )

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    public var displayString: String {
        var result = ""
        if carbonModifiers & Self.controlModifier != 0 { result += "⌃" }
        if carbonModifiers & Self.optionModifier != 0 { result += "⌥" }
        if carbonModifiers & Self.shiftModifier != 0 { result += "⇧" }
        if carbonModifiers & Self.commandModifier != 0 { result += "⌘" }
        result += Self.keyLabel(for: keyCode)
        return result
    }

    private static func keyLabel(for keyCode: UInt32) -> String {
        keyLabels[keyCode] ?? "Key(\(keyCode))"
    }

    private static let keyLabels: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
        34: "I", 35: "P", 36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";",
        42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space",
        50: "`", 51: "⌫", 53: "⎋",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
        103: "F11", 109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
}
