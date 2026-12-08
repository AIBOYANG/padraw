import CoreGraphics
import LaunchWheelUI
import PadrawModels

@MainActor
public final class SimulatedLaunchWheelPresenter: LaunchWheelPresenting {
    public nonisolated struct PickCall: Equatable, Sendable {
        public let cursorScreenPoint: CGPoint
        public let hasClipboardImage: Bool
        public let style: LaunchWheelStyleVariant

        public init(
            cursorScreenPoint: CGPoint,
            hasClipboardImage: Bool,
            style: LaunchWheelStyleVariant = .liquidGlass
        ) {
            self.cursorScreenPoint = cursorScreenPoint
            self.hasClipboardImage = hasClipboardImage
            self.style = style
        }
    }

    public private(set) var pickCalls: [PickCall] = []
    public private(set) var hotkeyReleasedCount = 0
    public private(set) var lastHotkeyReleasePoint: CGPoint?
    public private(set) var dismissCount = 0
    public var isPresenting: Bool { pendingContinuation != nil }

    private var queuedResults: [SketchOrigin?]
    private var pendingContinuation: CheckedContinuation<SketchOrigin?, Never>?
    private var sessionToken: UInt64 = 0

    public init(queuedResults: [SketchOrigin?] = []) { self.queuedResults = queuedResults }
    public func enqueueResult(_ origin: SketchOrigin?) { queuedResults.append(origin) }

    public func pickOrigin(
        around cursorScreenPoint: CGPoint,
        hasClipboardImage: Bool,
        style: LaunchWheelStyleVariant
    ) async -> SketchOrigin? {
        pickCalls.append(.init(cursorScreenPoint: cursorScreenPoint, hasClipboardImage: hasClipboardImage, style: style))
        if !queuedResults.isEmpty { return queuedResults.removeFirst() }
        if pendingContinuation != nil { resumePending(with: nil) }

        sessionToken &+= 1
        let activeToken = sessionToken

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(returning: nil)
                    return
                }
                self.pendingContinuation = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.sessionToken == activeToken else { return }
                self.resumePending(with: nil)
            }
        }
    }

    public func completeSelection(_ origin: SketchOrigin?) { resumePending(with: origin) }

    public func handleHotkeyReleased(at cursorScreenPoint: CGPoint) {
        hotkeyReleasedCount += 1
        lastHotkeyReleasePoint = cursorScreenPoint
    }

    public func dismiss() {
        dismissCount += 1
        resumePending(with: nil)
    }

    private func resumePending(with origin: SketchOrigin?) {
        let pending = pendingContinuation
        pendingContinuation = nil
        pending?.resume(returning: origin)
    }
}
