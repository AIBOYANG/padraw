import AppKit
import PadrawModels
import SwiftUI

struct LaunchWheelPanelCallbacks {
    var onPointerMoved: (CGPoint) -> Void
    var onLeftClick: (CGPoint) -> Void
    var onRightClick: () -> Void
    var onEscape: () -> Void
}

@MainActor
protocol LaunchWheelPanelControlling: AnyObject {
    var isCurrentlyVisible: Bool { get }
    func present(around cursorScreenPoint: CGPoint, callbacks: LaunchWheelPanelCallbacks) -> CGPoint
    func beginExitPassThrough()
    func finishOrderOut()
}

final class LaunchWheelPanel: NSPanel, LaunchWheelPanelControlling {
    private static let escapeKeyCode: UInt16 = 53
    private static let monitoredEvents: NSEvent.EventTypeMask = [
        .mouseMoved,
        .leftMouseDragged,
        .leftMouseDown,
        .rightMouseDown,
        .keyDown,
    ]

    private var callbacks: LaunchWheelPanelCallbacks?
    private var monitorTokens: [Any] = []

    init(displayState: LaunchWheelDisplayState) {
        super.init(
            contentRect: NSRect(origin: .zero, size: LaunchWheelView.canvasSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        appearance = NSAppearance(named: .darkAqua)
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false

        let hostingView = NSHostingView(rootView: LaunchWheelView(state: displayState))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hostingView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    var isCurrentlyVisible: Bool { isVisible }

    func present(around cursorScreenPoint: CGPoint, callbacks: LaunchWheelPanelCallbacks) -> CGPoint {
        tearDownMonitors()
        ignoresMouseEvents = false

        let visibleFrame = Self.visibleFrame(containing: cursorScreenPoint)
        let frame = Self.clampedFrame(
            around: cursorScreenPoint,
            size: LaunchWheelView.canvasSize,
            visibleFrame: visibleFrame,
            visibleEdgeRadius: LaunchWheelView.visibleEdgeRadius
        )
        setFrame(frame, display: true)

        self.callbacks = callbacks
        installMonitors()
        orderFrontRegardless()

        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func beginExitPassThrough() {
        tearDownMonitors()
        callbacks = nil
        ignoresMouseEvents = true
    }

    func finishOrderOut() {
        tearDownMonitors()
        callbacks = nil
        ignoresMouseEvents = false
        orderOut(nil)
    }

    func dismissPanel() {
        finishOrderOut()
    }

    nonisolated static func clampedFrame(
        around cursorPoint: CGPoint,
        size: CGSize,
        visibleFrame: CGRect?,
        visibleEdgeRadius: CGFloat = LaunchWheelMetrics.visibleEdgeRadius
    ) -> CGRect {
        var centerX = cursorPoint.x
        var centerY = cursorPoint.y

        if let bounds = visibleFrame {
            let effectiveRadiusX = min(visibleEdgeRadius, size.width / 2)
            let effectiveRadiusY = min(visibleEdgeRadius, size.height / 2)

            if bounds.width <= effectiveRadiusX * 2 {
                centerX = bounds.midX
            } else {
                centerX = min(
                    max(centerX, bounds.minX + effectiveRadiusX),
                    bounds.maxX - effectiveRadiusX
                )
            }

            if bounds.height <= effectiveRadiusY * 2 {
                centerY = bounds.midY
            } else {
                centerY = min(
                    max(centerY, bounds.minY + effectiveRadiusY),
                    bounds.maxY - effectiveRadiusY
                )
            }
        }

        return CGRect(
            x: centerX - size.width / 2,
            y: centerY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private static func visibleFrame(containing point: CGPoint) -> CGRect? {
        let matchingScreen = NSScreen.screens.first { $0.frame.contains(point) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        return matchingScreen?.visibleFrame
    }

    private func installMonitors() {
        if let globalToken = NSEvent.addGlobalMonitorForEvents(
            matching: Self.monitoredEvents,
            handler: { [weak self] event in
                self?.handleEvent(event)
            }
        ) {
            monitorTokens.append(globalToken)
        }

        if let localToken = NSEvent.addLocalMonitorForEvents(
            matching: Self.monitoredEvents,
            handler: { [weak self] event in
                guard let self else { return event }
                return self.handleEvent(event) ? nil : event
            }
        ) {
            monitorTokens.append(localToken)
        }
    }

    private func tearDownMonitors() {
        for token in monitorTokens {
            NSEvent.removeMonitor(token)
        }
        monitorTokens.removeAll()
    }

    @discardableResult
    private func handleEvent(_ event: NSEvent) -> Bool {
        guard let callbacks else { return false }

        switch event.type {
        case .mouseMoved, .leftMouseDragged:
            callbacks.onPointerMoved(NSEvent.mouseLocation)
            return false
        case .leftMouseDown:
            callbacks.onLeftClick(NSEvent.mouseLocation)
            return true
        case .rightMouseDown:
            callbacks.onRightClick()
            return true
        case .keyDown where event.keyCode == Self.escapeKeyCode:
            callbacks.onEscape()
            return true
        default:
            return false
        }
    }
}
