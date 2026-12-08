import AppKit
import SwiftUI
@testable import StageUI
import Testing

@MainActor
final class TestStageResizeEventTracker: StageResizeEventTracking {
    private var queuedEvents: [NSEvent] = []
    private let timeout: TimeInterval

    init(timeout: TimeInterval = 1.0) {
        self.timeout = timeout
    }

    func enqueue(_ event: NSEvent) {
        queuedEvents.append(event)
    }

    func postWakeup(subtype: Int16, windowNumber: Int) {
        if let event = StageResizeContainerView.makeWakeupEvent(
            subtype: subtype,
            windowNumber: windowNumber
        ) {
            queuedEvents.insert(event, at: 0)
        }
    }

    func trackEvents(
        in _: NSWindow,
        handler: (NSEvent?, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {
        var shouldStop: ObjCBool = false
        let deadline = Date().addingTimeInterval(timeout)
        while !shouldStop.boolValue, Date() < deadline {
            if !queuedEvents.isEmpty {
                let nextEvent = queuedEvents.removeFirst()
                handler(nextEvent, &shouldStop)
                continue
            }
            RunLoop.main.run(
                mode: .eventTracking,
                before: Date().addingTimeInterval(0.005)
            )
        }
    }
}

@MainActor
@Suite("StageResizeContainerView hit testing and hosting configuration")
struct StageResizeContainerTests {
    @Test("Disables NSHostingView intrinsic sizing and routes edge hits to non-movable resize handle")
    func hitTestRoutesEdgesOnlyWhenResizingEnabled() {
        let hostingView = NSHostingView(rootView: Color.clear)
        let container = StageResizeContainerView(hostingView: hostingView)
        container.frame = CGRect(origin: .zero, size: StageWindowGeometry.defaultStageSize)
        container.layoutSubtreeIfNeeded()

        #expect(hostingView.sizingOptions.isEmpty)
        #expect(container.acceptsFirstMouse(for: nil) == true)
        #expect(container.mouseDownCanMoveWindow == true)

        let cornerHit = container.hitTest(CGPoint(x: 3, y: 3))
        #expect(cornerHit != nil)
        #expect(cornerHit?.mouseDownCanMoveWindow == false)
        #expect(cornerHit?.acceptsFirstMouse(for: nil) == true)

        let buttonAreaHit = container.hitTest(CGPoint(x: 12, y: 9))
        #expect(buttonAreaHit != nil)
        #expect(buttonAreaHit !== cornerHit)

        container.isResizingEnabled = false
        let disabledCornerHit = container.hitTest(CGPoint(x: 3, y: 3))
        #expect(disabledCornerHit !== cornerHit)
    }

    @Test("Resetting hover state clears resize cursor even when resizing becomes disabled mid-interaction")
    func hoverResetClearsCursorWhenDisabled() {
        let hostingView = NSHostingView(rootView: Color.clear)
        let container = StageResizeContainerView(hostingView: hostingView)
        container.frame = CGRect(origin: .zero, size: StageWindowGeometry.defaultStageSize)
        container.layoutSubtreeIfNeeded()

        var bottomLeftStates: [Bool] = []
        container.onHoverBottomLeftChange = { bottomLeftStates.append($0) }

        container.isResizingEnabled = false
        container.resetHoverState()
        #expect(bottomLeftStates.isEmpty)
    }

    @Test("Escape wakeup event immediately exits resize tracking and rolls back frame without mouse movement")
    func escapeWakeupRollsBackWithoutMouseMovement() throws {
        _ = NSApplication.shared
        let hostingView = NSHostingView(rootView: Color.clear)
        let container = StageResizeContainerView(hostingView: hostingView)
        let eventTracker = TestStageResizeEventTracker()
        container.eventTracker = eventTracker
        let initialFrame = CGRect(x: 200, y: 200, width: 480, height: 396)
        let panel = NSPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.contentView = container
        panel.setFrame(initialFrame, display: false)
        container.layoutSubtreeIfNeeded()

        var committedSizes: [NSSize] = []
        container.onResizeCommitted = { committedSizes.append($0) }

        let handleView = try #require(container.hitTest(CGPoint(x: 2, y: 2)))
        let mouseDown = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: CGPoint(x: 2, y: 2),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))

        var didMutateDuringDrag = false
        nonisolated(unsafe) let targetContainer = container
        let timer = Timer(timeInterval: 0.02, repeats: false) { _ in
            MainActor.assumeIsolated {
                panel.setFrame(CGRect(x: 120, y: 200, width: 560, height: 396), display: false)
                didMutateDuringDrag = (panel.frame.width == 560)
                targetContainer.postTrackingWakeup(
                    subtype: StageResizeContainerView.escapeWakeupSubtype,
                    windowNumber: panel.windowNumber
                )
            }
        }
        RunLoop.main.add(timer, forMode: .eventTracking)
        handleView.mouseDown(with: mouseDown)

        #expect(didMutateDuringDrag == true)
        #expect(container.isTrackingResize == false)
        #expect(panel.frame == initialFrame)
        #expect(committedSizes.isEmpty)
    }

    @Test("Disabling resizing mid-drag immediately rolls back uncommitted drag frame before error placement")
    func disablingResizingMidDragRollsBackUncommittedFrame() throws {
        _ = NSApplication.shared
        let hostingView = NSHostingView(rootView: Color.clear)
        let container = StageResizeContainerView(hostingView: hostingView)
        container.eventTracker = TestStageResizeEventTracker()
        let initialFrame = CGRect(x: 300, y: 200, width: 480, height: 396)
        let panel = NSPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.contentView = container
        panel.setFrame(initialFrame, display: false)
        container.layoutSubtreeIfNeeded()

        var committedSizes: [NSSize] = []
        container.onResizeCommitted = { committedSizes.append($0) }

        let handleView = try #require(container.hitTest(CGPoint(x: 478, y: 394)))
        let mouseDown = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: CGPoint(x: 478, y: 394),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 1
        ))

        var frameImmediatelyAfterDisable: CGRect?
        nonisolated(unsafe) let targetContainer = container
        let timer = Timer(timeInterval: 0.02, repeats: false) { _ in
            MainActor.assumeIsolated {
                panel.setFrame(CGRect(x: 300, y: 200, width: 560, height: 456), display: false)
                targetContainer.isResizingEnabled = false
                frameImmediatelyAfterDisable = panel.frame
            }
        }
        RunLoop.main.add(timer, forMode: .eventTracking)
        handleView.mouseDown(with: mouseDown)

        #expect(frameImmediatelyAfterDisable == initialFrame)
        #expect(panel.frame == initialFrame)
        #expect(container.isTrackingResize == false)
        #expect(committedSizes.isEmpty)
    }

    @Test("No non-movable resize subview covers interior or top-bar background drag regions")
    func resizeHandlesNeverSubtractWindowBackgroundDragRegion() {
        let hostingView = NSHostingView(rootView: Color.clear)
        let container = StageResizeContainerView(hostingView: hostingView)
        container.frame = CGRect(origin: .zero, size: StageWindowGeometry.defaultStageSize)
        container.layoutSubtreeIfNeeded()

        let nonMovableSubviews = container.subviews.filter { !$0.isHidden && !$0.mouseDownCanMoveWindow }
        #expect(nonMovableSubviews.count == 8)

        let interiorTopBar = CGPoint(x: container.bounds.midX, y: container.bounds.maxY - 22)
        let interiorCenter = CGPoint(x: container.bounds.midX, y: container.bounds.midY)
        for subview in nonMovableSubviews {
            #expect(!subview.frame.contains(interiorTopBar))
            #expect(!subview.frame.contains(interiorCenter))
        }
    }

    @Test("DragEscapeHotKeySession registers and unregisters Carbon Esc hotkey cleanly")
    func dragEscapeHotKeyRegistersAndInvalidates() {
        let session = DragEscapeHotKeySession(onEscape: {})
        #expect(session.isRegistered == true)
        session.invalidate()
        #expect(session.isRegistered == false)
    }
}
