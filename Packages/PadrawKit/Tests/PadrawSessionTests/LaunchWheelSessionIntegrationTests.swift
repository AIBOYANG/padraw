import AppKit
import ContinuityBridge
import CoreGraphics
import Foundation
@testable import LaunchWheelUI
import PadrawDesign
import PadrawModels
import PadrawSession
import PadrawTestSupport
import StageUI
import SystemIO
import Testing

@MainActor
private final class IntegrationWheelPanel: LaunchWheelPanelControlling {
    var isCurrentlyVisible = false
    private(set) var presentCount = 0
    private(set) var finishOrderOutCount = 0
    private(set) var callbacks: LaunchWheelPanelCallbacks?

    func present(around cursorScreenPoint: CGPoint, callbacks: LaunchWheelPanelCallbacks) -> CGPoint {
        presentCount += 1
        isCurrentlyVisible = true
        self.callbacks = callbacks
        return cursorScreenPoint
    }

    func beginExitPassThrough() {
        callbacks = nil
    }

    func finishOrderOut() {
        finishOrderOutCount += 1
        isCurrentlyVisible = false
        callbacks = nil
    }
}

@MainActor
private final class IntegrationSleepGate {
    private var pending: [(Duration, CheckedContinuation<Void, any Error>)] = []

    var pendingCount: Int { pending.count }

    func sleep(_ duration: Duration) async throws {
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
        pending.removeFirst().1.resume()
    }

    func cancelAll() {
        let items = pending
        pending.removeAll()
        for (_, cont) in items {
            cont.resume(throwing: CancellationError())
        }
    }
}

@MainActor
private final class ObservingRegionCapturer: RegionCapturer {
    private let onCapture: @MainActor () -> CGImage?
    private(set) var captureCount = 0

    init(onCapture: @escaping @MainActor () -> CGImage?) {
        self.onCapture = onCapture
    }

    func captureInteractiveRegion() async throws -> CGImage? {
        captureCount += 1
        return onCapture()
    }
}

@Suite("LaunchWheelPresenter + SketchSessionController integration")
@MainActor
struct LaunchWheelSessionIntegrationTests {
    private func waitUntil(
        maxAttempts: Int = 200,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ condition: () -> Bool
    ) async {
        for _ in 0 ..< maxAttempts {
            if condition() { return }
            await Task.yield()
        }
        Issue.record("Timed out waiting for condition", sourceLocation: sourceLocation)
    }

    @Test("Quick-start regionCapture immediately after selecting blankSheet synchronously orders out the fading wheel")
    func quickStartRegionCaptureDismissesPostBlankSheetFade() async throws {
        let panel = IntegrationWheelPanel()
        let sleepGate = IntegrationSleepGate()
        let presenter = LaunchWheelPresenter(
            panelFactory: { _ in panel },
            sleepDuration: { try await sleepGate.sleep($0) },
            hapticHandler: { _ in },
            reduceMotionProvider: { false }
        )

        var wheelVisibleAtCaptureStart: Bool?
        let capturedImage = try SessionTestRig.makeSolidImage(width: 64, height: 64, red: 0.2, green: 0.5, blue: 0.8)
        let capturer = ObservingRegionCapturer {
            wheelVisibleAtCaptureStart = panel.isCurrentlyVisible
            return capturedImage
        }

        let pasteboard = NSPasteboard.withUniqueName()
        let defaultsSuite = "com.yangyuxuan.padraw.integration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsSuite)!
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let controller = SketchSessionController(
            markup: SimulatedMarkupAdapter(devices: [TargetDevice(id: "ipad-1", name: "iPad", isIPad: true)]),
            capturer: capturer,
            hotkey: SimulatedHotkeyAdapter(),
            clipboard: ClipboardVault(pasteboard: pasteboard),
            settings: SettingsStore(defaults: defaults),
            wheel: presenter,
            stage: SimulatedStagePresenter()
        )

        // Open wheel and commit .blankSheet (resumes immediately while 110ms confirm-pulse fades out)
        let center = CGPoint(x: 500, y: 500)
        controller.handleHotkey(.pressed(cursorScreenPoint: center))
        await waitUntil { presenter.displayState.presentationPhase == .visible }

        let topPoint = CGPoint(x: center.x, y: center.y + 80)
        panel.callbacks?.onPointerMoved(topPoint)
        controller.handleHotkey(.released(cursorScreenPoint: topPoint))

        await waitUntil {
            if case .drawing = controller.phase { return true }
            return false
        }
        await waitUntil { sleepGate.pendingCount == 1 }
        #expect(panel.isCurrentlyVisible == true)
        #expect(panel.finishOrderOutCount == 0)

        // Immediately invoke MenuBar quick-start regionCapture while wheel is still mid-fade
        await controller.startSession(from: .regionCapture)

        #expect(capturer.captureCount == 1)
        #expect(wheelVisibleAtCaptureStart == false)
        #expect(panel.isCurrentlyVisible == false)
        #expect(panel.finishOrderOutCount == 1)
    }

    @Test("Pressing Option+Space via SketchSessionController during Esc fade re-expands smoothly without finishOrderOut")
    func hotkeyReentryDuringEscFadeReexpandsWithoutOrderOut() async {
        let panel = IntegrationWheelPanel()
        let sleepGate = IntegrationSleepGate()
        let presenter = LaunchWheelPresenter(
            panelFactory: { _ in panel },
            sleepDuration: { try await sleepGate.sleep($0) },
            hapticHandler: { _ in },
            reduceMotionProvider: { false }
        )

        let pasteboard = NSPasteboard.withUniqueName()
        let defaultsSuite = "com.yangyuxuan.padraw.integration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsSuite)!
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let settings = SettingsStore(defaults: defaults)
        settings.settings.launchWheelStyle = .floatingPetals

        let controller = SketchSessionController(
            markup: SimulatedMarkupAdapter(),
            capturer: SimulatedScreenCaptureAdapter(),
            hotkey: SimulatedHotkeyAdapter(),
            clipboard: ClipboardVault(pasteboard: pasteboard),
            settings: settings,
            wheel: presenter,
            stage: SimulatedStagePresenter()
        )

        let center = CGPoint(x: 500, y: 500)
        controller.handleHotkey(.pressed(cursorScreenPoint: center))
        await waitUntil { presenter.displayState.presentationPhase == .visible }
        #expect(panel.presentCount == 1)

        // Press Esc -> enters .cancelling fade while panel stays visible
        panel.callbacks?.onEscape()
        await waitUntil { sleepGate.pendingCount == 1 }
        #expect(presenter.displayState.presentationPhase == .cancelling)
        #expect(panel.isCurrentlyVisible == true)
        #expect(panel.finishOrderOutCount == 0)

        // Immediately press Option+Space again through SketchSessionController mid-fade
        controller.handleHotkey(.pressed(cursorScreenPoint: CGPoint(x: 520, y: 520)))
        await waitUntil { panel.presentCount == 2 }
        // Drain multiple MainActor hops to verify old onCancel cleanup never fires dismiss()
        for _ in 0 ..< 10 {
            await Task.yield()
        }

        #expect(panel.finishOrderOutCount == 0)
        #expect(panel.isCurrentlyVisible == true)
        #expect(presenter.displayState.presentationPhase == .visible)

        // Also verify back-to-back double Option+Space in the same tick during Esc fade
        panel.callbacks?.onEscape()
        await waitUntil { sleepGate.pendingCount == 1 }
        controller.handleHotkey(.pressed(cursorScreenPoint: CGPoint(x: 530, y: 530)))
        controller.handleHotkey(.pressed(cursorScreenPoint: CGPoint(x: 540, y: 540)))
        await waitUntil { panel.presentCount == 3 }
        for _ in 0 ..< 10 {
            await Task.yield()
        }

        #expect(panel.finishOrderOutCount == 0)
        #expect(panel.isCurrentlyVisible == true)
        #expect(presenter.displayState.presentationPhase == .visible)

        // Clean up
        presenter.dismiss()
        #expect(!panel.isCurrentlyVisible)
    }
}
