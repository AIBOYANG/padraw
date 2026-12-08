import CoreGraphics
import Foundation
import PadrawModels

public nonisolated enum WheelGestureState: Equatable, Sendable {
    case holdingHotkey
    case stickyWaitingForClick
    case finished(SketchOrigin?)
}

public nonisolated enum WheelDecision: Equatable, Sendable {
    case commit(SketchOrigin)
    case staySticky
    case dismiss
}

public nonisolated struct WheelDisplaySnapshot: Equatable, Sendable {
    public let hoveredSector: SketchOrigin?
    public let isSticky: Bool
    public let hoveredDisabledClipboard: Bool
    public let isHoveringDeadZone: Bool
    public let pointerAngleRadians: Double?

    public init(
        hoveredSector: SketchOrigin?,
        isSticky: Bool,
        hoveredDisabledClipboard: Bool,
        isHoveringDeadZone: Bool,
        pointerAngleRadians: Double?
    ) {
        self.hoveredSector = hoveredSector
        self.isSticky = isSticky
        self.hoveredDisabledClipboard = hoveredDisabledClipboard
        self.isHoveringDeadZone = isHoveringDeadZone
        self.pointerAngleRadians = pointerAngleRadians
    }
}

public nonisolated struct WheelGestureEngine: Equatable, Sendable {
    public static let defaultDeadZoneRadius: CGFloat = 22
    public static let defaultOuterRadius: CGFloat = 98
    public static let pointerDirectionDeadBand: CGFloat = 6
    public static let stickyPointerOuterMargin: CGFloat = 24

    public let center: CGPoint
    public let initialCursorPoint: CGPoint
    public let hasClipboardImage: Bool
    public let deadZoneRadius: CGFloat
    public let outerRadius: CGFloat

    public private(set) var state: WheelGestureState = .holdingHotkey
    public private(set) var hoveredSector: SketchOrigin?

    public init(
        center: CGPoint,
        initialCursorPoint: CGPoint? = nil,
        hasClipboardImage: Bool,
        deadZoneRadius: CGFloat = defaultDeadZoneRadius,
        outerRadius: CGFloat = defaultOuterRadius
    ) {
        self.center = center
        self.initialCursorPoint = initialCursorPoint ?? center
        self.hasClipboardImage = hasClipboardImage
        self.deadZoneRadius = deadZoneRadius
        self.outerRadius = outerRadius
    }

    public func sector(at screenPoint: CGPoint) -> SketchOrigin? {
        let dx = screenPoint.x - center.x
        let dy = screenPoint.y - center.y
        guard hypot(dx, dy) > deadZoneRadius else {
            return nil
        }

        var degrees = atan2(Double(dy), Double(dx)) * 180.0 / .pi + 1e-9
        if degrees < 0 {
            degrees += 360.0
        }
        if degrees >= 360.0 {
            degrees -= 360.0
        }

        switch degrees {
        case 30.0 ..< 150.0:
            return .blankSheet
        case 150.0 ..< 270.0:
            return .clipboardImage
        default:
            return .regionCapture
        }
    }

    public func enabledSector(at screenPoint: CGPoint) -> SketchOrigin? {
        guard let candidate = sector(at: screenPoint) else {
            return nil
        }
        if candidate == .clipboardImage, !hasClipboardImage {
            return nil
        }
        return candidate
    }

    public mutating func pointerMoved(to screenPoint: CGPoint) {
        switch state {
        case .holdingHotkey:
            if distanceFromInitialCursor(to: screenPoint) <= deadZoneRadius {
                hoveredSector = nil
            } else {
                hoveredSector = enabledSector(at: screenPoint)
            }
        case .stickyWaitingForClick:
            if distance(to: screenPoint) > outerRadius {
                hoveredSector = nil
            } else {
                hoveredSector = enabledSector(at: screenPoint)
            }
        case .finished:
            return
        }
    }

    public mutating func hotkeyReleased(at screenPoint: CGPoint) -> WheelDecision {
        switch state {
        case .finished(let origin):
            return origin.map(WheelDecision.commit) ?? .dismiss
        case .stickyWaitingForClick:
            return .staySticky
        case .holdingHotkey:
            if distanceFromInitialCursor(to: screenPoint) <= deadZoneRadius {
                state = .stickyWaitingForClick
                hoveredSector = nil
                return .staySticky
            }
            guard let rawSector = sector(at: screenPoint) else {
                state = .stickyWaitingForClick
                hoveredSector = nil
                return .staySticky
            }
            if rawSector == .clipboardImage, !hasClipboardImage {
                state = .finished(nil)
                hoveredSector = nil
                return .dismiss
            }
            state = .finished(rawSector)
            hoveredSector = rawSector
            return .commit(rawSector)
        }
    }

    public mutating func clicked(at screenPoint: CGPoint) -> WheelDecision {
        if case .finished(let origin) = state {
            return origin.map(WheelDecision.commit) ?? .dismiss
        }

        let dist = distance(to: screenPoint)
        if dist > outerRadius || dist <= deadZoneRadius {
            state = .finished(nil)
            hoveredSector = nil
            return .dismiss
        }

        guard let rawSector = sector(at: screenPoint) else {
            state = .finished(nil)
            hoveredSector = nil
            return .dismiss
        }

        if rawSector == .clipboardImage, !hasClipboardImage {
            hoveredSector = nil
            return .staySticky
        }

        state = .finished(rawSector)
        hoveredSector = rawSector
        return .commit(rawSector)
    }

    public mutating func escapePressed() -> WheelDecision {
        if case .finished(let origin) = state {
            return origin.map(WheelDecision.commit) ?? .dismiss
        }
        state = .finished(nil)
        hoveredSector = nil
        return .dismiss
    }

    public func displaySnapshot(at screenPoint: CGPoint) -> WheelDisplaySnapshot {
        let distFromInitial = distanceFromInitialCursor(to: screenPoint)
        let distFromCenter = distance(to: screenPoint)
        let isSticky = state == .stickyWaitingForClick
        let withinWheel = (state == .holdingHotkey && distFromInitial > deadZoneRadius)
            || (isSticky && distFromCenter <= outerRadius)

        let hoveredDisabledClipboard = withinWheel
            && sector(at: screenPoint) == .clipboardImage
            && !hasClipboardImage
        let isHoveringDeadZone = isSticky && distFromCenter <= deadZoneRadius

        let pointerAngleRadians: Double? = {
            let hasMovedEnough = isSticky
                ? (distFromCenter > Self.pointerDirectionDeadBand
                    && distFromCenter <= outerRadius + Self.stickyPointerOuterMargin)
                : (distFromInitial > Self.pointerDirectionDeadBand
                    && distFromCenter > Self.pointerDirectionDeadBand)
            guard hasMovedEnough else { return nil }
            let dx = Double(screenPoint.x - center.x)
            let flippedY = Double(center.y - screenPoint.y)
            return atan2(flippedY, dx)
        }()

        return WheelDisplaySnapshot(
            hoveredSector: hoveredSector,
            isSticky: isSticky,
            hoveredDisabledClipboard: hoveredDisabledClipboard,
            isHoveringDeadZone: isHoveringDeadZone,
            pointerAngleRadians: pointerAngleRadians
        )
    }

    private func distance(to screenPoint: CGPoint) -> CGFloat {
        hypot(screenPoint.x - center.x, screenPoint.y - center.y)
    }

    private func distanceFromInitialCursor(to screenPoint: CGPoint) -> CGFloat {
        hypot(screenPoint.x - initialCursorPoint.x, screenPoint.y - initialCursorPoint.y)
    }
}
