import AppKit
import QuartzCore
import SwiftUI

public nonisolated enum PadrawMotionToken: CaseIterable, Sendable {
    case micro
    case control
    case wheelEnter
    case panelEnter
    case panelExit
    case stageMorph
    case ambient
}

public nonisolated struct PadrawMotionSpec: Equatable, Sendable {
    public let duration: Double
    public let bounce: Double?
    public let allowsSpatialMotion: Bool
    public let repeatsForever: Bool

    public init(
        duration: Double,
        bounce: Double?,
        allowsSpatialMotion: Bool,
        repeatsForever: Bool
    ) {
        self.duration = duration
        self.bounce = bounce
        self.allowsSpatialMotion = allowsSpatialMotion
        self.repeatsForever = repeatsForever
    }
}

public enum PadrawMotion {
    public static var systemReduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    public nonisolated static func spec(
        for token: PadrawMotionToken,
        reduceMotion: Bool
    ) -> PadrawMotionSpec {
        if reduceMotion {
            let duration: Double = switch token {
            case .micro: 0.06
            case .control: 0.10
            case .wheelEnter: 0.10
            case .panelEnter: 0.12
            case .panelExit: 0.10
            case .stageMorph: 0.14
            case .ambient: 0.0
            }
            return PadrawMotionSpec(
                duration: duration,
                bounce: nil,
                allowsSpatialMotion: false,
                repeatsForever: false
            )
        }

        switch token {
        case .micro:
            return PadrawMotionSpec(duration: 0.12, bounce: 0.0, allowsSpatialMotion: true, repeatsForever: false)
        case .control:
            return PadrawMotionSpec(duration: 0.22, bounce: 0.06, allowsSpatialMotion: true, repeatsForever: false)
        case .wheelEnter:
            return PadrawMotionSpec(duration: 0.18, bounce: 0.12, allowsSpatialMotion: true, repeatsForever: false)
        case .panelEnter:
            return PadrawMotionSpec(duration: 0.24, bounce: 0.06, allowsSpatialMotion: true, repeatsForever: false)
        case .panelExit:
            return PadrawMotionSpec(duration: 0.13, bounce: nil, allowsSpatialMotion: true, repeatsForever: false)
        case .stageMorph:
            return PadrawMotionSpec(duration: 0.26, bounce: 0.04, allowsSpatialMotion: true, repeatsForever: false)
        case .ambient:
            return PadrawMotionSpec(duration: 1.4, bounce: nil, allowsSpatialMotion: false, repeatsForever: true)
        }
    }

    public nonisolated static func animation(
        for token: PadrawMotionToken,
        reduceMotion: Bool
    ) -> Animation? {
        let motionSpec = spec(for: token, reduceMotion: reduceMotion)
        guard motionSpec.duration > 0 else { return nil }

        if reduceMotion {
            return token == .panelExit
                ? .easeIn(duration: motionSpec.duration)
                : .easeOut(duration: motionSpec.duration)
        }

        if let bounce = motionSpec.bounce {
            return .spring(duration: motionSpec.duration, bounce: bounce)
        }
        if motionSpec.repeatsForever {
            return .easeInOut(duration: motionSpec.duration).repeatForever(autoreverses: true)
        }
        return token == .panelExit
            ? .easeIn(duration: motionSpec.duration)
            : .easeOut(duration: motionSpec.duration)
    }

    public nonisolated static func spatialAnimation(
        for token: PadrawMotionToken,
        reduceMotion: Bool
    ) -> Animation? {
        guard !reduceMotion, spec(for: token, reduceMotion: false).allowsSpatialMotion else {
            return nil
        }
        return animation(for: token, reduceMotion: false)
    }

    public nonisolated static func transition(
        _ spatial: AnyTransition,
        reduceMotion: Bool
    ) -> AnyTransition {
        reduceMotion ? .opacity : spatial
    }

    public static func appKitDuration(
        for token: PadrawMotionToken,
        reduceMotion: Bool = systemReduceMotion
    ) -> TimeInterval {
        spec(for: token, reduceMotion: reduceMotion).duration
    }

    public static func appKitTimingFunction(
        for token: PadrawMotionToken,
        reduceMotion: Bool = systemReduceMotion
    ) -> CAMediaTimingFunction {
        if reduceMotion {
            switch token {
            case .panelExit:
                return CAMediaTimingFunction(name: .easeIn)
            case .ambient:
                return CAMediaTimingFunction(name: .linear)
            case .micro, .control, .wheelEnter, .panelEnter, .stageMorph:
                return CAMediaTimingFunction(name: .easeOut)
            }
        }

        switch token {
        case .micro:
            return CAMediaTimingFunction(controlPoints: 0.2, 0.0, 0.0, 1.0)
        case .control:
            return CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        case .wheelEnter:
            return CAMediaTimingFunction(controlPoints: 0.18, 1.12, 0.32, 1.0)
        case .panelEnter:
            return CAMediaTimingFunction(controlPoints: 0.2, 1.04, 0.32, 1.0)
        case .panelExit:
            return CAMediaTimingFunction(name: .easeIn)
        case .stageMorph:
            return CAMediaTimingFunction(controlPoints: 0.22, 1.02, 0.34, 1.0)
        case .ambient:
            return CAMediaTimingFunction(name: .easeInEaseOut)
        }
    }

    public static func animate(
        _ token: PadrawMotionToken,
        reduceMotion: Bool = systemReduceMotion,
        _ body: () -> Void
    ) {
        if reduceMotion {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction, body)
            return
        }
        withAnimation(animation(for: token, reduceMotion: false), body)
    }

    public static func animateOpacity(
        _ token: PadrawMotionToken,
        reduceMotion: Bool = systemReduceMotion,
        _ body: () -> Void
    ) {
        withAnimation(animation(for: token, reduceMotion: reduceMotion), body)
    }

    public nonisolated static func popoverLayoutAnimation(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        let duration = spec(for: .control, reduceMotion: false).duration
        return .spring(duration: duration, bounce: 0)
    }
}
