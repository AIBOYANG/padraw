import AppKit
import ContinuityBridge
import CoreGraphics
import Foundation
import ImageStudio
import LaunchWheelUI
import PadrawModels
import PadrawSession
import PadrawTestSupport
import StageUI
import SystemIO
import Testing

@Suite("PadrawSession preemption, devices, fallback & failure tests")
@MainActor
struct SketchSessionConcurrencyAndDeviceTests {
    // MARK: - Slice 7: Single-Instance Preemption & Stale Callback Guard

    @Test("Starting a new session while drawing or completed ends prior markup and replaces the single Stage")
    func singleInstancePreemptionReplacesDrawingAndCompletedSessions() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        // Start session 1 (.blankSheet)
        await rig.controller.startSession(from: .blankSheet)
        #expect(rig.markup.isSessionActive == true)
        #expect(rig.markup.endSessionCount == 0)
        #expect(rig.stage.visibility == .live)
        let canvas1 = try #require(rig.stage.latestLive?.canvasView)

        // Preempt while .drawing with session 2 (.regionCapture)
        let screenshot = try SessionTestRig.makeSolidImage(width: 180, height: 120, red: 0.2, green: 0.5, blue: 0.7)
        rig.capturer.enqueue(image: screenshot)
        await rig.controller.startSession(from: .regionCapture)

        #expect(rig.markup.endSessionCount == 1)
        #expect(rig.markup.beginCalls.count == 2)
        #expect(rig.stage.visibility == .live)
        let canvas2 = try #require(rig.stage.latestLive?.canvasView)
        #expect(canvas2 !== canvas1)
        guard case let .drawing(origin2, _, _) = rig.controller.phase else {
            Issue.record("Expected .drawing(.regionCapture), got \(rig.controller.phase)")
            return
        }
        #expect(origin2 == .regionCapture)

        // Complete session 2, then preempt while .completed with session 3 (.blankSheet)
        rig.markup.simulateRemoteCompleted(image: screenshot, archivedModel: nil)
        #expect(rig.stage.visibility == .completed)
        let endCountAfterComplete = rig.markup.endSessionCount

        await rig.controller.startSession(from: .blankSheet)
        // Session 2's markup was already ended on completion, so no redundant endSession() call
        #expect(rig.markup.endSessionCount == endCountAfterComplete)
        #expect(rig.stage.visibility == .live)
        let canvas3 = try #require(rig.stage.latestLive?.canvasView)
        #expect(canvas3 !== canvas2)
        guard case let .drawing(origin3, _, _) = rig.controller.phase else {
            Issue.record("Expected .drawing(.blankSheet), got \(rig.controller.phase)")
            return
        }
        #expect(origin3 == .blankSheet)
    }

    @Test("Delayed markup callbacks from a preempted session are ignored by monotonic session token guard")
    func staleMarkupCallbacksFromPreemptedSessionAreIgnored() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let clipboard = ClipboardVault(pasteboard: pasteboard)
        let suiteName = "com.yangyuxuan.padraw.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        let delayedMarkup = DelayedCallbackMarkupDriver()
        let capturer = SimulatedScreenCaptureAdapter()
        let hotkey = SimulatedHotkeyAdapter()
        let wheel = SimulatedLaunchWheelPresenter()
        let stage = SimulatedStagePresenter()

        let controller = SketchSessionController(
            markup: delayedMarkup,
            capturer: capturer,
            hotkey: hotkey,
            clipboard: clipboard,
            settings: settings,
            wheel: wheel,
            stage: stage
        )

        let img1 = try SessionTestRig.makeSolidImage(width: 111, height: 77, red: 1, green: 0, blue: 0)
        let img2 = try SessionTestRig.makeSolidImage(width: 222, height: 133, red: 0, green: 1, blue: 0)
        capturer.enqueue(image: img1)
        capturer.enqueue(image: img2)

        await controller.startSession(from: .regionCapture)
        await controller.startSession(from: .regionCapture)

        #expect(delayedMarkup.capturedHandlers.count == 2)
        #expect(delayedMarkup.endSessionCount == 1)

        // Fire stale .remoteCompleted and .deviceDisconnected from session 1's old callback
        delayedMarkup.capturedHandlers[0](.remoteCompleted(img1, archivedModel: nil))
        delayedMarkup.capturedHandlers[0](.deviceDisconnected("stale disconnect"))

        // Session 2 MUST remain active and live; clipboard untouched
        guard case .drawing(.regionCapture, _, _) = controller.phase else {
            Issue.record("Stale callback corrupted active session phase: \(controller.phase)")
            return
        }
        #expect(stage.visibility == .live)
        #expect(stage.latestCompleted == nil)
        #expect(stage.latestErrorMessage == nil)
        #expect(clipboard.readImage() == nil)

        // Current session 2 callback succeeds normally
        delayedMarkup.capturedHandlers[1](.remoteCompleted(img2, archivedModel: nil))
        guard case let .completed(artwork, _, _) = controller.phase else {
            Issue.record("Expected session 2 to complete normally")
            return
        }
        #expect(artwork.fullImage.width == 222)
        #expect(artwork.fullImage.height == 133)
    }

    @Test("Cancelling launch wheel while a completed Stage is showing preserves the completed phase and Stage")
    func cancellingWheelWhileCompletedPreservesCompletedStage() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        let screenshot = try SessionTestRig.makeSolidImage(width: 120, height: 90, red: 0.3, green: 0.7, blue: 0.5)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)
        rig.markup.simulateRemoteCompleted(image: screenshot, archivedModel: nil)
        #expect(rig.stage.visibility == .completed)

        rig.hotkey.simulatePress(at: CGPoint(x: 300, y: 300))
        await SessionTestRig.waitUntil { rig.wheel.isPresenting }
        rig.wheel.completeSelection(nil)
        await SessionTestRig.waitUntil {
            if case .completed = rig.controller.phase { return true }
            return false
        }

        guard case .completed = rig.controller.phase else {
            Issue.record("Expected .completed preserved after cancelling wheel, got \(rig.controller.phase)")
            return
        }
        #expect(rig.stage.visibility == .completed)
    }

    @Test("Remote completion arriving while LaunchWheel is open dismisses wheel and completes drawing to clipboard")
    func remoteCompletedWhileWheelIsOpenCompletesNormally() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        await rig.controller.startSession(from: .blankSheet)
        let rendered = try SessionTestRig.drawStroke(
            onto: rig.markup.beginCalls[0].basePNG,
            topLeftRect: CGRect(x: 400, y: 300, width: 100, height: 80)
        )

        // User opens LaunchWheel while drawing is still active on iPad
        rig.hotkey.simulatePress(at: CGPoint(x: 500, y: 500))
        await SessionTestRig.waitUntil { rig.wheel.isPresenting }
        guard case .pickingOrigin = rig.controller.phase else {
            Issue.record("Expected .pickingOrigin while wheel is open")
            return
        }

        // User taps Done on iPad while the Mac wheel is still open!
        rig.markup.simulateRemoteCompleted(image: rendered, archivedModel: Data("v1".utf8))

        #expect(rig.wheel.isPresenting == false)
        guard case let .completed(artwork, isCropped, _) = rig.controller.phase else {
            Issue.record("Expected .completed when remoteCompleted arrives with wheel open, got \(rig.controller.phase)")
            return
        }
        #expect(isCropped == true)
        #expect(rig.stage.visibility == .completed)
        let clip = try #require(rig.clipboard.readImage())
        #expect(clip.width == artwork.croppedImage.width)
        #expect(clip.height == artwork.croppedImage.height)
    }

    @Test("Preempting in-flight region capture cancels capture task and starts the new session cleanly")
    func preemptingInFlightRegionCaptureCancelsCaptureTask() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let clipboard = ClipboardVault(pasteboard: pasteboard)
        let suiteName = "com.yangyuxuan.padraw.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        let markup = SimulatedMarkupAdapter(devices: [TargetDevice(id: "ipad-1", name: "iPad Pro", isIPad: true)])
        let suspendingCapturer = SuspendingRegionCapturer()
        let hotkey = SimulatedHotkeyAdapter()
        let wheel = SimulatedLaunchWheelPresenter()
        let stage = SimulatedStagePresenter()

        let controller = SketchSessionController(
            markup: markup,
            capturer: suspendingCapturer,
            hotkey: hotkey,
            clipboard: clipboard,
            settings: settings,
            wheel: wheel,
            stage: stage
        )

        let captureSessionTask = Task { @MainActor in
            await controller.startSession(from: .regionCapture)
        }
        await SessionTestRig.waitUntil { suspendingCapturer.isWaiting }

        guard case .capturingRegion = controller.phase else {
            Issue.record("Expected .capturingRegion while capture is in flight")
            return
        }

        // Preempt with a blank sheet session
        await controller.startSession(from: .blankSheet)
        await captureSessionTask.value

        #expect(suspendingCapturer.wasCancelled == true)
        guard case .drawing(.blankSheet, _, _) = controller.phase else {
            Issue.record("Expected .drawing(.blankSheet) after preempting region capture, got \(controller.phase)")
            return
        }
        #expect(stage.visibility == .live)
    }

    @Test("refreshDevices updates live Stage device list when a new iPad comes online mid-session")
    func refreshDevicesUpdatesLiveStageAndAllowsImmediateSelection() async {
        let rig = SessionTestRig(devices: [
            TargetDevice(id: "iphone-1", name: "iPhone", isIPad: false),
        ])
        defer { rig.cleanup() }

        await rig.controller.startSession(from: .blankSheet)
        #expect(rig.stage.latestLive?.devices.map(\.id) == ["iphone-1"])

        // New iPad comes online after session began
        let newlyOnlineIPad = TargetDevice(id: "ipad-new", name: "Studio iPad", isIPad: true)
        rig.markup.devices.append(newlyOnlineIPad)

        await rig.controller.handleStageAction(.refreshDevices)
        #expect(rig.stage.latestLive?.devices.map(\.id) == ["iphone-1", "ipad-new"])

        // User picks the newly discovered iPad immediately
        await rig.controller.handleStageAction(.selectDevice("ipad-new"))
        #expect(rig.markup.switchDeviceCalls == ["ipad-new"])
        guard case let .drawing(_, activeDevice, _) = rig.controller.phase else {
            Issue.record("Expected .drawing on newly selected iPad")
            return
        }
        #expect(activeDevice == newlyOnlineIPad)
    }

    // MARK: - Slice 8: Device Switching, Manual Fallback, Finish From Mac & Disconnect

    @Test("Switching device updates active device, refreshes Stage, and persists defaultDeviceID for future sessions")
    func switchingDevicePersistsDefaultDeviceID() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        let screenshot = try SessionTestRig.makeSolidImage(width: 120, height: 80, red: 0.2, green: 0.2, blue: 0.2)
        rig.capturer.enqueue(image: screenshot)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)
        #expect(rig.settings.settings.defaultDeviceID == nil)

        // Switch from auto-selected iPad to iPhone
        await rig.controller.handleStageAction(.selectDevice("iphone-1"))

        #expect(rig.markup.switchDeviceCalls == ["iphone-1"])
        #expect(rig.settings.settings.defaultDeviceID == "iphone-1")
        guard case let .drawing(_, activeDevice, mode) = rig.controller.phase else {
            Issue.record("Expected .drawing after device switch")
            return
        }
        #expect(activeDevice?.id == "iphone-1")
        #expect(mode == .automated(activeDevice: activeDevice))
        #expect(rig.stage.latestLive?.mode == .automated(activeDevice: activeDevice))

        // Next session automatically prefers the newly remembered iPhone
        await rig.controller.startSession(from: .regionCapture)
        #expect(rig.markup.beginCalls.last?.preferredDeviceID == "iphone-1")
        guard case let .drawing(_, nextDevice, _) = rig.controller.phase else {
            Issue.record("Expected .drawing for second session")
            return
        }
        #expect(nextDevice?.id == "iphone-1")
    }

    @Test("deviceConnected arriving while Launch Wheel is open updates Stage immediately and survives wheel cancellation")
    func deviceConnectedWhileLaunchWheelOpenPersistsAfterWheelCancel() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        await rig.controller.startSession(from: .blankSheet)
        guard case let .drawing(_, activeDevice, .automated(device, false)) = rig.controller.phase else {
            Issue.record("Expected initial connecting .drawing phase, got \(rig.controller.phase)")
            return
        }
        #expect(activeDevice?.id == "ipad-1")
        #expect(device?.id == "ipad-1")

        // Open Launch Wheel while device is still connecting
        rig.hotkey.simulatePress(at: CGPoint(x: 320, y: 240))
        await SessionTestRig.waitUntil { rig.wheel.isPresenting }
        guard case .pickingOrigin = rig.controller.phase else {
            Issue.record("Expected .pickingOrigin while wheel is open, got \(rig.controller.phase)")
            return
        }

        // Device connects while wheel overlay is active
        rig.markup.simulateDeviceConnected()
        #expect(rig.stage.latestLive?.mode == .automated(activeDevice: device, isConnected: true))

        // Cancel Launch Wheel -> must restore updated connected phase, NOT stale isConnected: false
        rig.wheel.completeSelection(nil)
        await SessionTestRig.waitUntil {
            if case .drawing = rig.controller.phase { return true }
            return false
        }

        guard case let .drawing(_, restoredDevice, restoredMode) = rig.controller.phase else {
            Issue.record("Expected restored .drawing phase after wheel cancel, got \(rig.controller.phase)")
            return
        }
        #expect(restoredDevice?.id == "ipad-1")
        #expect(restoredMode == .automated(activeDevice: device, isConnected: true))
        #expect(rig.stage.latestLive?.mode == .automated(activeDevice: device, isConnected: true))
    }

    @Test("Switching device preserves synchronous connected state returned by MarkupDriver")
    func switchingDevicePreservesSynchronousConnectedState() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        await rig.controller.startSession(from: .blankSheet)
        rig.markup.connectsSynchronouslyOnSwitch = true

        await rig.controller.handleStageAction(.selectDevice("iphone-1"))

        guard case let .drawing(_, activeDevice, mode) = rig.controller.phase else {
            Issue.record("Expected .drawing after synchronous device switch, got \(rig.controller.phase)")
            return
        }
        #expect(activeDevice?.id == "iphone-1")
        #expect(mode == .automated(activeDevice: activeDevice, isConnected: true))
        #expect(rig.stage.latestLive?.mode == .automated(activeDevice: activeDevice, isConnected: true))
    }

    @Test("Manual toolbar fallback connection mode propagates to phase and Stage without crashing")
    func manualToolbarFallbackPropagatesToStage() async throws {
        let reason = "AKSidecarController selector missing on this OS"
        let rig = SessionTestRig(connectionMode: .manualToolbarFallback(reason: reason))
        defer { rig.cleanup() }

        let screenshot = try SessionTestRig.makeSolidImage(width: 100, height: 100, red: 0.5, green: 0.5, blue: 0.5)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)

        guard case let .drawing(_, activeDevice, mode) = rig.controller.phase else {
            Issue.record("Expected .drawing in fallback mode, got \(rig.controller.phase)")
            return
        }
        #expect(activeDevice == nil)
        #expect(mode == .manualToolbarFallback(reason: reason))
        #expect(rig.stage.visibility == .live)
        #expect(rig.stage.latestLive?.mode == .manualToolbarFallback(reason: reason))
    }

    @Test("finishFromMac exports current canvas, finalizes artwork, writes clipboard, and preserves archivedModel")
    func finishFromMacTriggersFullCompletionPipeline() async throws {
        let rig = SessionTestRig(autoSaveEnabled: true)
        defer { rig.cleanup() }

        await rig.controller.startSession(from: .blankSheet)
        let exportedImage = try SessionTestRig.drawStroke(
            onto: rig.markup.beginCalls[0].basePNG,
            topLeftRect: CGRect(x: 400, y: 300, width: 90, height: 70)
        )
        let exportedModel = Data("mac-finish-archived-model".utf8)
        rig.markup.exportedImage = exportedImage
        rig.markup.exportedArchivedModel = exportedModel

        await rig.controller.handleStageAction(.finishFromMac)

        #expect(rig.markup.isSessionActive == false)
        guard case let .completed(artwork, isCropped, savedURL) = rig.controller.phase else {
            Issue.record("Expected .completed after finishFromMac, got \(rig.controller.phase)")
            return
        }
        #expect(artwork.canToggleCrop == true)
        #expect(isCropped == true)
        #expect(savedURL != nil)
        #expect(rig.stage.visibility == .completed)

        let clip = try #require(rig.clipboard.readImage())
        #expect(clip.width == artwork.croppedImage.width)
        #expect(clip.height == artwork.croppedImage.height)

        // Resuming after finishFromMac preserves the exported archivedModel
        await rig.controller.handleStageAction(.resumeSketch)
        #expect(rig.markup.beginCalls.count == 2)
        #expect(rig.markup.beginCalls[1].archivedModel == exportedModel)
    }

    @Test("Device disconnect during drawing shows error on Stage while preserving pre-session clipboard snapshot")
    func deviceDisconnectSurfacesErrorAndPreservesClipboardSnapshot() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        rig.putTextOnClipboard("safe-clipboard-before-disconnect")

        let screenshot = try SessionTestRig.makeSolidImage(width: 130, height: 90, red: 0.2, green: 0.3, blue: 0.4)
        rig.capturer.enqueue(image: screenshot)

        // Round 1 completes (overwriting clipboard with artwork) -> user clicks 补两笔 -> iPad disconnects
        await rig.controller.startSession(from: .regionCapture)
        rig.markup.simulateRemoteCompleted(image: screenshot, archivedModel: nil)
        await rig.controller.handleStageAction(.resumeSketch)

        rig.markup.simulateDisconnect(reason: "iPad Pro disconnected")

        #expect(rig.markup.isSessionActive == false)
        guard case let .failed(message) = rig.controller.phase else {
            Issue.record("Expected .failed after disconnect, got \(rig.controller.phase)")
            return
        }
        #expect(message == "iPad Pro disconnected")
        #expect(rig.stage.visibility == .error("iPad Pro disconnected"))
        #expect(rig.stage.latestErrorCanDiscard == true)

        // Discarding from the error state STILL restores the pre-session clipboard snapshot!
        await rig.controller.handleStageAction(.discard)
        guard case .idle = rig.controller.phase else {
            Issue.record("Expected .idle after discard from error state")
            return
        }
        #expect(rig.stage.visibility == .hidden)
        #expect(rig.pasteboard.string(forType: .string) == "safe-clipboard-before-disconnect")
    }

    @Test("Closing while drawing ends active markup session, hides Stage, and leaves pre-session clipboard untouched")
    func closeWhileDrawingEndsMarkupAndLeavesClipboardUntouched() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        rig.putTextOnClipboard("untouched-during-live-close")
        await rig.controller.startSession(from: .blankSheet)
        #expect(rig.markup.isSessionActive == true)

        await rig.controller.handleStageAction(.close)

        #expect(rig.markup.isSessionActive == false)
        #expect(rig.markup.endSessionCount == 1)
        #expect(rig.stage.visibility == .hidden)
        guard case .idle = rig.controller.phase else {
            Issue.record("Expected .idle after closing live session")
            return
        }
        #expect(rig.pasteboard.string(forType: .string) == "untouched-during-live-close")
    }

    @Test("Default sheet tone setting controls dispatched blank sheet background and auto-crop behavior")
    func defaultToneSettingProducesMatchingBlankSheet() async throws {
        let rig = SessionTestRig(defaultTone: .pureBlack)
        defer { rig.cleanup() }

        await rig.controller.startSession(from: .blankSheet)
        let brightStroke = try SessionTestRig.drawStroke(
            onto: rig.markup.beginCalls[0].basePNG,
            topLeftRect: CGRect(x: 700, y: 500, width: 80, height: 50),
            red: 1,
            green: 0.9,
            blue: 0.2
        )
        rig.markup.simulateRemoteCompleted(image: brightStroke, archivedModel: nil)

        guard case let .completed(artwork, isCropped, _) = rig.controller.phase else {
            Issue.record("Expected .completed for pureBlack sheet")
            return
        }
        #expect(artwork.canToggleCrop == true)
        #expect(isCropped == true)
        #expect(artwork.resumeBase.sheetTone == .pureBlack)
    }

    @Test("Markup driver startup error transitions cleanly to failed and Close resets to idle")
    func markupBeginFailureTransitionsToFailedAndCloseResetsToIdle() async {
        let pasteboard = NSPasteboard.withUniqueName()
        let clipboard = ClipboardVault(pasteboard: pasteboard)
        let suiteName = "com.yangyuxuan.padraw.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        let failingMarkup = FailingBeginMarkupDriver()
        let capturer = SimulatedScreenCaptureAdapter()
        let hotkey = SimulatedHotkeyAdapter()
        let wheel = SimulatedLaunchWheelPresenter()
        let stage = SimulatedStagePresenter()

        let controller = SketchSessionController(
            markup: failingMarkup,
            capturer: capturer,
            hotkey: hotkey,
            clipboard: clipboard,
            settings: settings,
            wheel: wheel,
            stage: stage
        )

        await controller.startSession(from: .blankSheet)
        guard case let .failed(message) = controller.phase else {
            Issue.record("Expected .failed when beginSession throws, got \(controller.phase)")
            return
        }
        #expect(!message.isEmpty)
        #expect(stage.visibility == .error(message))

        await controller.handleStageAction(.close)
        guard case .idle = controller.phase else {
            Issue.record("Expected .idle after closing failed Stage")
            return
        }
        #expect(stage.visibility == .hidden)
    }

    @Test("RegionCaptureError permission failures pass typed openScreenRecordingSettings recovery to Stage")
    func regionCapturePermissionErrorPassesTypedRecovery() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        rig.capturer.enqueue(error: RegionCaptureError.screenRecordingPermissionRequired)
        await rig.controller.startSession(from: .regionCapture)
        #expect(rig.stage.latestErrorRecovery == .openScreenRecordingSettings)

        rig.capturer.enqueue(error: RegionCaptureError.imageDecodingFailed)
        await rig.controller.startSession(from: .regionCapture)
        #expect(rig.stage.latestErrorRecovery == .none)
    }

    @Test("Cancelling region capture launched from Launch Wheel over an active Stage hides the Stage cleanly")
    func wheelRegionCaptureCancelHidesPreviousStage() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }
        let capturer = SuspendingRegionCapturer()
        let controller = SketchSessionController(
            markup: rig.markup,
            capturer: capturer,
            hotkey: rig.hotkey,
            clipboard: rig.clipboard,
            archive: rig.archive,
            settings: rig.settings,
            wheel: rig.wheel,
            stage: rig.stage
        )

        await controller.startSession(from: .blankSheet)
        #expect(rig.stage.isVisible)

        controller.handleHotkey(.pressed(cursorScreenPoint: .zero))
        await SessionTestRig.waitUntil { rig.wheel.isPresenting }

        rig.wheel.completeSelection(.regionCapture)
        await SessionTestRig.waitUntil { capturer.isWaiting }

        capturer.finish(with: nil)
        await SessionTestRig.waitUntil {
            if case .idle = controller.phase { return true }
            return false
        }

        #expect(rig.stage.visibility == .hidden)
        #expect(!rig.stage.isVisible)
        #expect(!rig.wheel.isPresenting)
    }

    @Test("Completing region capture while Launch Wheel is open dismisses the wheel before entering drawing")
    func regionCaptureCompletionDismissesOverlaidWheel() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }
        let capturer = SuspendingRegionCapturer()
        let controller = SketchSessionController(
            markup: rig.markup,
            capturer: capturer,
            hotkey: rig.hotkey,
            clipboard: rig.clipboard,
            archive: rig.archive,
            settings: rig.settings,
            wheel: rig.wheel,
            stage: rig.stage
        )

        let startTask = Task { await controller.startSession(from: .regionCapture) }
        await SessionTestRig.waitUntil { capturer.isWaiting }

        controller.handleHotkey(.pressed(cursorScreenPoint: .zero))
        await SessionTestRig.waitUntil { rig.wheel.isPresenting }

        let image = try SessionTestRig.makeSolidImage(width: 64, height: 64, red: 0.2, green: 0.4, blue: 0.8)
        capturer.finish(with: image)
        await startTask.value

        guard case .drawing(.regionCapture, _, _) = controller.phase else {
            Issue.record("Expected .drawing(.regionCapture), got \(controller.phase)")
            return
        }
        #expect(!rig.wheel.isPresenting)
        #expect(rig.stage.isVisible)
    }

    @Test("Synchronous events published during availableDevices() in beginSession and switchDevice are never overwritten")
    func reentrantEventsDuringAvailableDevicesArePreserved() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }
        let deviceA = TargetDevice(id: "ipad-a", name: "iPad A", isIPad: true)
        let deviceB = TargetDevice(id: "ipad-b", name: "iPad B", isIPad: true)
        let driver = ReentrantDevicesMarkupDriver(devices: [deviceA, deviceB])
        let controller = SketchSessionController(
            markup: driver,
            capturer: rig.capturer,
            hotkey: rig.hotkey,
            clipboard: rig.clipboard,
            archive: rig.archive,
            settings: rig.settings,
            wheel: rig.wheel,
            stage: rig.stage
        )

        // 1. beginSession: availableDevices() synchronously emits .deviceConnected -> must end drawing with isConnected == true
        driver.onEnumerateDevices = { emit in
            emit(.deviceConnected)
        }
        await controller.startSession(from: .blankSheet)
        guard case let .drawing(_, _, .automated(active1, isConnected1)) = controller.phase else {
            Issue.record("Expected .drawing(.automated), got \(controller.phase)")
            return
        }
        #expect(active1?.id == deviceA.id)
        #expect(isConnected1 == true)
        #expect(rig.stage.visibility == .live)
        #expect(rig.stage.latestLive?.mode == .automated(activeDevice: deviceA, isConnected: true))

        // 2. selectDevice(B): availableDevices() synchronously emits .deviceConnected then .deviceDisconnected -> must stay .failed with markup ended
        driver.onEnumerateDevices = { emit in
            emit(.deviceConnected)
            emit(.deviceDisconnected("设备意外断开"))
        }
        await controller.handleStageAction(.selectDevice(deviceB.id))
        guard case let .failed(message) = controller.phase else {
            Issue.record("Expected .failed, got \(controller.phase)")
            return
        }
        #expect(message == "设备意外断开")
        #expect(driver.endSessionCount == 1)
        #expect(rig.stage.visibility == .error("设备意外断开"))
    }

    @Test("Switch error and Mac finish never overwrite an already-delivered remote completion or disconnect")
    func switchErrorAndMacFinishPreserveReentrantTerminalEvents() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }
        let deviceA = TargetDevice(id: "ipad-a", name: "iPad A", isIPad: true)
        let deviceB = TargetDevice(id: "ipad-b", name: "iPad B", isIPad: true)
        let driver = ReentrantDevicesMarkupDriver(devices: [deviceA, deviceB])
        let controller = SketchSessionController(
            markup: driver,
            capturer: rig.capturer,
            hotkey: rig.hotkey,
            clipboard: rig.clipboard,
            archive: rig.archive,
            settings: rig.settings,
            wheel: rig.wheel,
            stage: rig.stage
        )

        // 1. switchDevice fires synchronous disconnect before throwing sessionNotActive -> original disconnect message preserved
        await controller.startSession(from: .blankSheet)
        driver.onSwitchDevice = { emit in
            emit(.deviceDisconnected("目标设备连接意外断开"))
            throw MarkupDriverError.sessionNotActive
        }
        await controller.handleStageAction(.selectDevice(deviceB.id))
        guard case let .failed(msg1) = controller.phase else {
            Issue.record("Expected .failed, got \(controller.phase)")
            return
        }
        #expect(msg1 == "目标设备连接意外断开")

        // 2. finishFromMac: exportCurrentImage fires synchronous remoteCompleted -> does NOT complete or autosave twice
        rig.settings.settings.autoSaveEnabled = true
        await controller.startSession(from: .blankSheet)
        let img = try SessionTestRig.makeSolidImage(width: 64, height: 64, red: 0.9, green: 0.3, blue: 0.2)
        driver.onExportCurrentImage = { emit in
            emit(.remoteCompleted(img, archivedModel: nil))
            return (img, nil)
        }
        await controller.handleStageAction(.finishFromMac)
        guard case .completed = controller.phase else {
            Issue.record("Expected .completed, got \(controller.phase)")
            return
        }
        let savedFiles = try FileManager.default.contentsOfDirectory(
            at: rig.settings.archiveFolderURL,
            includingPropertiesForKeys: nil
        )
        #expect(savedFiles.count == 1)
    }
}

@MainActor
private final class ReentrantDevicesMarkupDriver: MarkupDriver {
    let devices: [TargetDevice]
    private var eventHandler: (@MainActor (MarkupSessionEvent) -> Void)?
    private(set) var endSessionCount = 0
    var onEnumerateDevices: ((@MainActor (MarkupSessionEvent) -> Void) -> Void)?
    var onSwitchDevice: ((@MainActor (MarkupSessionEvent) -> Void) throws -> Void)?
    var onExportCurrentImage: ((@MainActor (MarkupSessionEvent) -> Void) throws -> (CGImage, Data?))?

    init(devices: [TargetDevice]) {
        self.devices = devices
    }

    func availableDevices() -> [TargetDevice] {
        if let hook = onEnumerateDevices, let handler = eventHandler {
            onEnumerateDevices = nil
            hook(handler)
        }
        return devices
    }

    func beginSession(
        basePNG _: Data,
        archivedModel _: Data?,
        preferredDeviceID: TargetDevice.ID?,
        onEvent: @escaping @MainActor (MarkupSessionEvent) -> Void
    ) throws -> (canvasView: NSView, mode: MarkupConnectionMode) {
        eventHandler = onEvent
        let chosen = TargetDevice.selectPreferred(from: devices, preferredID: preferredDeviceID)
        return (canvasView: NSView(), mode: .automated(activeDevice: chosen, isConnected: false))
    }

    @discardableResult
    func switchDevice(to deviceID: TargetDevice.ID) throws -> MarkupConnectionMode {
        if let hook = onSwitchDevice, let handler = eventHandler {
            onSwitchDevice = nil
            try hook(handler)
        }
        let chosen = devices.first(where: { $0.id == deviceID })
        return .automated(activeDevice: chosen, isConnected: false)
    }

    func exportCurrentImage() throws -> (image: CGImage, archivedModel: Data?) {
        if let hook = onExportCurrentImage, let handler = eventHandler {
            onExportCurrentImage = nil
            return try hook(handler)
        }
        throw MarkupDriverError.sessionNotActive
    }

    func endSession() {
        endSessionCount += 1
        eventHandler = nil
    }
}

@MainActor
private final class FailingBeginMarkupDriver: MarkupDriver {
    func availableDevices() -> [TargetDevice] { [] }

    func beginSession(
        basePNG _: Data,
        archivedModel _: Data?,
        preferredDeviceID _: TargetDevice.ID?,
        onEvent _: @escaping @MainActor (MarkupSessionEvent) -> Void
    ) throws -> (canvasView: NSView, mode: MarkupConnectionMode) {
        throw MarkupDriverError.markupFrameworkUnavailable("MarkupUI unavailable")
    }

    @discardableResult
    func switchDevice(to _: TargetDevice.ID) throws -> MarkupConnectionMode {
        .automated(activeDevice: nil)
    }

    func exportCurrentImage() throws -> (image: CGImage, archivedModel: Data?) {
        throw MarkupDriverError.sessionNotActive
    }

    func endSession() {}
}

@MainActor
private final class DelayedCallbackMarkupDriver: MarkupDriver {
    private(set) var capturedHandlers: [@MainActor (MarkupSessionEvent) -> Void] = []
    private(set) var endSessionCount = 0

    func availableDevices() -> [TargetDevice] {
        [TargetDevice(id: "ipad-1", name: "iPad Pro", isIPad: true)]
    }

    func beginSession(
        basePNG _: Data,
        archivedModel _: Data?,
        preferredDeviceID _: TargetDevice.ID?,
        onEvent: @escaping @MainActor (MarkupSessionEvent) -> Void
    ) throws -> (canvasView: NSView, mode: MarkupConnectionMode) {
        capturedHandlers.append(onEvent)
        return (canvasView: NSView(), mode: .automated(activeDevice: availableDevices().first))
    }

    @discardableResult
    func switchDevice(to deviceID: TargetDevice.ID) throws -> MarkupConnectionMode {
        .automated(activeDevice: availableDevices().first(where: { $0.id == deviceID }))
    }

    func exportCurrentImage() throws -> (image: CGImage, archivedModel: Data?) {
        throw MarkupDriverError.sessionNotActive
    }

    func endSession() {
        endSessionCount += 1
    }
}

@MainActor
private final class SuspendingRegionCapturer: RegionCapturer {
    private(set) var isWaiting = false
    private(set) var wasCancelled = false
    private var continuation: CheckedContinuation<CGImage?, any Error>?

    func captureInteractiveRegion() async throws -> CGImage? {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.isWaiting = true
                self.continuation = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.wasCancelled = true
                self.isWaiting = false
                let pending = self.continuation
                self.continuation = nil
                pending?.resume(throwing: CancellationError())
            }
        }
    }

    func finish(with image: CGImage?) {
        isWaiting = false
        let pending = continuation
        continuation = nil
        pending?.resume(returning: image)
    }
}
