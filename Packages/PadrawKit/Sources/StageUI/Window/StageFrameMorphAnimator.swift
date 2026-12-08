import AppKit
import QuartzCore

@MainActor
final class StageFrameMorphAnimator {
    private struct State {
        var startFrame: CGRect
        var targetFrame: CGRect
        var lastAppliedFrame: CGRect
        let startTime: TimeInterval
        let duration: TimeInterval
        let generation: UInt64
    }

    private static let morphFrameInterval: TimeInterval = 1.0 / 120.0

    private var state: State?
    private var timer: Timer?

    var isAnimating: Bool {
        state != nil
    }

    isolated deinit {
        timer?.invalidate()
    }

    func currentTargetFrame(for window: NSWindow) -> CGRect? {
        guard var current = state else { return nil }
        syncExternalOriginShift(in: &current, windowFrame: window.frame)
        state = current
        return current.targetFrame
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        state = nil
    }

    func start(
        window: NSWindow,
        to targetFrame: CGRect,
        duration: TimeInterval,
        generation: UInt64,
        isGenerationCurrent: @escaping @MainActor (UInt64) -> Bool
    ) {
        stop()
        let startFrame = window.frame
        let isSameFrame = abs(startFrame.origin.x - targetFrame.origin.x) <= 0.5
            && abs(startFrame.origin.y - targetFrame.origin.y) <= 0.5
            && abs(startFrame.width - targetFrame.width) <= 0.5
            && abs(startFrame.height - targetFrame.height) <= 0.5
        if duration <= 0.001 || isSameFrame {
            window.setFrame(targetFrame, display: true, animate: false)
            window.invalidateShadow()
            return
        }

        state = State(
            startFrame: startFrame,
            targetFrame: targetFrame,
            lastAppliedFrame: startFrame,
            startTime: CACurrentMediaTime(),
            duration: duration,
            generation: generation
        )

        let scheduled = Timer(timeInterval: Self.morphFrameInterval, repeats: true) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self, let window else { return }
                self.step(window: window, isGenerationCurrent: isGenerationCurrent)
            }
        }
        RunLoop.main.add(scheduled, forMode: .common)
        timer = scheduled
    }

    private func step(
        window: NSWindow,
        isGenerationCurrent: @MainActor (UInt64) -> Bool
    ) {
        guard var current = state else {
            stop()
            return
        }
        guard isGenerationCurrent(current.generation) else {
            stop()
            return
        }

        syncExternalOriginShift(in: &current, windowFrame: window.frame)

        let elapsed = CACurrentMediaTime() - current.startTime
        let progress = min(1.0, max(0.0, elapsed / current.duration))
        if progress >= 1.0 {
            let finalFrame = current.targetFrame
            stop()
            window.setFrame(finalFrame, display: true, animate: false)
            window.invalidateShadow()
            return
        }

        let eased = 1.0 - pow(1.0 - progress, 3.0)
        let nextFrame = CGRect(
            x: current.startFrame.origin.x + (current.targetFrame.origin.x - current.startFrame.origin.x) * eased,
            y: current.startFrame.origin.y + (current.targetFrame.origin.y - current.startFrame.origin.y) * eased,
            width: current.startFrame.width + (current.targetFrame.width - current.startFrame.width) * eased,
            height: current.startFrame.height + (current.targetFrame.height - current.startFrame.height) * eased
        )
        window.setFrame(nextFrame, display: true, animate: false)
        current.lastAppliedFrame = window.frame
        state = current
    }

    private func syncExternalOriginShift(in current: inout State, windowFrame: CGRect) {
        let currentOrigin = windowFrame.origin
        let dx = currentOrigin.x - current.lastAppliedFrame.origin.x
        let dy = currentOrigin.y - current.lastAppliedFrame.origin.y
        if abs(dx) > 0.01 || abs(dy) > 0.01 {
            current.startFrame = current.startFrame.offsetBy(dx: dx, dy: dy)
            current.targetFrame = current.targetFrame.offsetBy(dx: dx, dy: dy)
            current.lastAppliedFrame = current.lastAppliedFrame.offsetBy(dx: dx, dy: dy)
        }
    }
}
