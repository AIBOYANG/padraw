import CoreGraphics
@testable import LaunchWheelUI
import PadrawDesign
import PadrawModels
import Testing

@MainActor
private final class RecordingWheelPanel: LaunchWheelPanelControlling {
    var isCurrentlyVisible = false
    private(set) var presentCount = 0
    private(set) var beginExitPassThroughCount = 0
    private(set) var finishOrderOutCount = 0
    private(set) var events: [String] = []
    private(set) var callbacks: LaunchWheelPanelCallbacks?
    var forcedCenter: CGPoint?

    func present(around cursorScreenPoint: CGPoint, callbacks: LaunchWheelPanelCallbacks) -> CGPoint {
        presentCount += 1
        isCurrentlyVisible = true
        self.callbacks = callbacks
        events.append("present")
        return forcedCenter ?? cursorScreenPoint
    }

    func beginExitPassThrough() {
        beginExitPassThroughCount += 1
        callbacks = nil
        events.append("beginExitPassThrough")
    }

    func finishOrderOut() {
        finishOrderOutCount += 1
        isCurrentlyVisible = false
        callbacks = nil
        events.append("finishOrderOut")
    }
}

@MainActor
private final class ControlledSleepGate {
    private var pending: [(duration: Duration, continuation: CheckedContinuation<Void, any Error>)] = []
    private(set) var requestedDurations: [Duration] = []

    var pendingCount: Int { pending.count }

    func sleep(_ duration: Duration) async throws {
        requestedDurations.append(duration)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                pending.append((duration, continuation))
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelAll()
            }
        }
    }

    func releaseNext() {
        guard !pending.isEmpty else { return }
        let entry = pending.removeFirst()
        entry.continuation.resume()
    }

    func cancelAll() {
        let items = pending
        pending.removeAll()
        for item in items {
            item.continuation.resume(throwing: CancellationError())
        }
    }
}

@MainActor
struct LaunchWheelLifecycleTests {
    private func makePresenter(
        panel: RecordingWheelPanel,
        sleepGate: ControlledSleepGate,
        haptics: @escaping (PadrawHapticKind) -> Void = { _ in },
        reduceMotion: @escaping () -> Bool = { false }
    ) -> LaunchWheelPresenter {
        LaunchWheelPresenter(
            panelFactory: { _ in panel },
            sleepDuration: { try await sleepGate.sleep($0) },
            hapticHandler: haptics,
            reduceMotionProvider: reduceMotion
        )
    }

    private func waitUntil(
        maxAttempts: Int = 200,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ condition: () -> Bool
    ) async {
        for _ in 0 ..< maxAttempts {
            if condition() { return }
            await Task.yield()
        }
        Issue.record("Timed out waiting for condition after \(maxAttempts) yields", sourceLocation: sourceLocation)
    }

    @Test("Region capture orders panel out cleanly BEFORE resuming continuation to prevent screencapture ghost")
    func regionCaptureOrdersOutBeforeResume() async {
        let panel = RecordingWheelPanel()
        let sleepGate = ControlledSleepGate()
        var recordedHaptics: [PadrawHapticKind] = []
        let presenter = makePresenter(
            panel: panel,
            sleepGate: sleepGate,
            haptics: { recordedHaptics.append($0) }
        )

        let center = CGPoint(x: 500, y: 500)
        var resolvedOrigin: SketchOrigin?
        var resolvedEventsSnapshot: [String] = []

        let pickTask = Task { @MainActor in
            let origin = await presenter.pickOrigin(around: center, hasClipboardImage: true)
            resolvedOrigin = origin
            resolvedEventsSnapshot = panel.events
            return origin
        }

        await waitUntil { presenter.displayState.presentationPhase == .visible }
        #expect(presenter.displayState.presentationPhase == .visible)

        // Move into bottom-right (.regionCapture) and release hotkey
        let regionPoint = CGPoint(x: center.x + 80, y: center.y - 45)
        panel.callbacks?.onPointerMoved(regionPoint)
        presenter.handleHotkeyReleased(at: regionPoint)
        await waitUntil { sleepGate.pendingCount == 1 }

        // Must be in committing(.regionCapture) with pass-through active, NOT yet resumed, NOT yet ordered out
        #expect(presenter.displayState.presentationPhase == .committing(.regionCapture))
        #expect(panel.beginExitPassThroughCount == 1)
        #expect(panel.finishOrderOutCount == 0)
        #expect(resolvedOrigin == nil)
        #expect(sleepGate.requestedDurations == [.milliseconds(80)])

        // Release the 80ms fade-out gate -> finishOrderOut runs BEFORE continuation resumes
        sleepGate.releaseNext()
        let result = await pickTask.value

        #expect(result == .regionCapture)
        #expect(panel.finishOrderOutCount == 1)
        #expect(!panel.isCurrentlyVisible)
        #expect(resolvedEventsSnapshot == ["present", "beginExitPassThrough", "finishOrderOut"])
        #expect(recordedHaptics == [.sectorCrossing, .confirm])
    }

    @Test("Blank sheet and clipboard commits resume immediately while confirm-pulse exit finishes asynchronously")
    func blankSheetResumesImmediatelyBeforeOrderOut() async {
        let panel = RecordingWheelPanel()
        let sleepGate = ControlledSleepGate()
        let presenter = makePresenter(panel: panel, sleepGate: sleepGate)

        let center = CGPoint(x: 500, y: 500)
        let pickTask = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: true)
        }

        await waitUntil { presenter.displayState.presentationPhase == .visible }

        // Move up into .blankSheet (AppKit +Y is up) and release
        let topPoint = CGPoint(x: center.x, y: center.y + 80)
        panel.callbacks?.onPointerMoved(topPoint)
        presenter.handleHotkeyReleased(at: topPoint)

        // Continuation must resolve immediately without waiting for the 110ms exit sleep
        let result = await pickTask.value
        #expect(result == .blankSheet)
        #expect(panel.beginExitPassThroughCount == 1)
        #expect(panel.finishOrderOutCount == 0)
        #expect(panel.isCurrentlyVisible)
        #expect(presenter.displayState.presentationPhase == .committing(.blankSheet))

        // Wait for the async exitTask to enter the sleep gate before asserting durations
        await waitUntil { sleepGate.pendingCount == 1 }
        #expect(sleepGate.requestedDurations == [.milliseconds(110)])

        // Once the exit animation finishes, panel orders out cleanly
        sleepGate.releaseNext()
        await waitUntil { panel.finishOrderOutCount == 1 }
        #expect(panel.finishOrderOutCount == 1)
        #expect(!panel.isCurrentlyVisible)
    }

    @Test("Re-invoking pickOrigin during user-cancel exit cancels pending orderOut and re-expands from current frame")
    func interruptibleReentryCancelsPendingOrderOut() async {
        let panel = RecordingWheelPanel()
        let sleepGate = ControlledSleepGate()
        let presenter = makePresenter(
            panel: panel,
            sleepGate: sleepGate
        )

        let firstCenter = CGPoint(x: 400, y: 400)
        let firstTask = Task { @MainActor in
            await presenter.pickOrigin(around: firstCenter, hasClipboardImage: true, style: .liquidGlass)
        }

        await waitUntil { presenter.displayState.presentationPhase == .visible }
        let genAfterFirstPresent = presenter.presentationGeneration

        // User-initiated Esc -> starts animated cancelling exit (keeps wheelTask alive until ordered out so preemption can still dismiss synchronously)
        panel.callbacks?.onEscape()
        await waitUntil { sleepGate.pendingCount == 1 }
        #expect(panel.isCurrentlyVisible)
        #expect(panel.finishOrderOutCount == 0)
        #expect(presenter.displayState.presentationPhase == .cancelling)
        #expect(presenter.presentationGeneration > genAfterFirstPresent)
        let genDuringExit = presenter.presentationGeneration

        // User immediately presses Option+Space again mid-exit!
        let secondCenter = CGPoint(x: 420, y: 420)
        let secondTask = Task { @MainActor in
            await presenter.pickOrigin(around: secondCenter, hasClipboardImage: false, style: .floatingPetals)
        }

        await waitUntil { panel.presentCount == 2 }
        #expect(await firstTask.value == nil)
        // Generation incremented, panel re-presented, immediately re-expanded to .visible without orderOut
        #expect(presenter.presentationGeneration > genDuringExit)
        #expect(presenter.displayState.activeStyle == .floatingPetals)
        #expect(presenter.displayState.presentationPhase == .visible)
        #expect(panel.presentCount == 2)
        #expect(panel.finishOrderOutCount == 0)

        // Even after old sleep wakes/cancels, stale exit task must NEVER orderOut the new wheel
        sleepGate.releaseNext()
        await Task.yield()
        await Task.yield()
        #expect(panel.finishOrderOutCount == 0)
        #expect(panel.isCurrentlyVisible)

        // Finish second pick cleanly
        let topPoint = CGPoint(x: secondCenter.x, y: secondCenter.y + 80)
        panel.callbacks?.onPointerMoved(topPoint)
        presenter.handleHotkeyReleased(at: topPoint)
        #expect(await secondTask.value == .blankSheet)
    }

    @Test("External dismiss synchronously orders out panel from sticky and mid-fade states so quick-start capture never sees a ghost")
    func externalDismissOrdersOutSynchronously() async {
        let panel = RecordingWheelPanel()
        let sleepGate = ControlledSleepGate()
        let presenter = makePresenter(panel: panel, sleepGate: sleepGate)

        let center = CGPoint(x: 500, y: 500)
        let firstTask = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: true)
        }
        await waitUntil { presenter.displayState.presentationPhase == .visible }

        // Enter sticky mode, then call external dismiss() (as MenuBar quick-start regionCapture does)
        presenter.handleHotkeyReleased(at: center)
        #expect(presenter.displayState.isSticky)
        presenter.dismiss()

        // Must be ordered out synchronously BEFORE returning
        #expect(!panel.isCurrentlyVisible)
        #expect(panel.finishOrderOutCount == 1)
        #expect(await firstTask.value == nil)

        // Now start a second wheel, trigger animated Esc cancel (mid-fade), then call external dismiss()
        let secondTask = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: true)
        }
        await waitUntil { presenter.displayState.presentationPhase == .visible }
        panel.callbacks?.onEscape()
        await waitUntil { sleepGate.pendingCount == 1 }
        #expect(panel.isCurrentlyVisible)

        // External dismiss during Esc fade orders out synchronously and resolves the awaiting pick
        presenter.dismiss()
        #expect(!panel.isCurrentlyVisible)
        #expect(panel.finishOrderOutCount == 2)
        #expect(await secondTask.value == nil)
    }

    @Test("Pre-cancelled re-entrant pickOrigin never orphans an active wheel or cancels an in-flight orderOut")
    func preCancelledReentrantPickNeverOrphansPanel() async {
        let panel = RecordingWheelPanel()
        let sleepGate = ControlledSleepGate()
        let presenter = makePresenter(panel: panel, sleepGate: sleepGate)

        let center = CGPoint(x: 500, y: 500)
        let activeTask = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: true)
        }
        await waitUntil { presenter.displayState.presentationPhase == .visible }

        // Spawn a second pickOrigin task and cancel it BEFORE it runs
        let cancelledTask = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: true)
        }
        cancelledTask.cancel()
        #expect(await cancelledTask.value == nil)

        // The original active wheel must remain fully responsive and dismissible
        #expect(panel.isCurrentlyVisible)
        presenter.dismiss()
        #expect(!panel.isCurrentlyVisible)
        #expect(await activeTask.value == nil)

        // Also test during an in-flight animated exit: pre-cancelled pick must not steal finishOrderOut
        let thirdTask = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: true)
        }
        await waitUntil { presenter.displayState.presentationPhase == .visible }
        panel.callbacks?.onEscape()
        await waitUntil { sleepGate.pendingCount == 1 }
        #expect(panel.isCurrentlyVisible)

        let cancelledDuringExit = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: true)
        }
        cancelledDuringExit.cancel()
        #expect(await cancelledDuringExit.value == nil)

        sleepGate.releaseNext()
        #expect(await thirdTask.value == nil)
        #expect(!panel.isCurrentlyVisible)
    }

    @Test("Sticky mode tracks dead zone hover, pointer angle, sector crossing haptics, and disabled clipboard reject")
    func stickyModeHapticsAndDisabledClipboardFeedback() async {
        let panel = RecordingWheelPanel()
        let sleepGate = ControlledSleepGate()
        var recordedHaptics: [PadrawHapticKind] = []
        let presenter = makePresenter(
            panel: panel,
            sleepGate: sleepGate,
            haptics: { recordedHaptics.append($0) }
        )

        let center = CGPoint(x: 600, y: 600)
        let pickTask = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: false, style: .floatingPetals)
        }

        await waitUntil { presenter.displayState.presentationPhase == .visible }
        #expect(presenter.displayState.activeStyle == .floatingPetals)

        // Tap inside dead zone -> sticky mode
        presenter.handleHotkeyReleased(at: center)
        #expect(presenter.displayState.isSticky)
        #expect(presenter.displayState.isHoveringDeadZone)
        #expect(presenter.displayState.pointerState.angleRadians == nil)
        #expect(recordedHaptics.isEmpty)

        // Move straight up into .blankSheet -> SwiftUI angle is -pi/2, triggers one .sectorCrossing
        panel.callbacks?.onPointerMoved(CGPoint(x: center.x, y: center.y + 70))
        #expect(presenter.displayState.hoveredSector == .blankSheet)
        #expect(!presenter.displayState.isHoveringDeadZone)
        if let angle = presenter.displayState.pointerState.angleRadians {
            #expect(abs(angle - (-.pi / 2)) < 0.01)
        } else {
            Issue.record("Expected non-nil pointerState.angleRadians outside dead zone")
        }
        #expect(recordedHaptics == [.sectorCrossing])

        // Moving within the same sector does NOT re-trigger .sectorCrossing
        panel.callbacks?.onPointerMoved(CGPoint(x: center.x + 8, y: center.y + 78))
        #expect(recordedHaptics == [.sectorCrossing])

        // Moving into disabled clipboard sector clears hoveredSector and sets hoveredDisabledClipboard
        let disabledPoint = CGPoint(x: center.x - 70, y: center.y - 40)
        panel.callbacks?.onPointerMoved(disabledPoint)
        #expect(presenter.displayState.hoveredSector == nil)
        #expect(presenter.displayState.hoveredDisabledClipboard)
        #expect(recordedHaptics == [.sectorCrossing])

        // Clicking disabled clipboard triggers .reject haptic, increments disabledTapTick, and stays sticky
        let tickBefore = presenter.displayState.disabledTapTick
        panel.callbacks?.onLeftClick(disabledPoint)
        #expect(presenter.displayState.disabledTapTick == tickBefore + 1)
        #expect(presenter.displayState.isSticky)
        #expect(recordedHaptics == [.sectorCrossing, .reject])

        // Moving back to dead zone illuminates cancel state
        panel.callbacks?.onPointerMoved(CGPoint(x: center.x + 4, y: center.y + 4))
        #expect(presenter.displayState.isHoveringDeadZone)

        // Clicking center cancels cleanly (orders out before resolving nil)
        panel.callbacks?.onLeftClick(center)
        await waitUntil { sleepGate.pendingCount == 1 }
        sleepGate.releaseNext()
        #expect(await pickTask.value == nil)
        #expect(!panel.isCurrentlyVisible)
    }

    @Test("Dismissing during region capture fade-out resolves nil safely without double resume")
    func dismissDuringRegionCaptureFadeOut() async {
        let panel = RecordingWheelPanel()
        let sleepGate = ControlledSleepGate()
        let presenter = makePresenter(panel: panel, sleepGate: sleepGate)

        let center = CGPoint(x: 500, y: 500)
        let pickTask = Task { @MainActor in
            await presenter.pickOrigin(around: center, hasClipboardImage: true)
        }

        await waitUntil { presenter.displayState.presentationPhase == .visible }

        let regionPoint = CGPoint(x: center.x + 80, y: center.y - 45)
        panel.callbacks?.onPointerMoved(regionPoint)
        presenter.handleHotkeyReleased(at: regionPoint)
        await waitUntil { sleepGate.pendingCount == 1 }

        #expect(presenter.displayState.presentationPhase == .committing(.regionCapture))
        // Preempt during 80ms fade -> orders out synchronously and resolves nil
        presenter.dismiss()

        let result = await pickTask.value
        #expect(result == nil)
        #expect(!panel.isCurrentlyVisible)
        #expect(panel.finishOrderOutCount == 1)
    }
}
