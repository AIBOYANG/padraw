import PadrawModels

@MainActor
public struct SettingsPopoverActions {
    public let hasClipboardImage: () -> Bool
    public let availableDevices: () -> [TargetDevice]
    public let startSketch: (SketchOrigin) -> Void
    public let updateHotkey: (KeyCombo) -> Void
    public let clearHotkeyError: () -> Void
    public let chooseArchiveFolder: () -> Void
    public let openArchiveFolder: () -> Void
    public let quit: () -> Void

    public init(
        hasClipboardImage: @escaping () -> Bool,
        availableDevices: @escaping () -> [TargetDevice],
        startSketch: @escaping (SketchOrigin) -> Void,
        updateHotkey: @escaping (KeyCombo) -> Void,
        clearHotkeyError: @escaping () -> Void,
        chooseArchiveFolder: @escaping () -> Void,
        openArchiveFolder: @escaping () -> Void,
        quit: @escaping () -> Void
    ) {
        self.hasClipboardImage = hasClipboardImage
        self.availableDevices = availableDevices
        self.startSketch = startSketch
        self.updateHotkey = updateHotkey
        self.clearHotkeyError = clearHotkeyError
        self.chooseArchiveFolder = chooseArchiveFolder
        self.openArchiveFolder = openArchiveFolder
        self.quit = quit
    }
}
