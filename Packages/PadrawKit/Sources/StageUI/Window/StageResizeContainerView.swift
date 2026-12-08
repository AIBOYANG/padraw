import AppKit
import QuartzCore
import SwiftUI

@MainActor
protocol StageResizeEventTracking: AnyObject {
    func trackEvents(
        in window: NSWindow,
        handler: (NSEvent?, UnsafeMutablePointer<ObjCBool>) -> Void
    )
    func postWakeup(subtype: Int16, windowNumber: Int)
}

@MainActor
final class AppKitStageResizeEventTracker: StageResizeEventTracking {
    func trackEvents(
        in window: NSWindow,
        handler: (NSEvent?, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {
        // AppKit only drains HIToolbox/Carbon hot-key events (.systemDefined subtype 6)
        // during modal tracking when the event mask is `.any`.
        window.trackEvents(
            matching: .any,
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking,
            handler: handler
        )
    }

    func postWakeup(subtype: Int16, windowNumber: Int) {
        guard let event = StageResizeContainerView.makeWakeupEvent(
            subtype: subtype,
            windowNumber: windowNumber
        ) else {
            return
        }
        NSApp?.postEvent(event, atStart: true)
    }
}

@MainActor
final class StageResizeContainerView: NSView {
    private static let escapeKeyCode: UInt16 = 53
    private static let carbonHotKeyPressedSubtype: Int16 = 6
    private static let carbonHotKeyReleasedSubtype: Int16 = 9
    static let escapeWakeupSubtype: Int16 = 0x5052
    static let abortWakeupSubtype: Int16 = 0x5053

    private let hostingView: NSView
    private let resizeHandles: [StageResizeEdge: StageResizeHandleView]

    private var hoverTrackingArea: NSTrackingArea?
    private nonisolated(unsafe) var globalHoverMonitor: Any?
    private var activeHoverEdge: StageResizeEdge?
    private var hasAppliedResizeCursor = false
    private var isHoveringBottomLeft = false
    private var activeDragRollbackFrame: CGRect?

    private(set) var isTrackingResize = false
    var eventTracker: any StageResizeEventTracking = AppKitStageResizeEventTracker()
    var mouseLocationProvider: () -> NSPoint = { NSEvent.mouseLocation }

    var isResizingEnabled = true {
        didSet {
            for handle in resizeHandles.values {
                handle.isHidden = !isResizingEnabled
                window?.invalidateCursorRects(for: handle)
            }
            syncGlobalHoverMonitor()
            if !isResizingEnabled {
                resetHoverState()
                if isTrackingResize, let window {
                    if let rollbackFrame = activeDragRollbackFrame {
                        applyFrameWithoutAnimation(rollbackFrame, to: window)
                    }
                    postTrackingWakeup(
                        subtype: Self.abortWakeupSubtype,
                        windowNumber: window.windowNumber
                    )
                }
            }
        }
    }

    var onHoverBottomLeftChange: ((Bool) -> Void)?
    var onBeginUserFrameChange: (() -> CGRect?)?
    var onResizeCommitted: ((NSSize) -> Void)?
    var onResetToDefaultSize: (() -> Void)?

    init<Content: View>(hostingView: NSHostingView<Content>) {
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.autoresizingMask = [.width, .height]
        self.hostingView = hostingView

        var handles: [StageResizeEdge: StageResizeHandleView] = [:]
        for edge in StageResizeEdge.allCases {
            handles[edge] = StageResizeHandleView(edge: edge)
        }
        self.resizeHandles = handles

        super.init(frame: hostingView.frame)

        translatesAutoresizingMaskIntoConstraints = true
        autoresizingMask = [.width, .height]

        hostingView.frame = bounds
        addSubview(hostingView)

        let orderedEdges: [StageResizeEdge] = [
            .left, .right, .top, .bottom,
            .bottomLeft, .bottomRight, .topLeft, .topRight,
        ]
        for edge in orderedEdges {
            guard let handle = resizeHandles[edge] else { continue }
            handle.translatesAutoresizingMaskIntoConstraints = true
            handle.onMouseDown = { [weak self] event in
                self?.handleResizeMouseDown(with: event, edge: edge)
            }
            handle.onHoverChange = { [weak self] isHovering in
                guard let self, !self.isTrackingResize else { return }
                if edge == .bottomLeft {
                    self.setBottomLeftHovered(isHovering)
                }
            }
            addSubview(handle)
        }
        layoutResizeHandles()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        removeGlobalHoverMonitor()
    }

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        hostingView.frame = bounds
        layoutResizeHandles()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            BackgroundCursorBridge.enableIfAvailable()
        }
        invalidateHandleCursorRects()
        syncGlobalHoverMonitor()
    }

    private func syncGlobalHoverMonitor() {
        if window != nil, isResizingEnabled {
            installGlobalHoverMonitorIfNeeded()
        } else {
            removeGlobalHoverMonitor()
        }
    }

    private func installGlobalHoverMonitorIfNeeded() {
        guard globalHoverMonitor == nil else { return }
        globalHoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleGlobalMouseMoved()
            }
        }
    }

    private func removeGlobalHoverMonitor() {
        guard let monitor = globalHoverMonitor else { return }
        NSEvent.removeMonitor(monitor)
        globalHoverMonitor = nil
    }

    private func handleGlobalMouseMoved() {
        guard let window, window.isVisible, isResizingEnabled, !isTrackingResize else {
            if activeHoverEdge != nil || hasAppliedResizeCursor {
                resetHoverState()
            }
            return
        }
        let screenPoint = mouseLocationProvider()
        guard window.frame.contains(screenPoint),
              NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0) == window.windowNumber else {
            if activeHoverEdge != nil || hasAppliedResizeCursor {
                resetHoverState()
            }
            return
        }
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        updateHoverState(forWindowPoint: windowPoint)
    }

    private func layoutResizeHandles() {
        let w = bounds.width
        let h = bounds.height
        let edge = StageWindowGeometry.edgeThickness
        let arm = StageWindowGeometry.cornerArmLength
        let horizSpan = max(0, w - arm * 2)
        let vertSpan = max(0, h - arm * 2)

        let frames: [StageResizeEdge: CGRect] = [
            .left: CGRect(x: 0, y: arm, width: edge, height: vertSpan),
            .right: CGRect(x: max(0, w - edge), y: arm, width: edge, height: vertSpan),
            .bottom: CGRect(x: arm, y: 0, width: horizSpan, height: edge),
            .top: CGRect(x: arm, y: max(0, h - edge), width: horizSpan, height: edge),
            .bottomLeft: CGRect(x: 0, y: 0, width: min(arm, w), height: min(arm, h)),
            .bottomRight: CGRect(x: max(0, w - arm), y: 0, width: min(arm, w), height: min(arm, h)),
            .topLeft: CGRect(x: 0, y: max(0, h - arm), width: min(arm, w), height: min(arm, h)),
            .topRight: CGRect(x: max(0, w - arm), y: max(0, h - arm), width: min(arm, w), height: min(arm, h)),
        ]

        for (resizeEdge, frame) in frames {
            if let handle = resizeHandles[resizeEdge], handle.frame != frame {
                handle.frame = frame
            }
        }
        invalidateHandleCursorRects()
    }

    private func invalidateHandleCursorRects() {
        guard let window else { return }
        for handle in resizeHandles.values {
            window.invalidateCursorRects(for: handle)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = convert(point, from: superview)
        guard localPoint.x >= bounds.minX, localPoint.x <= bounds.maxX,
              localPoint.y >= bounds.minY, localPoint.y <= bounds.maxY else {
            return nil
        }
        if isResizingEnabled,
           let edge = StageWindowGeometry.hitTestResizeEdge(point: localPoint, in: bounds),
           let handle = resizeHandles[edge] {
            return handle
        }
        return hostingView.hitTest(localPoint) ?? self
    }

    override func mouseEntered(with event: NSEvent) {
        updateHoverState(forWindowPoint: event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHoverState(forWindowPoint: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        guard !isTrackingResize else { return }
        resetHoverState()
    }

    func resetHoverState() {
        if activeHoverEdge != nil || hasAppliedResizeCursor {
            activeHoverEdge = nil
            hasAppliedResizeCursor = false
            NSCursor.arrow.set()
        }
        setBottomLeftHovered(false)
    }

    private func setBottomLeftHovered(_ hovering: Bool) {
        if hovering != isHoveringBottomLeft {
            isHoveringBottomLeft = hovering
            onHoverBottomLeftChange?(hovering)
        }
    }

    private func updateHoverState(forWindowPoint windowPoint: NSPoint) {
        guard !isTrackingResize else { return }
        let localPoint = convert(windowPoint, from: nil)
        let edge = isResizingEnabled
            ? StageWindowGeometry.hitTestResizeEdge(point: localPoint, in: bounds)
            : nil
        applyHoverEdge(edge)
    }

    private func applyHoverEdge(_ edge: StageResizeEdge?) {
        if let edge {
            edge.cursor.set()
            hasAppliedResizeCursor = true
        } else if activeHoverEdge != nil || hasAppliedResizeCursor {
            hasAppliedResizeCursor = false
            NSCursor.arrow.set()
        }
        activeHoverEdge = edge
        setBottomLeftHovered(edge == .bottomLeft)
    }

    private func refreshHoverFromCurrentPointer(in window: NSWindow) {
        let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        updateHoverState(forWindowPoint: windowPoint)
    }

    private func handleResizeMouseDown(with event: NSEvent, edge: StageResizeEdge) {
        guard isResizingEnabled, let window else { return }

        let interruptedTargetFrame = onBeginUserFrameChange?()
        let concreteDisplayFrame = Self.primaryVisibleFrame(for: window)

        if event.clickCount == 2, edge.isCorner {
            let anchorFrame = interruptedTargetFrame ?? window.frame
            let resetRect = StageWindowGeometry.resetFrame(
                from: anchorFrame,
                defaultSize: StageWindowGeometry.defaultStageSize,
                visibleFrame: concreteDisplayFrame
            )
            applyFrameWithoutAnimation(resetRect, to: window)
            window.invalidateShadow()
            onResetToDefaultSize?()
            refreshHoverFromCurrentPointer(in: window)
            return
        }

        let currentFrame = window.frame
        let dragBoundsFrame = Self.dragVisibleFrame(for: window)
        let maxAllowedSize = StageWindowGeometry.effectiveMaximumStageSize(
            in: concreteDisplayFrame,
            minSize: StageWindowGeometry.minimumStageSize,
            maxSize: StageWindowGeometry.maximumStageSize
        )
        let rollbackFrame = Self.validStageFrame(
            from: interruptedTargetFrame ?? currentFrame,
            maxAllowedSize: maxAllowedSize,
            visibleFrame: concreteDisplayFrame
        )
        let dragStartFrame = Self.validStageFrame(
            from: currentFrame,
            maxAllowedSize: maxAllowedSize,
            visibleFrame: concreteDisplayFrame
        )
        let initialMouseLocation = mouseLocationProvider()

        isTrackingResize = true
        activeDragRollbackFrame = rollbackFrame
        activeHoverEdge = edge
        hasAppliedResizeCursor = true
        edge.cursor.set()
        var cancelled = false
        var abortedByStateChange = false
        var globalEscapePressed = false
        var didApplyDrag = false
        let windowNumber = window.windowNumber

        var isDispatchingSystemDefined = false
        let escapeHotKey = DragEscapeHotKeySession(onEscape: { [weak self] in
            globalEscapePressed = true
            if !isDispatchingSystemDefined {
                self?.postTrackingWakeup(
                    subtype: Self.escapeWakeupSubtype,
                    windowNumber: windowNumber
                )
            }
        })
        let fallbackGlobalEscapeMonitor: Any? = escapeHotKey.isRegistered
            ? nil
            : NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] monitorEvent in
                if monitorEvent.keyCode == Self.escapeKeyCode {
                    globalEscapePressed = true
                    self?.postTrackingWakeup(
                        subtype: Self.escapeWakeupSubtype,
                        windowNumber: windowNumber
                    )
                }
            }

        defer {
            escapeHotKey.invalidate()
            if let fallbackGlobalEscapeMonitor {
                NSEvent.removeMonitor(fallbackGlobalEscapeMonitor)
            }
            activeDragRollbackFrame = nil
            isTrackingResize = false
            refreshHoverFromCurrentPointer(in: window)
        }

        eventTracker.trackEvents(in: window) { [weak self] trackedEvent, stop in
            guard let self, let trackedEvent else {
                stop.pointee = true
                return
            }

            if trackedEvent.type == .systemDefined,
               trackedEvent.subtype.rawValue == Self.carbonHotKeyPressedSubtype
                || trackedEvent.subtype.rawValue == Self.carbonHotKeyReleasedSubtype {
                isDispatchingSystemDefined = true
                NSApp?.sendEvent(trackedEvent)
                isDispatchingSystemDefined = false
            }

            if !self.isResizingEnabled
                || (trackedEvent.type == .applicationDefined && trackedEvent.subtype.rawValue == Self.abortWakeupSubtype) {
                abortedByStateChange = true
                stop.pointee = true
                return
            }

            if globalEscapePressed
                || (trackedEvent.type == .applicationDefined && trackedEvent.subtype.rawValue == Self.escapeWakeupSubtype) {
                cancelled = true
                self.applyFrameWithoutAnimation(rollbackFrame, to: window)
                stop.pointee = true
                return
            }

            switch trackedEvent.type {
            case .leftMouseDragged:
                let currentMouse = self.mouseLocationProvider()
                let delta = CGSize(
                    width: currentMouse.x - initialMouseLocation.x,
                    height: currentMouse.y - initialMouseLocation.y
                )
                let nextFrame = StageWindowGeometry.resizedFrame(
                    from: dragStartFrame,
                    edge: edge,
                    pointerDelta: delta,
                    minSize: StageWindowGeometry.minimumStageSize,
                    maxSize: maxAllowedSize,
                    visibleFrame: dragBoundsFrame
                )
                didApplyDrag = true
                self.applyFrameWithoutAnimation(nextFrame, to: window)
                edge.cursor.set()

            case .keyDown where trackedEvent.keyCode == Self.escapeKeyCode:
                cancelled = true
                self.applyFrameWithoutAnimation(rollbackFrame, to: window)
                stop.pointee = true

            case .leftMouseUp:
                stop.pointee = true

            default:
                break
            }
        }

        window.invalidateShadow()
        if !cancelled, !abortedByStateChange, isResizingEnabled {
            let finalSize = window.frame.size
            let didChangeSize = abs(finalSize.width - currentFrame.width) >= 0.5
                || abs(finalSize.height - currentFrame.height) >= 0.5
            if didApplyDrag, didChangeSize {
                let committedSize = StageWindowGeometry.clampedCommittedSize(
                    finalSize,
                    minSize: StageWindowGeometry.minimumStageSize,
                    maxSize: maxAllowedSize
                )
                if abs(finalSize.width - committedSize.width) >= 0.5
                    || abs(finalSize.height - committedSize.height) >= 0.5 {
                    let clampedFrame = StageWindowGeometry.resetFrame(
                        from: window.frame,
                        defaultSize: committedSize,
                        visibleFrame: concreteDisplayFrame
                    )
                    applyFrameWithoutAnimation(clampedFrame, to: window)
                }
                onResizeCommitted?(committedSize)
            } else if interruptedTargetFrame != nil
                || finalSize.width < StageWindowGeometry.minimumStageSize.width
                || finalSize.height < StageWindowGeometry.minimumStageSize.height {
                applyFrameWithoutAnimation(rollbackFrame, to: window)
                window.invalidateShadow()
            }
        }
    }

    private func applyFrameWithoutAnimation(_ frame: CGRect, to window: NSWindow) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            window.animator().setFrame(frame, display: true)
        }
        window.setFrame(frame, display: true, animate: false)
        CATransaction.commit()
    }

    func postTrackingWakeup(subtype: Int16, windowNumber: Int) {
        eventTracker.postWakeup(subtype: subtype, windowNumber: windowNumber)
    }

    static func makeWakeupEvent(subtype: Int16, windowNumber: Int) -> NSEvent? {
        NSEvent.otherEvent(
            with: .applicationDefined,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: windowNumber,
            context: nil,
            subtype: subtype,
            data1: 0,
            data2: 0
        )
    }

    private static func validStageFrame(
        from candidateFrame: CGRect,
        maxAllowedSize: CGSize,
        visibleFrame: CGRect
    ) -> CGRect {
        let minSize = StageWindowGeometry.minimumStageSize
        guard candidateFrame.width < minSize.width || candidateFrame.height < minSize.height else {
            return candidateFrame
        }
        let clampedSize = StageWindowGeometry.clampedCommittedSize(
            CGSize(
                width: max(candidateFrame.width, minSize.width),
                height: max(candidateFrame.height, minSize.height)
            ),
            minSize: minSize,
            maxSize: maxAllowedSize
        )
        return StageWindowGeometry.resetFrame(
            from: candidateFrame,
            defaultSize: clampedSize,
            visibleFrame: visibleFrame
        )
    }

    private static func primaryVisibleFrame(for window: NSWindow) -> CGRect {
        let screens = NSScreen.screens.map(\.visibleFrame)
        if let best = StageWindowGeometry.primaryVisibleFrame(for: window.frame, in: screens) {
            return best
        }
        let fallback = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        return fallback?.visibleFrame ?? CGRect(origin: .zero, size: StageWindowGeometry.maximumStageSize)
    }

    private static func dragVisibleFrame(for window: NSWindow) -> CGRect {
        let intersecting = NSScreen.screens.filter { $0.frame.intersects(window.frame) }
        if !intersecting.isEmpty {
            return intersecting.dropFirst().reduce(intersecting[0].visibleFrame) { partial, screen in
                partial.union(screen.visibleFrame)
            }
        }
        return primaryVisibleFrame(for: window)
    }
}
