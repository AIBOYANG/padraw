import AppKit
import PadrawDesign
import QuartzCore

@MainActor
final class StagePanel: NSPanel {
    enum PresentationMode: Equatable {
        case hidden
        case stage
        case error
    }

    private enum ExitStyle {
        case standard
        case discard

        var verticalDrift: CGFloat {
            switch self {
            case .standard: -5
            case .discard: -9
            }
        }
    }

    private static let escapeKeyCode: UInt16 = 53
    private static let enterVerticalLift: CGFloat = 6
    private static let enterLiftAnimationKey = "padraw.stage.enterLift"
    private static let exitDriftAnimationKey = "padraw.stage.exitDrift"
    static let defaultDiscardFeedbackDuration: TimeInterval = 0.22

    var onEscape: (() -> Void)?

    private let resizeContainer: StageResizeContainerView
    private let reduceMotionProvider: () -> Bool
    private let discardFeedbackDuration: TimeInterval
    private let frameMorphAnimator = StageFrameMorphAnimator()

    private(set) var presentationMode: PresentationMode = .hidden
    private(set) var presentationGeneration: UInt64 = 0
    private(set) var isDismissing = false
    private(set) var isAwaitingDiscardDismiss = false

    private var preExitTargetFrame: CGRect?
    private var discardDismissTask: Task<Void, Never>?
    private nonisolated(unsafe) var localEscapeMonitor: Any?

    init(
        contentView: StageResizeContainerView,
        reduceMotionProvider: @escaping () -> Bool = { PadrawMotion.systemReduceMotion },
        discardFeedbackDuration: TimeInterval = StagePanel.defaultDiscardFeedbackDuration
    ) {
        self.resizeContainer = contentView
        self.reduceMotionProvider = reduceMotionProvider
        self.discardFeedbackDuration = discardFeedbackDuration
        super.init(
            contentRect: NSRect(origin: .zero, size: StageWindowGeometry.defaultStageSize),
            // Omit `.resizable` so macOS WindowServer never intercepts outer-border drags or
            // corner double-clicks ahead of `StageResizeContainerView`.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        appearance = NSAppearance(named: .darkAqua)
        hasShadow = true
        isMovableByWindowBackground = true
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        minSize = StageWindowGeometry.minimumStageSize
        maxSize = StageWindowGeometry.maximumStageSize

        contentView.frame = NSRect(origin: .zero, size: StageWindowGeometry.defaultStageSize)
        self.contentView = contentView
    }

    isolated deinit {
        frameMorphAnimator.stop()
        discardDismissTask?.cancel()
        if let monitor = localEscapeMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        guard !resizeContainer.isTrackingResize else { return }
        onEscape?()
    }

    @discardableResult
    func cancelInFlightFrameAnimation(settlingTo targetFrame: CGRect? = nil) -> CGRect? {
        guard !isDismissing, !isAwaitingDiscardDismiss, presentationMode != .hidden else {
            return nil
        }
        let interruptedStageTarget: CGRect? = (presentationMode == .stage) ? currentInFlightTargetFrame() : nil
        presentationGeneration &+= 1
        stopFrameMorphAnimation()
        let settledFrame = targetFrame ?? frame
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            self.animator().alphaValue = 1
        }
        alphaValue = 1
        setFrame(settledFrame, display: true, animate: false)
        invalidateShadow()
        return interruptedStageTarget
    }

    func presentStage(preferredSize: NSSize) {
        let wasHidden = !isVisible
        let wasDismissing = isDismissing || isAwaitingDiscardDismiss
        let previousMode = presentationMode

        resizeContainer.isResizingEnabled = true
        minSize = StageWindowGeometry.minimumStageSize
        maxSize = StageWindowGeometry.maximumStageSize

        if !wasHidden, !wasDismissing, previousMode == .stage {
            if reduceMotionProvider() {
                resizeContainer.layer?.removeAnimation(forKey: Self.enterLiftAnimationKey)
                if let targetFrame = currentInFlightTargetFrame() {
                    _ = advanceGeneration()
                    applyFrameImmediately(targetFrame)
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0
                        context.allowsImplicitAnimation = false
                        self.animator().alphaValue = 1
                    }
                    alphaValue = 1
                }
            }
            if !frameMorphAnimator.isAnimating,
               (frame.width < StageWindowGeometry.minimumStageSize.width
                || frame.height < StageWindowGeometry.minimumStageSize.height) {
                let expandedSize = NSSize(
                    width: max(frame.width, StageWindowGeometry.minimumStageSize.width),
                    height: max(frame.height, StageWindowGeometry.minimumStageSize.height)
                )
                let targetFrame = stageMorphTargetFrame(preferredSize: expandedSize)
                applyFrameImmediately(targetFrame)
            }
            installEscapeMonitorIfNeeded()
            orderFrontRegardless()
            return
        }

        let capturedAnchorTarget = currentInFlightTargetFrame() ?? preExitTargetFrame
        let generation = advanceGeneration()
        let reduceMotion = reduceMotionProvider()

        let targetFrame: CGRect
        if wasHidden {
            targetFrame = initialTopRightFrame(
                preferredSize: preferredSize,
                minSize: StageWindowGeometry.minimumStageSize,
                maxSize: StageWindowGeometry.maximumStageSize
            )
        } else if previousMode != .stage {
            targetFrame = stageMorphTargetFrame(
                preferredSize: preferredSize,
                anchorOverride: capturedAnchorTarget
            )
        } else {
            targetFrame = capturedAnchorTarget ?? frame
        }

        presentationMode = .stage
        installEscapeMonitorIfNeeded()

        if wasHidden {
            animateEnter(to: targetFrame, generation: generation, reduceMotion: reduceMotion)
        } else if wasDismissing {
            animateRestoreFromDismiss(to: targetFrame, generation: generation, reduceMotion: reduceMotion)
        } else {
            animateMorph(to: targetFrame, generation: generation, reduceMotion: reduceMotion)
        }
    }

    func presentError() {
        let wasHidden = !isVisible
        let wasDismissing = isDismissing || isAwaitingDiscardDismiss
        let previousMode = presentationMode

        resizeContainer.isResizingEnabled = false
        minSize = StageWindowGeometry.minimumErrorSize
        maxSize = StageWindowGeometry.defaultErrorSize

        if !wasHidden, !wasDismissing, previousMode == .error {
            if reduceMotionProvider() {
                resizeContainer.layer?.removeAnimation(forKey: Self.enterLiftAnimationKey)
                if let targetFrame = currentInFlightTargetFrame() {
                    _ = advanceGeneration()
                    applyFrameImmediately(targetFrame)
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0
                        context.allowsImplicitAnimation = false
                        self.animator().alphaValue = 1
                    }
                    alphaValue = 1
                }
            }
            installEscapeMonitorIfNeeded()
            orderFrontRegardless()
            return
        }

        let capturedAnchorTarget = currentInFlightTargetFrame() ?? preExitTargetFrame
        let generation = advanceGeneration()
        let reduceMotion = reduceMotionProvider()

        let targetFrame: CGRect = if wasHidden {
            initialTopRightFrame(
                preferredSize: StageWindowGeometry.defaultErrorSize,
                minSize: StageWindowGeometry.minimumErrorSize,
                maxSize: StageWindowGeometry.defaultErrorSize
            )
        } else {
            errorMorphTargetFrame(anchorOverride: capturedAnchorTarget)
        }

        presentationMode = .error
        installEscapeMonitorIfNeeded()

        if wasHidden {
            animateEnter(to: targetFrame, generation: generation, reduceMotion: reduceMotion)
        } else if wasDismissing {
            animateRestoreFromDismiss(to: targetFrame, generation: generation, reduceMotion: reduceMotion)
        } else {
            animateMorph(to: targetFrame, generation: generation, reduceMotion: reduceMotion)
        }
    }

    func dismissPanel(onComplete: (@MainActor () -> Void)? = nil) {
        let capturedPreExit = currentInFlightTargetFrame() ?? preExitTargetFrame
        let generation = advanceGeneration()
        beginAnimatedExit(
            generation: generation,
            style: .standard,
            preservedAnchorFrame: capturedPreExit,
            onComplete: onComplete
        )
    }

    func dismissAfterDiscardFeedback(onComplete: (@MainActor () -> Void)? = nil) {
        let capturedPreExit = currentInFlightTargetFrame() ?? preExitTargetFrame
        let generation = advanceGeneration()
        resizeContainer.isResizingEnabled = false
        removeEscapeMonitor()
        presentationMode = .hidden

        guard isVisible else {
            preExitTargetFrame = nil
            alphaValue = 1
            orderOut(nil)
            onComplete?()
            return
        }

        preExitTargetFrame = capturedPreExit ?? frame
        isAwaitingDiscardDismiss = true
        ignoresMouseEvents = true

        let holdDuration = max(0, discardFeedbackDuration)
        discardDismissTask = Task { @MainActor [weak self] in
            if holdDuration > 0 {
                try? await Task.sleep(for: .seconds(holdDuration))
            }
            guard !Task.isCancelled, let self, self.presentationGeneration == generation else { return }
            self.isAwaitingDiscardDismiss = false
            self.discardDismissTask = nil
            self.beginAnimatedExit(
                generation: generation,
                style: .discard,
                preservedAnchorFrame: self.preExitTargetFrame,
                onComplete: onComplete
            )
        }
    }

    private func advanceGeneration() -> UInt64 {
        presentationGeneration &+= 1
        discardDismissTask?.cancel()
        discardDismissTask = nil
        stopFrameMorphAnimation()
        preExitTargetFrame = nil
        isDismissing = false
        isAwaitingDiscardDismiss = false
        ignoresMouseEvents = false
        resizeContainer.layer?.removeAnimation(forKey: Self.enterLiftAnimationKey)
        resizeContainer.layer?.removeAnimation(forKey: Self.exitDriftAnimationKey)
        return presentationGeneration
    }

    private func currentInFlightTargetFrame() -> CGRect? {
        frameMorphAnimator.currentTargetFrame(for: self)
    }

    private func stopFrameMorphAnimation() {
        frameMorphAnimator.stop()
    }

    private func startFrameMorph(to targetFrame: CGRect, duration: TimeInterval, generation: UInt64) {
        frameMorphAnimator.start(
            window: self,
            to: targetFrame,
            duration: duration,
            generation: generation,
            isGenerationCurrent: { [weak self] expected in
                self?.presentationGeneration == expected
            }
        )
    }

    private func animateEnter(to targetFrame: CGRect, generation: UInt64, reduceMotion: Bool) {
        let duration = PadrawMotion.appKitDuration(for: .panelEnter, reduceMotion: reduceMotion)
        let timing = PadrawMotion.appKitTimingFunction(for: .panelEnter, reduceMotion: reduceMotion)

        applyFrameImmediately(targetFrame)
        alphaValue = 0
        orderFrontRegardless()

        if !reduceMotion {
            resizeContainer.wantsLayer = true
            if let layer = resizeContainer.layer {
                layer.removeAnimation(forKey: Self.enterLiftAnimationKey)
                let lift = CABasicAnimation(keyPath: "transform.translation.y")
                lift.fromValue = resizeContainer.isFlipped ? -Self.enterVerticalLift : Self.enterVerticalLift
                lift.toValue = 0
                lift.duration = duration
                lift.timingFunction = timing
                layer.add(lift, forKey: Self.enterLiftAnimationKey)
            }
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = timing
            context.allowsImplicitAnimation = true
            self.animator().alphaValue = 1
        } completionHandler: { [weak self] in
            Self.runOnMain {
                guard let self, self.presentationGeneration == generation else { return }
                self.invalidateShadow()
            }
        }
    }

    private func animateRestoreFromDismiss(to targetFrame: CGRect, generation: UInt64, reduceMotion: Bool) {
        let duration = PadrawMotion.appKitDuration(for: .panelEnter, reduceMotion: reduceMotion)
        let timing = PadrawMotion.appKitTimingFunction(for: .panelEnter, reduceMotion: reduceMotion)

        orderFrontRegardless()

        if reduceMotion {
            applyFrameImmediately(targetFrame)
        } else {
            startFrameMorph(to: targetFrame, duration: duration, generation: generation)
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = timing
            context.allowsImplicitAnimation = true
            self.animator().alphaValue = 1
        } completionHandler: { [weak self] in
            Self.runOnMain {
                guard let self, self.presentationGeneration == generation else { return }
                self.invalidateShadow()
            }
        }
    }

    private func animateMorph(to targetFrame: CGRect, generation: UInt64, reduceMotion: Bool) {
        orderFrontRegardless()

        if reduceMotion {
            applyFrameImmediately(targetFrame)
            return
        }

        let duration = PadrawMotion.appKitDuration(for: .stageMorph, reduceMotion: false)
        startFrameMorph(to: targetFrame, duration: duration, generation: generation)
    }

    private func beginAnimatedExit(
        generation: UInt64,
        style: ExitStyle,
        preservedAnchorFrame: CGRect?,
        onComplete: (@MainActor () -> Void)?
    ) {
        resizeContainer.isResizingEnabled = false
        removeEscapeMonitor()
        presentationMode = .hidden

        guard isVisible else {
            isDismissing = false
            preExitTargetFrame = nil
            alphaValue = 1
            orderOut(nil)
            onComplete?()
            return
        }

        let reduceMotion = reduceMotionProvider()
        preExitTargetFrame = preservedAnchorFrame ?? frame
        isDismissing = true
        ignoresMouseEvents = true

        let duration = PadrawMotion.appKitDuration(for: .panelExit, reduceMotion: reduceMotion)
        let timing = PadrawMotion.appKitTimingFunction(for: .panelExit, reduceMotion: reduceMotion)

        if !reduceMotion {
            resizeContainer.wantsLayer = true
            if let layer = resizeContainer.layer {
                layer.removeAnimation(forKey: Self.exitDriftAnimationKey)
                let drift = CABasicAnimation(keyPath: "transform.translation.y")
                drift.fromValue = 0
                drift.toValue = resizeContainer.isFlipped ? -style.verticalDrift : style.verticalDrift
                drift.duration = duration
                drift.timingFunction = timing
                drift.fillMode = .forwards
                drift.isRemovedOnCompletion = false
                layer.add(drift, forKey: Self.exitDriftAnimationKey)
            }
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = timing
            context.allowsImplicitAnimation = true
            self.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Self.runOnMain {
                guard let self, self.presentationGeneration == generation else { return }
                self.isDismissing = false
                self.ignoresMouseEvents = false
                self.preExitTargetFrame = nil
                self.resizeContainer.layer?.removeAnimation(forKey: Self.exitDriftAnimationKey)
                self.orderOut(nil)
                self.alphaValue = 1
                onComplete?()
            }
        }
    }

    private func applyFrameImmediately(_ targetFrame: CGRect) {
        stopFrameMorphAnimation()
        setFrame(targetFrame, display: true, animate: false)
        invalidateShadow()
    }

    private func initialTopRightFrame(
        preferredSize: NSSize,
        minSize: NSSize,
        maxSize: NSSize
    ) -> CGRect {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first {
            NSMouseInRect(mouseLocation, $0.frame, false)
        } ?? NSScreen.main ?? NSScreen.screens.first

        guard let visibleFrame = screen?.visibleFrame else {
            return CGRect(origin: frame.origin, size: preferredSize)
        }

        return StageWindowGeometry.anchoredTopRightFrame(
            preferredSize: preferredSize,
            minSize: minSize,
            maxSize: maxSize,
            visibleFrame: visibleFrame
        )
    }

    private func stageMorphTargetFrame(
        preferredSize: NSSize,
        anchorOverride: CGRect? = nil
    ) -> CGRect {
        let anchorFrame = anchorOverride ?? currentInFlightTargetFrame() ?? frame
        if let visibleFrame = visibleFrameForCurrentWindow(referenceFrame: anchorFrame) {
            let effectiveMax = StageWindowGeometry.effectiveMaximumStageSize(
                in: visibleFrame,
                minSize: StageWindowGeometry.minimumStageSize,
                maxSize: StageWindowGeometry.maximumStageSize
            )
            let clampedTarget = NSSize(
                width: min(max(preferredSize.width, StageWindowGeometry.minimumStageSize.width), effectiveMax.width),
                height: min(max(preferredSize.height, StageWindowGeometry.minimumStageSize.height), effectiveMax.height)
            )
            return StageWindowGeometry.resetFrame(
                from: anchorFrame,
                defaultSize: clampedTarget,
                visibleFrame: visibleFrame
            )
        }
        let origin = NSPoint(
            x: anchorFrame.maxX - preferredSize.width,
            y: anchorFrame.maxY - preferredSize.height
        )
        return NSRect(origin: origin, size: preferredSize)
    }

    private func errorMorphTargetFrame(anchorOverride: CGRect? = nil) -> CGRect {
        let anchorFrame = anchorOverride ?? currentInFlightTargetFrame() ?? frame
        if let visibleFrame = visibleFrameForCurrentWindow(referenceFrame: anchorFrame) {
            return StageWindowGeometry.clampedErrorFrame(
                from: anchorFrame,
                errorSize: StageWindowGeometry.defaultErrorSize,
                visibleFrame: visibleFrame
            )
        }
        let errorSize = StageWindowGeometry.defaultErrorSize
        let origin = NSPoint(
            x: anchorFrame.maxX - errorSize.width,
            y: anchorFrame.maxY - errorSize.height
        )
        return NSRect(origin: origin, size: errorSize)
    }

    private func visibleFrameForCurrentWindow(referenceFrame: CGRect) -> CGRect? {
        let screens = NSScreen.screens.map(\.visibleFrame)
        if let primary = StageWindowGeometry.primaryVisibleFrame(for: referenceFrame, in: screens) {
            return primary
        }
        let center = CGPoint(x: referenceFrame.midX, y: referenceFrame.midY)
        let targetScreen = screen
            ?? NSScreen.screens.first { $0.frame.contains(center) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        return targetScreen?.visibleFrame
    }

    private nonisolated static func runOnMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(work)
        } else {
            Task { @MainActor in
                work()
            }
        }
    }

    private func installEscapeMonitorIfNeeded() {
        guard localEscapeMonitor == nil else { return }

        localEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible, !self.isDismissing, !self.isAwaitingDiscardDismiss,
                  !self.resizeContainer.isTrackingResize else {
                return event
            }
            let relevantModifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard event.keyCode == Self.escapeKeyCode, relevantModifiers.isEmpty else {
                return event
            }
            let canHandleEscape = NSApp.keyWindow == nil
                || NSApp.keyWindow === self
                || self.frame.contains(NSEvent.mouseLocation)
            guard canHandleEscape else { return event }
            self.onEscape?()
            return nil
        }
    }

    private func removeEscapeMonitor() {
        guard let monitor = localEscapeMonitor else { return }
        NSEvent.removeMonitor(monitor)
        localEscapeMonitor = nil
    }
}
