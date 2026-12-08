import CoreGraphics
import Foundation
import PadrawDesign
import PadrawModels

@MainActor
public protocol LaunchWheelPresenting: AnyObject {
    func pickOrigin(
        around cursorScreenPoint: CGPoint,
        hasClipboardImage: Bool,
        style: LaunchWheelStyleVariant
    ) async -> SketchOrigin?
    func handleHotkeyReleased(at cursorScreenPoint: CGPoint)
    func dismiss()
}

public extension LaunchWheelPresenting {
    func pickOrigin(around cursorScreenPoint: CGPoint, hasClipboardImage: Bool) async -> SketchOrigin? {
        await pickOrigin(around: cursorScreenPoint, hasClipboardImage: hasClipboardImage, style: .liquidGlass)
    }
}

@MainActor
public final class LaunchWheelPresenter: LaunchWheelPresenting {
    let displayState = LaunchWheelDisplayState()
    private(set) var presentationGeneration: UInt64 = 0

    private let panelFactory: (LaunchWheelDisplayState) -> any LaunchWheelPanelControlling
    private let sleepDuration: (Duration) async throws -> Void
    private let hapticHandler: (PadrawHapticKind) -> Void
    private let reduceMotionProvider: () -> Bool

    private var panel: (any LaunchWheelPanelControlling)?
    private var engine: WheelGestureEngine?
    private var continuation: CheckedContinuation<SketchOrigin?, Never>?
    private var sessionToken: UInt64 = 0
    private var enterTask: Task<Void, Never>?
    private var exitTask: Task<Void, Never>?

    private static let pointerAngleEpsilon: Double = 0.004

    public convenience init() {
        self.init(
            panelFactory: { LaunchWheelPanel(displayState: $0) },
            sleepDuration: { try await Task.sleep(for: $0) },
            hapticHandler: { PadrawHaptics.perform($0) },
            reduceMotionProvider: { PadrawMotion.systemReduceMotion }
        )
    }

    init(
        panelFactory: @escaping (LaunchWheelDisplayState) -> any LaunchWheelPanelControlling,
        sleepDuration: @escaping (Duration) async throws -> Void,
        hapticHandler: @escaping (PadrawHapticKind) -> Void,
        reduceMotionProvider: @escaping () -> Bool
    ) {
        self.panelFactory = panelFactory
        self.sleepDuration = sleepDuration
        self.hapticHandler = hapticHandler
        self.reduceMotionProvider = reduceMotionProvider
    }

    isolated deinit {
        enterTask?.cancel()
        exitTask?.cancel()
        resumeContinuation(with: nil)
    }

    public func pickOrigin(
        around cursorScreenPoint: CGPoint,
        hasClipboardImage: Bool,
        style: LaunchWheelStyleVariant
    ) async -> SketchOrigin? {
        guard !Task.isCancelled else {
            return nil
        }

        enterTask?.cancel()
        enterTask = nil
        exitTask?.cancel()
        exitTask = nil

        if continuation != nil {
            engine = nil
            resumeContinuation(with: nil)
        }

        sessionToken &+= 1
        let activeToken = sessionToken
        presentationGeneration &+= 1
        let activeGeneration = presentationGeneration

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    self.dismissImmediately()
                    continuation.resume(returning: nil)
                    return
                }
                self.continuation = continuation

                let wheelPanel = self.panel ?? self.panelFactory(self.displayState)
                self.panel = wheelPanel
                let wasVisible = wheelPanel.isCurrentlyVisible

                self.resetDisplayState(
                    hasClipboardImage: hasClipboardImage,
                    style: style,
                    preservePresentationPhase: wasVisible
                )

                let clampedCenter = wheelPanel.present(
                    around: cursorScreenPoint,
                    callbacks: LaunchWheelPanelCallbacks(
                        onPointerMoved: { [weak self] in self?.handlePointerMoved(to: $0) },
                        onLeftClick: { [weak self] in self?.handleLeftClick(at: $0) },
                        onRightClick: { [weak self] in self?.cancelFromUserInput() },
                        onEscape: { [weak self] in self?.cancelFromUserInput() }
                    )
                )

                var gestureEngine = WheelGestureEngine(
                    center: clampedCenter,
                    initialCursorPoint: cursorScreenPoint,
                    hasClipboardImage: hasClipboardImage
                )
                gestureEngine.pointerMoved(to: cursorScreenPoint)
                self.engine = gestureEngine
                self.syncDisplayState(at: cursorScreenPoint, allowHaptics: false)

                if wasVisible {
                    self.displayState.presentationPhase = .visible
                } else {
                    self.enterTask = Task { @MainActor [weak self] in
                        await Task.yield()
                        guard let self, !Task.isCancelled, self.presentationGeneration == activeGeneration else {
                            return
                        }
                        self.displayState.presentationPhase = .visible
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                await Task.yield()
                guard let self, self.sessionToken == activeToken else { return }
                self.dismiss()
            }
        }
    }

    public func handleHotkeyReleased(at cursorScreenPoint: CGPoint) {
        guard var current = engine else { return }
        let decision = current.hotkeyReleased(at: cursorScreenPoint)
        engine = current
        apply(decision, pointer: cursorScreenPoint)
    }

    /// External dismissal (preemption, quick-start region capture, or cancellation) orders the panel out
    /// synchronously so downstream actions like `screencapture` never capture a lingering wheel ghost.
    public func dismiss() {
        guard engine != nil || continuation != nil || enterTask != nil || exitTask != nil || panel?.isCurrentlyVisible == true else {
            return
        }
        if var current = engine {
            _ = current.escapePressed()
            engine = current
        }
        dismissImmediately()
    }

    private func cancelFromUserInput() {
        guard engine != nil || continuation != nil else { return }
        if var current = engine {
            _ = current.escapePressed()
            engine = current
        }
        finish(with: nil)
    }

    private func dismissImmediately() {
        engine = nil
        enterTask?.cancel()
        enterTask = nil
        exitTask?.cancel()
        exitTask = nil
        presentationGeneration &+= 1
        panel?.beginExitPassThrough()
        panel?.finishOrderOut()
        resetDisplayStateAfterOrderOut()
        resumeContinuation(with: nil)
    }

    private func handlePointerMoved(to screenPoint: CGPoint) {
        guard var current = engine else { return }
        current.pointerMoved(to: screenPoint)
        engine = current
        syncDisplayState(at: screenPoint, allowHaptics: true)
    }

    private func handleLeftClick(at screenPoint: CGPoint) {
        guard var current = engine else { return }
        let decision = current.clicked(at: screenPoint)
        engine = current
        if decision == .staySticky {
            displayState.disabledTapTick &+= 1
            hapticHandler(.reject)
        }
        apply(decision, pointer: screenPoint)
    }

    private func apply(_ decision: WheelDecision, pointer: CGPoint) {
        switch decision {
        case let .commit(origin):
            finish(with: origin)
        case .dismiss:
            finish(with: nil)
        case .staySticky:
            syncDisplayState(at: pointer, allowHaptics: false)
        }
    }

    private func resetDisplayState(
        hasClipboardImage: Bool,
        style: LaunchWheelStyleVariant,
        preservePresentationPhase: Bool
    ) {
        displayState.activeStyle = style
        displayState.hasClipboardImage = hasClipboardImage
        displayState.isSticky = false
        displayState.hoveredSector = nil
        displayState.hoveredDisabledClipboard = false
        displayState.isHoveringDeadZone = false
        displayState.pointerState.angleRadians = nil
        if !preservePresentationPhase {
            displayState.presentationPhase = .entering
        }
    }

    private func resetDisplayStateAfterOrderOut() {
        displayState.isSticky = false
        displayState.hoveredSector = nil
        displayState.hoveredDisabledClipboard = false
        displayState.isHoveringDeadZone = false
        displayState.pointerState.angleRadians = nil
        displayState.presentationPhase = .entering
    }

    private func syncDisplayState(at screenPoint: CGPoint, allowHaptics: Bool) {
        guard let current = engine else { return }

        let previousHovered = displayState.hoveredSector
        let snapshot = current.displaySnapshot(at: screenPoint)

        if displayState.hoveredSector != snapshot.hoveredSector {
            displayState.hoveredSector = snapshot.hoveredSector
        }
        if allowHaptics, let nextHovered = snapshot.hoveredSector, nextHovered != previousHovered {
            hapticHandler(.sectorCrossing)
        }

        if displayState.isSticky != snapshot.isSticky {
            displayState.isSticky = snapshot.isSticky
        }
        if displayState.hoveredDisabledClipboard != snapshot.hoveredDisabledClipboard {
            displayState.hoveredDisabledClipboard = snapshot.hoveredDisabledClipboard
        }
        if displayState.isHoveringDeadZone != snapshot.isHoveringDeadZone {
            displayState.isHoveringDeadZone = snapshot.isHoveringDeadZone
        }

        switch (displayState.pointerState.angleRadians, snapshot.pointerAngleRadians) {
        case (nil, nil):
            break
        case let (old?, new?) where abs(old - new) < Self.pointerAngleEpsilon:
            break
        default:
            displayState.pointerState.angleRadians = snapshot.pointerAngleRadians
        }
    }

    private func finish(with origin: SketchOrigin?) {
        engine = nil
        enterTask?.cancel()
        enterTask = nil
        exitTask?.cancel()
        exitTask = nil

        presentationGeneration &+= 1
        let exitGeneration = presentationGeneration
        panel?.beginExitPassThrough()

        displayState.pointerState.angleRadians = nil
        displayState.isHoveringDeadZone = false

        if let origin {
            hapticHandler(.confirm)
            displayState.hoveredSector = origin
            displayState.presentationPhase = .committing(origin)

            if origin == .regionCapture {
                orderOutBeforeResumingRegionCapture(exitGeneration: exitGeneration)
            } else {
                resumeImmediatelyThenOrderOut(origin: origin, exitGeneration: exitGeneration)
            }
        } else {
            displayState.hoveredSector = nil
            displayState.hoveredDisabledClipboard = false
            displayState.presentationPhase = .cancelling

            if panel?.isCurrentlyVisible == true {
                let duration = LaunchWheelTiming.exitSleepDuration(for: nil, reduceMotion: reduceMotionProvider())
                exitTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    try? await self.sleepDuration(duration)
                    guard !Task.isCancelled, self.presentationGeneration == exitGeneration else { return }
                    self.panel?.finishOrderOut()
                    self.resetDisplayStateAfterOrderOut()
                    self.resumeContinuation(with: nil)
                }
            } else {
                panel?.finishOrderOut()
                resetDisplayStateAfterOrderOut()
                resumeContinuation(with: nil)
            }
        }
    }

    private func orderOutBeforeResumingRegionCapture(exitGeneration: UInt64) {
        let duration = LaunchWheelTiming.exitSleepDuration(for: .regionCapture, reduceMotion: reduceMotionProvider())
        exitTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await self.sleepDuration(duration)
            guard !Task.isCancelled, self.presentationGeneration == exitGeneration else { return }
            self.panel?.finishOrderOut()
            self.resetDisplayStateAfterOrderOut()
            self.resumeContinuation(with: .regionCapture)
        }
    }

    private func resumeImmediatelyThenOrderOut(origin: SketchOrigin, exitGeneration: UInt64) {
        resumeContinuation(with: origin)
        let duration = LaunchWheelTiming.exitSleepDuration(for: origin, reduceMotion: reduceMotionProvider())
        exitTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await self.sleepDuration(duration)
            guard !Task.isCancelled, self.presentationGeneration == exitGeneration else { return }
            self.panel?.finishOrderOut()
            self.resetDisplayStateAfterOrderOut()
        }
    }

    private func resumeContinuation(with origin: SketchOrigin?) {
        let pending = continuation
        continuation = nil
        pending?.resume(returning: origin)
    }
}
