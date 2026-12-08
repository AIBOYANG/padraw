import AppKit
import CoreGraphics
import Foundation
import PadrawDesign
import PadrawModels
@testable import StageUI
import Testing

@Suite("StagePanel transitions, error morph, and discard feedback")
@MainActor
struct StagePanelTransitionsTests {
    private static func makeOpaqueCGImage(width: Int = 24, height: Int = 24) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(red: 0.25, green: 0.55, blue: 0.85, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    @Test("StagePanel disables system animationBehavior and cancels in-flight dismiss when re-presented mid-exit")
    func generationTokenCancelsInFlightDismissOnRePresent() async throws {
        _ = NSApplication.shared
        let presenter = StagePresenter(
            initialStageSize: StageSize(width: 520, height: 420),
            reduceMotionProvider: { true },
            discardFeedbackDuration: 0.08
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))

        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }

        #expect(panel.animationBehavior == .none)
        #expect(panel.isVisible == true)
        let genAfterPresent = panel.presentationGeneration

        presenter.hide()
        #expect(panel.presentationGeneration == genAfterPresent + 1)
        #expect(panel.isDismissing == true)

        let nextCanvas = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        presenter.showLiveSession(canvasView: nextCanvas, devices: [], mode: .automated(activeDevice: nil))
        #expect(panel.presentationGeneration == genAfterPresent + 2)
        #expect(panel.isDismissing == false)
        #expect(panel.ignoresMouseEvents == false)

        try await Task.sleep(for: .milliseconds(220))
        #expect(panel.isVisible == true)
        #expect(panel.presentationMode == .stage)
        #expect(presenter.currentViewModel.displayState.isLive == true)
    }

    @Test("Discard feedback holds briefly before dismissing and can be cleanly interrupted by a new session")
    func discardFeedbackHoldsAndAllowsImmediateInterruption() async throws {
        _ = NSApplication.shared
        let presenter = StagePresenter(
            reduceMotionProvider: { true },
            discardFeedbackDuration: 0.12
        )
        let image = try Self.makeOpaqueCGImage()

        presenter.showCompleted(
            image: image,
            pngData: Data([0x89, 0x50, 0x4E, 0x47]),
            canToggleCrop: false,
            isCropped: false,
            savedURL: nil
        )
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }

        presenter.hideAfterDiscardFeedback()
        #expect(panel.isAwaitingDiscardDismiss == true)
        #expect(presenter.currentViewModel.discardFeedbackMessage == "已恢复原剪贴板")
        #expect(panel.isVisible == true)

        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        #expect(panel.isAwaitingDiscardDismiss == false)
        #expect(presenter.currentViewModel.discardFeedbackMessage == nil)
        #expect(panel.ignoresMouseEvents == false)

        try await Task.sleep(for: .milliseconds(300))
        #expect(panel.isVisible == true)
        #expect(presenter.currentViewModel.displayState.isLive == true)

        presenter.hideAfterDiscardFeedback()
        #expect(panel.isAwaitingDiscardDismiss == true)
        #expect(presenter.currentViewModel.discardFeedbackMessage == "已恢复原剪贴板")

        let deadline = Date().addingTimeInterval(3.0)
        while panel.isVisible && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(panel.isVisible == false)
        #expect(panel.isAwaitingDiscardDismiss == false)
        #expect(panel.isDismissing == false)
        #expect(presenter.currentViewModel.discardFeedbackMessage == nil)
        if case .hidden = presenter.currentViewModel.displayState {
            // Expected
        } else {
            Issue.record("Expected displayState to settle to .hidden after discard fade-out")
        }
    }

    @Test("Morphing to compact error card and back to stage restores preferredStageSize anchored top-right without overwriting preference")
    func errorMorphAndRestorePreservesPreferredStageSize() throws {
        _ = NSApplication.shared
        let preferred = StageSize(width: 680, height: 510)
        var reportedSizeChanges: [StageSize?] = []

        let presenter = StagePresenter(
            initialStageSize: preferred,
            onPreferredStageSizeChange: { reportedSizeChanges.append($0) },
            reduceMotionProvider: { true }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))

        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }

        let stageFrameBeforeError = panel.frame
        #expect(abs(stageFrameBeforeError.width - CGFloat(preferred.width)) <= 1)
        #expect(abs(stageFrameBeforeError.height - CGFloat(preferred.height)) <= 1)

        presenter.showError(message: "目标设备连接意外断开", canDiscard: true)
        let errorFrame = panel.frame
        #expect(panel.presentationMode == .error)
        #expect(errorFrame.size == StageWindowGeometry.defaultErrorSize)
        #expect(abs(errorFrame.maxX - stageFrameBeforeError.maxX) <= 1)
        #expect(abs(errorFrame.maxY - stageFrameBeforeError.maxY) <= 1)
        #expect(presenter.currentPreferredStageSize == preferred)
        #expect(reportedSizeChanges.isEmpty)

        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        let restoredFrame = panel.frame
        #expect(panel.presentationMode == .stage)
        #expect(abs(restoredFrame.width - stageFrameBeforeError.width) <= 1)
        #expect(abs(restoredFrame.height - stageFrameBeforeError.height) <= 1)
        #expect(abs(restoredFrame.maxX - errorFrame.maxX) <= 1)
        #expect(abs(restoredFrame.maxY - errorFrame.maxY) <= 1)
        #expect(presenter.currentPreferredStageSize == preferred)
        #expect(reportedSizeChanges.isEmpty)
    }

    @Test("completionID increments only on transition into completed, never on crop or save updates")
    func completionIDMonotonicOnlyOnEntry() throws {
        _ = NSApplication.shared
        let presenter = StagePresenter(reduceMotionProvider: { true })
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        let image = try Self.makeOpaqueCGImage()
        defer { presenter.currentPanel?.orderOut(nil) }

        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        #expect(presenter.currentViewModel.completionID == 0)

        presenter.showCompleted(image: image, pngData: Data([1]), canToggleCrop: true, isCropped: true, savedURL: nil)
        #expect(presenter.currentViewModel.completionID == 1)

        presenter.showCompleted(image: image, pngData: Data([2]), canToggleCrop: true, isCropped: false, savedURL: nil)
        #expect(presenter.currentViewModel.completionID == 1)

        presenter.showCompleted(
            image: image,
            pngData: Data([2]),
            canToggleCrop: true,
            isCropped: false,
            savedURL: URL(fileURLWithPath: "/tmp/saved.png")
        )
        #expect(presenter.currentViewModel.completionID == 1)

        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        presenter.showCompleted(image: image, pngData: Data([3]), canToggleCrop: true, isCropped: true, savedURL: nil)
        #expect(presenter.currentViewModel.completionID == 2)
    }

    @Test("Enabling Reduce Motion mid-morph cancels in-flight AppKit frame animation in both Stage->Error and Error->Stage directions")
    func reduceMotionInterruptsInFlightMorphAnimationWithoutStaleFrameOverwrite() async throws {
        _ = NSApplication.shared

        var reduceMotion = false
        let presenter = StagePresenter(
            initialStageSize: nil,
            reduceMotionProvider: { reduceMotion }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .manualToolbarFallback(reason: "fallback")
        )
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }

        try await Task.sleep(for: .milliseconds(250))

        presenter.showError(message: "测试错误")
        try await Task.sleep(for: .milliseconds(50))
        reduceMotion = true
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .manualToolbarFallback(reason: "fallback")
        )
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultStageSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultStageSize.height) <= 1.0)

        try await Task.sleep(for: .milliseconds(360))
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultStageSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultStageSize.height) <= 1.0)

        reduceMotion = false
        presenter.showError(message: "测试错误")
        try await Task.sleep(for: .milliseconds(360))
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .manualToolbarFallback(reason: "fallback")
        )
        try await Task.sleep(for: .milliseconds(50))
        reduceMotion = true
        presenter.showError(message: "测试错误")
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultErrorSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultErrorSize.height) <= 1.0)

        try await Task.sleep(for: .milliseconds(360))
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultErrorSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultErrorSize.height) <= 1.0)
    }

    @Test("Enabling Reduce Motion mid-morph cancels in-flight animation on same-mode updates in both Stage and Error directions")
    func reduceMotionCancelsInFlightMorphOnSameModeUpdate() async throws {
        _ = NSApplication.shared

        var reduceMotion = false
        let presenter = StagePresenter(
            initialStageSize: nil,
            reduceMotionProvider: { reduceMotion }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        let ipad = TargetDevice(id: "ipad-1", name: "iPad Pro", isIPad: true)
        presenter.showError(message: "测试错误")
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(250))

        presenter.showLiveSession(
            canvasView: canvas,
            devices: [ipad],
            mode: .automated(activeDevice: ipad, isConnected: false)
        )
        try await Task.sleep(for: .milliseconds(40))
        reduceMotion = true
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [ipad],
            mode: .automated(activeDevice: ipad, isConnected: true)
        )
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultStageSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultStageSize.height) <= 1.0)
        try await Task.sleep(for: .milliseconds(340))
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultStageSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultStageSize.height) <= 1.0)

        reduceMotion = false
        presenter.showError(message: "错误一")
        try await Task.sleep(for: .milliseconds(40))
        reduceMotion = true
        presenter.showError(message: "错误二")
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultErrorSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultErrorSize.height) <= 1.0)
        try await Task.sleep(for: .milliseconds(340))
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultErrorSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultErrorSize.height) <= 1.0)
    }

    @Test("Discarding under Reduce Motion freezes any in-flight morph animation immediately during the discard feedback hold")
    func discardUnderReduceMotionFreezesMorphDuringHold() async throws {
        _ = NSApplication.shared

        var reduceMotion = false
        let presenter = StagePresenter(
            initialStageSize: nil,
            reduceMotionProvider: { reduceMotion },
            discardFeedbackDuration: 0.22
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .manualToolbarFallback(reason: "fallback")
        )
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(250))

        presenter.showError(message: "测试错误")
        try await Task.sleep(for: .milliseconds(40))
        reduceMotion = true
        presenter.hideAfterDiscardFeedback()
        let frozenWidth = panel.frame.width

        try await Task.sleep(for: .milliseconds(160))
        #expect(abs(panel.frame.width - frozenWidth) <= 1.0)

        let deadline = Date().addingTimeInterval(1.0)
        while panel.isVisible && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!panel.isVisible)
    }

    @Test("Moving Stage mid-entry preserves the new window position instead of snapping back")
    func windowMoveDuringEntryIsPreserved() async throws {
        _ = NSApplication.shared

        let presenter = StagePresenter(
            initialStageSize: nil,
            reduceMotionProvider: { false }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .manualToolbarFallback(reason: "fallback")
        )
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }

        try await Task.sleep(for: .milliseconds(40))
        let movedOrigin = NSPoint(x: panel.frame.origin.x - 60, y: panel.frame.origin.y + 14)
        panel.setFrameOrigin(movedOrigin)
        let appliedFrame = panel.frame

        try await Task.sleep(for: .milliseconds(340))
        #expect(abs(panel.frame.origin.x - appliedFrame.origin.x) <= 1.0)
        #expect(abs(panel.frame.origin.y - appliedFrame.origin.y) <= 1.0)
    }

    @Test("Enabling Reduce Motion during entry lift and re-presenting the same mode immediately stops the layer lift animation")
    func rePresentUnderReduceMotionStopsActiveEntryLiftAnimation() async throws {
        _ = NSApplication.shared

        var reduceMotion = false
        let presenter = StagePresenter(
            initialStageSize: nil,
            reduceMotionProvider: { reduceMotion }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .automated(activeDevice: nil)
        )
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }
        let layer = try #require(panel.contentView?.layer)

        CATransaction.flush()
        #expect(layer.animation(forKey: "padraw.stage.enterLift") != nil)

        reduceMotion = true
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .automated(activeDevice: nil)
        )
        CATransaction.flush()
        #expect(layer.animation(forKey: "padraw.stage.enterLift") == nil)
    }

    @Test("Moving the Stage panel mid Stage-to-Error morph keeps the moved anchor instead of snapping back")
    func midMorphWindowMovePreservesMovedScreenAnchor() async throws {
        _ = NSApplication.shared

        let presenter = StagePresenter(
            initialStageSize: nil,
            reduceMotionProvider: { false }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .automated(activeDevice: nil)
        )
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(320))

        let initialAnchor = panel.frame.maxX
        presenter.showError(message: "测试错误")
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX - 240, y: panel.frame.minY))
        let movedAnchor = panel.frame.maxX
        #expect(movedAnchor < initialAnchor - 150)

        let settleDeadline = Date().addingTimeInterval(2.0)
        while (abs(panel.frame.width - StageWindowGeometry.defaultErrorSize.width) > 1.0
               || abs(panel.frame.height - StageWindowGeometry.defaultErrorSize.height) > 1.0)
              && Date() < settleDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(100))
        let finalAnchor = panel.frame.maxX
        #expect(abs(finalAnchor - movedAnchor) <= 1.5)
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultErrorSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultErrorSize.height) <= 1.0)
    }

    @Test("Direct external frame-origin moves mid-morph (like AXPosition bypassing setFrameOrigin) preserve moved anchor, and StagePanel omits .resizable")
    func directExternalOriginMoveMidMorphPreservesAnchorAndOmitsResizable() async throws {
        _ = NSApplication.shared

        let presenter = StagePresenter(
            initialStageSize: nil,
            reduceMotionProvider: { false }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        presenter.showLiveSession(
            canvasView: canvas,
            devices: [],
            mode: .automated(activeDevice: nil)
        )
        let panel = try #require(presenter.currentPanel)
        defer { panel.orderOut(nil) }
        #expect(!panel.styleMask.contains(.resizable))
        try await Task.sleep(for: .milliseconds(320))

        let initialAnchor = panel.frame.maxX
        presenter.showError(message: "测试错误")
        try await Task.sleep(for: .milliseconds(45))

        let shiftedFrame = panel.frame.offsetBy(dx: -140, dy: 0)
        panel.setFrame(shiftedFrame, display: true, animate: false)
        let movedAnchor = panel.frame.maxX
        #expect(abs(movedAnchor - (initialAnchor - 140)) <= 2.0)

        let settleDeadline = Date().addingTimeInterval(2.0)
        while (abs(panel.frame.width - StageWindowGeometry.defaultErrorSize.width) > 1.0
               || abs(panel.frame.height - StageWindowGeometry.defaultErrorSize.height) > 1.0)
              && Date() < settleDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(abs(panel.frame.maxX - movedAnchor) <= 2.0)
        #expect(abs(panel.frame.width - StageWindowGeometry.defaultErrorSize.width) <= 1.0)
        #expect(abs(panel.frame.height - StageWindowGeometry.defaultErrorSize.height) <= 1.0)
    }
}
