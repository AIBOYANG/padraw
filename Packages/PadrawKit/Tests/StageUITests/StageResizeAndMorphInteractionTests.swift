import AppKit
import Foundation
import PadrawModels
@testable import StageUI
import Testing

@Suite("Stage resize and mid-morph interaction")
@MainActor
struct StageResizeAndMorphInteractionTests {
    @Test("Double-click corner reset mid-morph cancels in-flight AppKit frame animation cleanly")
    func doubleClickResetMidMorphStaysAtDefaultSize() async throws {
        _ = NSApplication.shared
        let presenter = StagePresenter(
            initialStageSize: StageSize(width: 680, height: 510),
            reduceMotionProvider: { false }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        defer { presenter.currentPanel?.orderOut(nil) }

        presenter.showError(message: "测试错误")
        let panel = try #require(presenter.currentPanel)
        #expect(panel.isVisible)

        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        try await Task.sleep(for: .milliseconds(50))

        let container = try #require(panel.contentView as? StageResizeContainerView)
        let cornerHandle = try #require(container.hitTest(CGPoint(x: 2, y: 2)))
        let doubleClick = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: CGPoint(x: 2, y: 2),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 9,
            clickCount: 2,
            pressure: 1
        ))
        cornerHandle.mouseDown(with: doubleClick)
        #expect(panel.frame.size == StageWindowGeometry.defaultStageSize)
        #expect(presenter.currentPreferredStageSize == nil)

        try await Task.sleep(for: .milliseconds(350))
        #expect(panel.frame.size == StageWindowGeometry.defaultStageSize)
    }

    @Test("Zero-delta resize edge click mid-morph settles to valid Stage target instead of freezing below minimumStageSize")
    func zeroDeltaEdgeClickMidMorphNeverFreezesBelowMinimumStageSize() async throws {
        _ = NSApplication.shared
        let preferred = StageSize(width: 680, height: 510)
        var reportedSizeChanges: [StageSize?] = []
        let presenter = StagePresenter(
            initialStageSize: preferred,
            onPreferredStageSizeChange: { reportedSizeChanges.append($0) },
            reduceMotionProvider: { false }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        defer { presenter.currentPanel?.orderOut(nil) }

        presenter.showError(message: "测试错误")
        let panel = try #require(presenter.currentPanel)
        let container = try #require(panel.contentView as? StageResizeContainerView)
        let tracker = TestStageResizeEventTracker()
        container.eventTracker = tracker

        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        try await Task.sleep(for: .milliseconds(13))

        let edgePoint = CGPoint(x: 2, y: panel.frame.height / 2)
        let handle = try #require(container.hitTest(edgePoint))
        let mouseDown = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: edgePoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 20,
            clickCount: 1,
            pressure: 1
        ))
        let mouseUp = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: edgePoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 21,
            clickCount: 1,
            pressure: 0
        ))
        tracker.enqueue(mouseUp)
        handle.mouseDown(with: mouseDown)

        #expect(panel.frame.width >= StageWindowGeometry.minimumStageSize.width)
        #expect(panel.frame.height >= StageWindowGeometry.minimumStageSize.height)
        #expect(abs(panel.frame.width - CGFloat(preferred.width)) <= 1)
        #expect(abs(panel.frame.height - CGFloat(preferred.height)) <= 1)
        #expect(presenter.currentPreferredStageSize == preferred)
        #expect(reportedSizeChanges.isEmpty)

        try await Task.sleep(for: .milliseconds(320))
        #expect(panel.frame.height >= StageWindowGeometry.minimumStageSize.height)
        #expect(abs(panel.frame.width - CGFloat(preferred.width)) <= 1)
        #expect(abs(panel.frame.height - CGFloat(preferred.height)) <= 1)
    }

    @Test("Escape rollback and real drag mid-morph both end in valid Stage frames")
    func escapeRollbackAndRealDragMidMorphMaintainValidStageSize() async throws {
        _ = NSApplication.shared
        let preferred = StageSize(width: 680, height: 510)
        let presenter = StagePresenter(
            initialStageSize: preferred,
            reduceMotionProvider: { false }
        )
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        defer { presenter.currentPanel?.orderOut(nil) }

        presenter.showError(message: "测试错误")
        let panel = try #require(presenter.currentPanel)
        let container = try #require(panel.contentView as? StageResizeContainerView)
        let tracker = TestStageResizeEventTracker()
        container.eventTracker = tracker

        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        try await Task.sleep(for: .milliseconds(13))

        let edgePoint = CGPoint(x: 2, y: panel.frame.height / 2)
        let handle = try #require(container.hitTest(edgePoint))
        let mouseDown = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: edgePoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 30,
            clickCount: 1,
            pressure: 1
        ))
        tracker.postWakeup(
            subtype: StageResizeContainerView.escapeWakeupSubtype,
            windowNumber: panel.windowNumber
        )
        handle.mouseDown(with: mouseDown)

        #expect(panel.frame.width >= StageWindowGeometry.minimumStageSize.width)
        #expect(panel.frame.height >= StageWindowGeometry.minimumStageSize.height)
        #expect(abs(panel.frame.width - CGFloat(preferred.width)) <= 1)
        #expect(abs(panel.frame.height - CGFloat(preferred.height)) <= 1)

        presenter.showError(message: "再次错误")
        try await Task.sleep(for: .milliseconds(320))
        presenter.showLiveSession(canvasView: canvas, devices: [], mode: .automated(activeDevice: nil))
        try await Task.sleep(for: .milliseconds(13))

        var pointer = NSPoint(x: 500, y: 500)
        container.mouseLocationProvider = { pointer }
        let dragEdgePoint = CGPoint(x: 2, y: panel.frame.height / 2)
        let dragHandle = try #require(container.hitTest(dragEdgePoint))
        let dragDown = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: dragEdgePoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 31,
            clickCount: 1,
            pressure: 1
        ))
        let windowNumber = panel.windowNumber
        let moveTimer = Timer(timeInterval: 0.01, repeats: false) { _ in
            MainActor.assumeIsolated {
                pointer = NSPoint(x: 420, y: 500)
                if let dragMove = NSEvent.mouseEvent(
                    with: .leftMouseDragged,
                    location: dragEdgePoint,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: windowNumber,
                    context: nil,
                    eventNumber: 32,
                    clickCount: 1,
                    pressure: 1
                ) {
                    tracker.enqueue(dragMove)
                }
                if let dragUp = NSEvent.mouseEvent(
                    with: .leftMouseUp,
                    location: dragEdgePoint,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: windowNumber,
                    context: nil,
                    eventNumber: 33,
                    clickCount: 1,
                    pressure: 0
                ) {
                    tracker.enqueue(dragUp)
                }
            }
        }
        RunLoop.main.add(moveTimer, forMode: .eventTracking)
        dragHandle.mouseDown(with: dragDown)

        let draggedSize = panel.frame.size
        #expect(draggedSize.width >= StageWindowGeometry.minimumStageSize.width)
        #expect(draggedSize.height >= StageWindowGeometry.minimumStageSize.height)
        #expect(presenter.currentPreferredStageSize?.width == Double(draggedSize.width.rounded()))
        #expect(presenter.currentPreferredStageSize?.height == Double(draggedSize.height.rounded()))

        try await Task.sleep(for: .milliseconds(320))
        #expect(abs(panel.frame.width - draggedSize.width) <= 1)
        #expect(abs(panel.frame.height - draggedSize.height) <= 1)
    }

    @Test("Dismissing Stage (standard hide or discard feedback) during an active edge resize aborts resize and completes dismissal")
    func dismissingStageDuringActiveEdgeResizeCompletesCleanly() async throws {
        _ = NSApplication.shared

        @MainActor
        final class DismissMidResizeTracker: StageResizeEventTracking {
            var onBeginTracking: (() -> Void)?
            var postDragMousePoint: NSPoint = .zero
            var mouseLocationSetter: ((NSPoint) -> Void)?

            func postWakeup(subtype _: Int16, windowNumber _: Int) {}

            func trackEvents(
                in window: NSWindow,
                handler: (NSEvent?, UnsafeMutablePointer<ObjCBool>) -> Void
            ) {
                var shouldStop: ObjCBool = false
                if let drag = NSEvent.mouseEvent(
                    with: .leftMouseDragged,
                    location: NSPoint(x: 2, y: 2),
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 2,
                    clickCount: 1,
                    pressure: 1
                ) {
                    mouseLocationSetter?(postDragMousePoint)
                    handler(drag, &shouldStop)
                }

                onBeginTracking?()

                if !shouldStop.boolValue,
                   let up = NSEvent.mouseEvent(
                       with: .leftMouseUp,
                       location: NSPoint(x: 2, y: 2),
                       modifierFlags: [],
                       timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: window.windowNumber,
                       context: nil,
                       eventNumber: 3,
                       clickCount: 1,
                       pressure: 0
                   ) {
                    handler(up, &shouldStop)
                }
            }
        }

        for useDiscard in [false, true] {
            var committedSizes: [StageSize?] = []
            let presenter = StagePresenter(
                initialStageSize: nil,
                onPreferredStageSizeChange: { committedSizes.append($0) },
                reduceMotionProvider: { false },
                discardFeedbackDuration: 0.03
            )
            let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
            presenter.showLiveSession(
                canvasView: canvas,
                devices: [],
                mode: .manualToolbarFallback(reason: "fallback")
            )
            let panel = try #require(presenter.currentPanel)
            let container = try #require(panel.contentView as? StageResizeContainerView)
            defer { panel.orderOut(nil) }

            try await Task.sleep(for: .milliseconds(250))
            #expect(panel.isVisible == true)

            let tracker = DismissMidResizeTracker()
            var syntheticMouse = NSPoint(x: panel.frame.minX + 3, y: panel.frame.minY + 3)
            tracker.postDragMousePoint = NSPoint(x: syntheticMouse.x - 40, y: syntheticMouse.y - 30)
            tracker.mouseLocationSetter = { syntheticMouse = $0 }
            tracker.onBeginTracking = {
                if useDiscard {
                    presenter.hideAfterDiscardFeedback()
                } else {
                    presenter.hide()
                }
            }
            container.eventTracker = tracker
            container.mouseLocationProvider = { syntheticMouse }

            let handleView = try #require(container.hitTest(NSPoint(x: 3, y: 3)))
            let mouseDown = try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown,
                    location: NSPoint(x: 3, y: 3),
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber,
                    context: nil,
                    eventNumber: 1,
                    clickCount: 1,
                    pressure: 1
                )
            )
            handleView.mouseDown(with: mouseDown)

            let isHidden: () -> Bool = {
                if case .hidden = presenter.currentViewModel.displayState { return true }
                return false
            }
            let deadline = Date().addingTimeInterval(2.0)
            while (panel.isVisible || !isHidden()) && Date() < deadline {
                try await Task.sleep(for: .milliseconds(15))
            }

            #expect(panel.isVisible == false)
            #expect(panel.alphaValue == 1)
            #expect(panel.ignoresMouseEvents == false)
            #expect(isHidden())
            #expect(committedSizes.isEmpty)
        }
    }
}
