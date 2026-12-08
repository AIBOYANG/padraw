import AppKit
import ContinuityBridge
import Foundation
import ImageStudio
import LaunchWheelUI
import Observation
import PadrawDiagnostics
import PadrawModels
import StageUI
import SystemIO

@MainActor
@Observable
public final class SketchSessionController {
    public private(set) var phase: SessionPhase = .idle
    public private(set) var statusWarning: String?
    public let settings: SettingsStore

    @ObservationIgnored let markup: any MarkupDriver
    @ObservationIgnored let capturer: any RegionCapturer
    @ObservationIgnored let hotkey: any HotkeyMonitor
    @ObservationIgnored let clipboard: ClipboardVault
    @ObservationIgnored let archive: ArchiveStore
    @ObservationIgnored let wheel: any LaunchWheelPresenting
    @ObservationIgnored let stage: any StagePresenting
    @ObservationIgnored let now: @Sendable () -> Date

    @ObservationIgnored var sessionToken: UInt64 = 0
    @ObservationIgnored var wheelToken: UInt64 = 0
    @ObservationIgnored var wheelTask: Task<Void, Never>?
    @ObservationIgnored var phaseBeforeWheel: SessionPhase?
    @ObservationIgnored var activeCaptureTask: Task<CGImage?, any Error>?

    @ObservationIgnored var isMarkupActive: Bool = false
    @ObservationIgnored var isStageVisible: Bool = false
    @ObservationIgnored var preSessionClipboardSnapshot: ClipboardVault.Snapshot?
    @ObservationIgnored var originalBase: PreparedBaseImage?
    @ObservationIgnored var currentBase: PreparedBaseImage?
    @ObservationIgnored var currentCanvasView: NSView?
    @ObservationIgnored var lastArchivedModel: Data?
    @ObservationIgnored var lastActiveDeviceID: TargetDevice.ID?
    @ObservationIgnored var lastPresentedDevices: [TargetDevice] = []
    @ObservationIgnored var savedURLByCropState: [Bool: URL] = [:]

    public init(
        markup: any MarkupDriver,
        capturer: any RegionCapturer,
        hotkey: any HotkeyMonitor,
        clipboard: ClipboardVault,
        archive: ArchiveStore = ArchiveStore(),
        settings: SettingsStore,
        wheel: any LaunchWheelPresenting,
        stage: any StagePresenting,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.markup = markup
        self.capturer = capturer
        self.hotkey = hotkey
        self.clipboard = clipboard
        self.archive = archive
        self.settings = settings
        self.wheel = wheel
        self.stage = stage
        self.now = now

        self.hotkey.onEvent = { [weak self] event in
            self?.handleHotkey(event)
        }
        self.stage.onAction = { [weak self] action in
            Task { @MainActor [weak self] in
                await self?.handleStageAction(action)
            }
        }
    }

    isolated deinit {
        wheelTask?.cancel()
        activeCaptureTask?.cancel()
    }

    public func registerCurrentHotkey() throws {
        try hotkey.register(settings.settings.hotkey)
    }

    public func updateHotkey(_ combo: KeyCombo) throws {
        let previous = settings.settings.hotkey
        do {
            try hotkey.register(combo)
            settings.settings.hotkey = combo
        } catch {
            try? hotkey.register(previous)
            throw error
        }
    }

    public func availableDevices() -> [TargetDevice] {
        markup.availableDevices()
    }

    public func handleHotkey(_ event: HotkeyPhase) {
        switch event {
        case let .pressed(cursorScreenPoint):
            presentWheel(at: cursorScreenPoint)
        case let .released(cursorScreenPoint):
            wheel.handleHotkeyReleased(at: cursorScreenPoint)
        }
    }

    public func startSession(from origin: SketchOrigin) async {
        cancelWheelSelection(forceDismiss: origin == .regionCapture)
        cancelActiveCapture()
        sessionToken &+= 1
        let activeToken = sessionToken
        PadrawLog.session.info("Starting session token=\(activeToken, privacy: .public) origin=\(origin.rawValue, privacy: .public)")

        endActiveMarkupIfNeeded()
        clearRoundArtifacts()
        preSessionClipboardSnapshot = clipboard.takeSnapshot()

        do {
            guard let base = try await prepareBaseImage(for: origin, token: activeToken) else {
                guard sessionToken == activeToken else { return }
                PadrawLog.session.info("Session token=\(activeToken, privacy: .public) cancelled before drawing")
                cancelWheelSelection()
                preSessionClipboardSnapshot = nil
                hideStageIfVisible()
                phase = .idle
                return
            }
            guard sessionToken == activeToken else { return }
            originalBase = base
            beginDrawingRound(
                base: base,
                archivedModel: nil,
                preferredDeviceID: settings.settings.defaultDeviceID,
                token: activeToken
            )
        } catch {
            guard sessionToken == activeToken else { return }
            let recovery: StageErrorRecovery = (error as? RegionCaptureError)?.isPermissionError == true
                ? .openScreenRecordingSettings
                : .none
            failSessionPreservingClipboard(message: describeError(error), recovery: recovery)
        }
    }

    func setPhase(_ next: SessionPhase) {
        phase = next
    }

    func setStatusWarning(_ warning: String?) {
        statusWarning = warning
    }

    func cancelWheelSelection(forceDismiss: Bool = false) {
        let shouldDismiss = forceDismiss || wheelTask != nil
        wheelToken &+= 1
        wheelTask?.cancel()
        wheelTask = nil
        phaseBeforeWheel = nil
        if shouldDismiss {
            wheel.dismiss()
        }
    }

    func cancelActiveCapture() {
        activeCaptureTask?.cancel()
        activeCaptureTask = nil
    }

    private func presentWheel(at cursorScreenPoint: CGPoint) {
        let savedPhase = phaseBeforeWheel ?? phase
        let previousWheelTask = wheelTask
        wheelToken &+= 1
        let activeWheelToken = wheelToken
        let savedSessionToken = sessionToken

        phaseBeforeWheel = savedPhase
        phase = .pickingOrigin
        let hasClipboardImage = clipboard.hasImage()

        wheelTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let chosen = await self.wheel.pickOrigin(
                around: cursorScreenPoint,
                hasClipboardImage: hasClipboardImage,
                style: self.settings.settings.launchWheelStyle
            )
            await self.completeWheelSelection(
                chosen: chosen,
                activeWheelToken: activeWheelToken,
                savedPhase: savedPhase,
                savedSessionToken: savedSessionToken
            )
        }
        cancelReplacedWheelTask(previousWheelTask)
    }

    private func completeWheelSelection(
        chosen: SketchOrigin?,
        activeWheelToken: UInt64,
        savedPhase: SessionPhase,
        savedSessionToken: UInt64
    ) async {
        guard !Task.isCancelled, wheelToken == activeWheelToken else { return }
        wheelTask = nil
        let phaseToRestore = phaseBeforeWheel ?? savedPhase
        phaseBeforeWheel = nil

        if let origin = chosen {
            await startSession(from: origin)
        } else if case .pickingOrigin = phase, sessionToken == savedSessionToken {
            phase = phaseToRestore
        }
    }

    private func cancelReplacedWheelTask(_ replacedTask: Task<Void, Never>?) {
        replacedTask?.cancel()
    }
}
