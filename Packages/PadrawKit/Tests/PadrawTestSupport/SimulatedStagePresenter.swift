import AppKit
import CoreGraphics
import Foundation
import PadrawModels
import StageUI

@MainActor
public final class SimulatedStagePresenter: StagePresenting {
    public struct LivePresentation {
        public let canvasView: NSView
        public let devices: [TargetDevice]
        public let mode: MarkupConnectionMode
    }

    public nonisolated struct CompletedPresentation: Sendable {
        public let image: CGImage
        public let pngData: Data
        public let hasTransparency: Bool
        public let canToggleCrop: Bool
        public let isCropped: Bool
        public let savedURL: URL?
        public let statusWarning: String?
    }

    public nonisolated enum Visibility: Equatable, Sendable {
        case hidden
        case live
        case completed
        case error(String)
    }

    public var onAction: ((StageAction) -> Void)?

    public private(set) var visibility: Visibility = .hidden
    public private(set) var isVisible: Bool = false

    public private(set) var latestLive: LivePresentation?
    public private(set) var latestCompleted: CompletedPresentation?
    public private(set) var latestErrorMessage: String?
    public private(set) var latestErrorCanDiscard: Bool = false
    public private(set) var latestErrorRecovery: StageErrorRecovery = .none

    public private(set) var showLiveCallCount: Int = 0
    public private(set) var showCompletedCallCount: Int = 0
    public private(set) var showErrorCallCount: Int = 0
    public private(set) var hideCallCount: Int = 0
    public private(set) var hideAfterDiscardCallCount: Int = 0

    public private(set) var liveHistory: [LivePresentation] = []
    public private(set) var completedHistory: [CompletedPresentation] = []
    public private(set) var errorHistory: [String] = []

    public init() {}

    public func showLiveSession(
        canvasView: NSView,
        devices: [TargetDevice],
        mode: MarkupConnectionMode
    ) {
        let record = LivePresentation(canvasView: canvasView, devices: devices, mode: mode)
        latestLive = record
        liveHistory.append(record)
        showLiveCallCount += 1
        visibility = .live
        isVisible = true
    }

    public func showCompleted(
        image: CGImage,
        pngData: Data,
        hasTransparency: Bool = false,
        canToggleCrop: Bool,
        isCropped: Bool,
        savedURL: URL?,
        statusWarning: String? = nil
    ) {
        let record = CompletedPresentation(
            image: image,
            pngData: pngData,
            hasTransparency: hasTransparency,
            canToggleCrop: canToggleCrop,
            isCropped: isCropped,
            savedURL: savedURL,
            statusWarning: statusWarning
        )
        latestCompleted = record
        completedHistory.append(record)
        showCompletedCallCount += 1
        visibility = .completed
        isVisible = true
    }

    public func showError(
        message: String,
        canDiscard: Bool = false,
        recovery: StageErrorRecovery = .none
    ) {
        latestErrorMessage = message
        latestErrorCanDiscard = canDiscard
        latestErrorRecovery = recovery
        errorHistory.append(message)
        showErrorCallCount += 1
        visibility = .error(message)
        isVisible = true
    }

    public func hide() {
        hideCallCount += 1
        visibility = .hidden
        isVisible = false
    }

    public func hideAfterDiscardFeedback() {
        hideAfterDiscardCallCount += 1
        hide()
    }

    public func send(_ action: StageAction) {
        onAction?(action)
    }
}
