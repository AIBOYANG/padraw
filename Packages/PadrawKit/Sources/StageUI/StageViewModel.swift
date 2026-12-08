import AppKit
import CoreGraphics
import Foundation
import Observation
import PadrawModels

@MainActor
enum StageDisplayState {
    case hidden
    case live(canvasView: NSView, devices: [TargetDevice], mode: MarkupConnectionMode)
    case completed(
        image: CGImage,
        pngData: Data,
        hasTransparency: Bool,
        canToggleCrop: Bool,
        isCropped: Bool,
        savedURL: URL?,
        statusWarning: String?
    )
    case error(message: String, canDiscard: Bool, recovery: StageErrorRecovery)

    var isLive: Bool {
        if case .live = self { return true }
        return false
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }
}

@MainActor
@Observable
final class StageViewModel {
    var displayState: StageDisplayState = .hidden
    var isHoveringBottomLeftResize = false
    var completionID: UInt64 = 0
    var lastBouncedCompletionID: UInt64 = 0
    var liveSessionID: UInt64 = 0
    var discardFeedbackMessage: String?
}
