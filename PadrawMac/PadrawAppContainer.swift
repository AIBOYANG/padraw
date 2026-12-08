import AppKit
import ContinuityBridge
import Foundation
import LaunchWheelUI
import Observation
import PadrawModels
import PadrawSession
import SettingsUI
import StageUI
import SystemIO

@MainActor
@Observable
final class PadrawAppContainer {
    let session: SketchSessionController
    let clipboard: ClipboardVault

    var hotkeyErrorMessage: String?

    @ObservationIgnored private var didStart = false

    var settings: SettingsStore {
        session.settings
    }

    init() {
        let clipboard = ClipboardVault()
        let settings = SettingsStore()
        let stage = StagePresenter(
            initialStageSize: settings.settings.preferredStageSize,
            onPreferredStageSizeChange: { [weak settings] newSize in
                settings?.settings.preferredStageSize = newSize
            }
        )
        self.clipboard = clipboard
        self.session = SketchSessionController(
            markup: AppleSidecarMarkupAdapter(),
            capturer: SystemScreenCaptureAdapter(),
            hotkey: CarbonHotkeyAdapter(),
            clipboard: clipboard,
            archive: ArchiveStore(),
            settings: settings,
            wheel: LaunchWheelPresenter(),
            stage: stage
        )
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        registerInitialHotkey()
    }

    func registerInitialHotkey() {
        do {
            try session.registerCurrentHotkey()
            hotkeyErrorMessage = nil
        } catch {
            hotkeyErrorMessage = error.localizedDescription
        }
    }

    func updateHotkey(_ combo: KeyCombo) {
        do {
            try session.updateHotkey(combo)
            hotkeyErrorMessage = nil
        } catch {
            hotkeyErrorMessage = error.localizedDescription
        }
    }

    func clearHotkeyError() {
        hotkeyErrorMessage = nil
    }

    func startSketch(from origin: SketchOrigin) {
        Task { @MainActor in
            await session.startSession(from: origin)
        }
    }

    func availableDevices() -> [TargetDevice] {
        session.availableDevices()
    }

    func popoverActions() -> SettingsPopoverActions {
        SettingsPopoverActions(
            hasClipboardImage: { [weak self] in self?.clipboard.hasImage() ?? false },
            availableDevices: { [weak self] in self?.availableDevices() ?? [] },
            startSketch: { [weak self] in self?.startSketch(from: $0) },
            updateHotkey: { [weak self] in self?.updateHotkey($0) },
            clearHotkeyError: { [weak self] in self?.clearHotkeyError() },
            chooseArchiveFolder: { [weak self] in self?.chooseArchiveFolder() },
            openArchiveFolder: { [weak self] in self?.openArchiveFolder() },
            quit: { NSApplication.shared.terminate(nil) }
        )
    }

    func chooseArchiveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        let currentFolder = settings.archiveFolderURL
        panel.directoryURL = FileManager.default.fileExists(atPath: currentFolder.path)
            ? currentFolder
            : currentFolder.deletingLastPathComponent()
        panel.prompt = "选择"
        panel.message = "选择 Padraw 成品图的默认归档目录"

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
        settings.settings.archiveFolderPath = (selectedURL.path as NSString).abbreviatingWithTildeInPath
    }

    func openArchiveFolder() {
        let folderURL = settings.archiveFolderURL
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folderURL)
    }
}
