import AppKit
import CoreGraphics
import Foundation
import PadrawDesign
import PadrawModels
import SwiftUI

@MainActor
public protocol StagePresenting: AnyObject {
    var onAction: ((StageAction) -> Void)? { get set }

    func showLiveSession(
        canvasView: NSView,
        devices: [TargetDevice],
        mode: MarkupConnectionMode
    )

    func showCompleted(
        image: CGImage,
        pngData: Data,
        hasTransparency: Bool,
        canToggleCrop: Bool,
        isCropped: Bool,
        savedURL: URL?,
        statusWarning: String?
    )

    func showError(message: String, canDiscard: Bool, recovery: StageErrorRecovery)
    func hide()
    func hideAfterDiscardFeedback()
}

public extension StagePresenting {
    func showCompleted(
        image: CGImage,
        pngData: Data,
        hasTransparency: Bool = false,
        canToggleCrop: Bool,
        isCropped: Bool,
        savedURL: URL?
    ) {
        showCompleted(
            image: image,
            pngData: pngData,
            hasTransparency: hasTransparency,
            canToggleCrop: canToggleCrop,
            isCropped: isCropped,
            savedURL: savedURL,
            statusWarning: nil
        )
    }

    func showError(message: String, canDiscard: Bool = false) {
        showError(message: message, canDiscard: canDiscard, recovery: .none)
    }

    func hideAfterDiscardFeedback() {
        hide()
    }
}

@MainActor
public final class StagePresenter: StagePresenting {
    public var onAction: ((StageAction) -> Void)?

    private let viewModel = StageViewModel()
    private let onPreferredStageSizeChange: ((StageSize?) -> Void)?
    private let reduceMotionProvider: () -> Bool
    private let discardFeedbackDuration: TimeInterval
    private var preferredStageSize: StageSize?
    private var panel: StagePanel?

    var currentPanel: StagePanel? { panel }
    var currentViewModel: StageViewModel { viewModel }
    var currentPreferredStageSize: StageSize? { preferredStageSize }

    public convenience init(
        initialStageSize: StageSize? = nil,
        onPreferredStageSizeChange: ((StageSize?) -> Void)? = nil
    ) {
        self.init(
            initialStageSize: initialStageSize,
            onPreferredStageSizeChange: onPreferredStageSizeChange,
            reduceMotionProvider: { PadrawMotion.systemReduceMotion },
            discardFeedbackDuration: StagePanel.defaultDiscardFeedbackDuration
        )
    }

    init(
        initialStageSize: StageSize? = nil,
        onPreferredStageSizeChange: ((StageSize?) -> Void)? = nil,
        reduceMotionProvider: @escaping () -> Bool,
        discardFeedbackDuration: TimeInterval = StagePanel.defaultDiscardFeedbackDuration
    ) {
        self.preferredStageSize = initialStageSize
        self.onPreferredStageSizeChange = onPreferredStageSizeChange
        self.reduceMotionProvider = reduceMotionProvider
        self.discardFeedbackDuration = discardFeedbackDuration
    }

    public func showLiveSession(
        canvasView: NSView,
        devices: [TargetDevice],
        mode: MarkupConnectionMode
    ) {
        let shouldBumpLiveSession: Bool
        if case let .live(existingCanvas, _, _) = viewModel.displayState {
            shouldBumpLiveSession = (existingCanvas !== canvasView)
        } else {
            shouldBumpLiveSession = true
        }

        viewModel.discardFeedbackMessage = nil
        if shouldBumpLiveSession {
            viewModel.liveSessionID &+= 1
        }
        viewModel.displayState = .live(
            canvasView: canvasView,
            devices: devices,
            mode: mode
        )
        ensurePanel().presentStage(preferredSize: targetStageSize)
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
        let enteringCompleted = !viewModel.displayState.isCompleted
        viewModel.discardFeedbackMessage = nil
        if enteringCompleted {
            viewModel.completionID &+= 1
        }
        viewModel.displayState = .completed(
            image: image,
            pngData: pngData,
            hasTransparency: hasTransparency,
            canToggleCrop: canToggleCrop,
            isCropped: isCropped,
            savedURL: savedURL,
            statusWarning: statusWarning
        )
        ensurePanel().presentStage(preferredSize: targetStageSize)
    }

    public func showError(
        message: String,
        canDiscard: Bool = false,
        recovery: StageErrorRecovery = .none
    ) {
        viewModel.discardFeedbackMessage = nil
        viewModel.isHoveringBottomLeftResize = false
        viewModel.displayState = .error(message: message, canDiscard: canDiscard, recovery: recovery)
        ensurePanel().presentError()
    }

    public func hide() {
        viewModel.discardFeedbackMessage = nil
        viewModel.isHoveringBottomLeftResize = false
        guard let panel else {
            viewModel.displayState = .hidden
            return
        }
        panel.dismissPanel { [weak self] in
            self?.viewModel.displayState = .hidden
            self?.viewModel.discardFeedbackMessage = nil
        }
    }

    public func hideAfterDiscardFeedback() {
        viewModel.isHoveringBottomLeftResize = false
        guard let panel, panel.isVisible else {
            viewModel.discardFeedbackMessage = nil
            viewModel.displayState = .hidden
            panel?.dismissPanel()
            return
        }

        viewModel.discardFeedbackMessage = "已恢复原剪贴板"
        PadrawHaptics.perform(.confirm)
        panel.dismissAfterDiscardFeedback { [weak self] in
            self?.viewModel.displayState = .hidden
            self?.viewModel.discardFeedbackMessage = nil
        }
    }

    private var targetStageSize: NSSize {
        if let preferredStageSize {
            return NSSize(width: preferredStageSize.width, height: preferredStageSize.height)
        }
        return StageWindowGeometry.defaultStageSize
    }

    private func ensurePanel() -> StagePanel {
        if let existing = panel {
            return existing
        }

        let rootView = StageChromeView(viewModel: viewModel) { [weak self] action in
            self?.onAction?(action)
        }
        let hostingView = NSHostingView(rootView: rootView)
        let resizeContainer = StageResizeContainerView(hostingView: hostingView)
        resizeContainer.onHoverBottomLeftChange = { [weak self] isHovering in
            self?.viewModel.isHoveringBottomLeftResize = isHovering
        }
        resizeContainer.onBeginUserFrameChange = { [weak self] in
            self?.panel?.cancelInFlightFrameAnimation()
        }
        resizeContainer.onResizeCommitted = { [weak self] newSize in
            self?.panel?.cancelInFlightFrameAnimation()
            let stageSize = StageSize(
                width: Double(newSize.width.rounded()),
                height: Double(newSize.height.rounded())
            )
            self?.preferredStageSize = stageSize
            self?.onPreferredStageSizeChange?(stageSize)
        }
        resizeContainer.onResetToDefaultSize = { [weak self] in
            self?.panel?.cancelInFlightFrameAnimation()
            self?.preferredStageSize = nil
            self?.onPreferredStageSizeChange?(nil)
        }

        let newPanel = StagePanel(
            contentView: resizeContainer,
            reduceMotionProvider: reduceMotionProvider,
            discardFeedbackDuration: discardFeedbackDuration
        )
        newPanel.onEscape = { [weak self] in
            self?.onAction?(.close)
        }
        panel = newPanel
        return newPanel
    }
}
