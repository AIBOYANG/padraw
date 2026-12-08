public nonisolated struct StageSize: Hashable, Sendable, Codable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public nonisolated struct PadrawSettings: Hashable, Sendable, Codable {
    public static let defaultArchiveFolderPath = "~/Pictures/Padraw"
    public static let `default` = PadrawSettings()

    public var hotkey: KeyCombo
    public var defaultTone: SheetTone
    public var autoSaveEnabled: Bool
    public var archiveFolderPath: String
    public var defaultDeviceID: String?
    public var preferredStageSize: StageSize?
    public var launchWheelStyle: LaunchWheelStyleVariant

    public init(
        hotkey: KeyCombo = .defaultHotkey,
        defaultTone: SheetTone = .warmGray,
        autoSaveEnabled: Bool = false,
        archiveFolderPath: String = PadrawSettings.defaultArchiveFolderPath,
        defaultDeviceID: String? = nil,
        preferredStageSize: StageSize? = nil,
        launchWheelStyle: LaunchWheelStyleVariant = .liquidGlass
    ) {
        self.hotkey = hotkey
        self.defaultTone = defaultTone
        self.autoSaveEnabled = autoSaveEnabled
        self.archiveFolderPath = archiveFolderPath
        self.defaultDeviceID = defaultDeviceID
        self.preferredStageSize = preferredStageSize
        self.launchWheelStyle = launchWheelStyle
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.hotkey = try container.decodeIfPresent(KeyCombo.self, forKey: .hotkey) ?? .defaultHotkey
        self.defaultTone = try container.decodeIfPresent(SheetTone.self, forKey: .defaultTone) ?? .warmGray
        self.autoSaveEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoSaveEnabled) ?? false
        self.archiveFolderPath = try container.decodeIfPresent(String.self, forKey: .archiveFolderPath)
            ?? Self.defaultArchiveFolderPath
        self.defaultDeviceID = try container.decodeIfPresent(String.self, forKey: .defaultDeviceID)
        self.preferredStageSize = try container.decodeIfPresent(StageSize.self, forKey: .preferredStageSize)
        self.launchWheelStyle = try container.decodeIfPresent(LaunchWheelStyleVariant.self, forKey: .launchWheelStyle)
            ?? .liquidGlass
    }
}
