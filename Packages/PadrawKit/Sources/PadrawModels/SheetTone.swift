public nonisolated struct SheetToneRGB: Hashable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public nonisolated enum SheetTone: String, Sendable, CaseIterable, Hashable, Codable {
    case warmGray
    case pureWhite
    case pureBlack

    public var backgroundRGB: SheetToneRGB {
        switch self {
        case .warmGray:
            SheetToneRGB(red: 243, green: 242, blue: 239)
        case .pureWhite:
            SheetToneRGB(red: 255, green: 255, blue: 255)
        case .pureBlack:
            SheetToneRGB(red: 0, green: 0, blue: 0)
        }
    }
}
