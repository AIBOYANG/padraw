import CoreGraphics
import Observation
import PadrawDesign
import PadrawModels
import SwiftUI

nonisolated enum LaunchWheelPresentationPhase: Equatable, Sendable {
    case entering
    case visible
    case committing(SketchOrigin)
    case cancelling
}

nonisolated enum LaunchWheelTiming {
    static let regionCaptureExitSleep: Duration = .milliseconds(80)
    static let standardExitSleep: Duration = .milliseconds(110)
    static let reduceMotionExitSleep: Duration = .milliseconds(100)

    static let regionCaptureFadeSeconds: Double = 0.075
    static let standardFadeSeconds: Double = 0.11
    static let reduceMotionFadeSeconds: Double = 0.095

    static func exitSleepDuration(for origin: SketchOrigin?, reduceMotion: Bool) -> Duration {
        if origin == .regionCapture {
            return regionCaptureExitSleep
        }
        return reduceMotion ? reduceMotionExitSleep : standardExitSleep
    }

    static func phaseAnimation(
        for phase: LaunchWheelPresentationPhase,
        reduceMotion: Bool
    ) -> Animation? {
        switch phase {
        case .entering:
            return nil
        case .visible:
            return PadrawMotion.animation(for: .wheelEnter, reduceMotion: reduceMotion)
        case .committing(.regionCapture):
            return .easeIn(duration: regionCaptureFadeSeconds)
        case .committing, .cancelling:
            return .easeIn(duration: reduceMotion ? reduceMotionFadeSeconds : standardFadeSeconds)
        }
    }
}

@Observable
final class WheelPointerState {
    var angleRadians: Double?
}

@Observable
final class LaunchWheelDisplayState {
    var hoveredSector: SketchOrigin?
    var hasClipboardImage = false
    var isSticky = false
    var hoveredDisabledClipboard = false
    var isHoveringDeadZone = false
    let pointerState = WheelPointerState()
    var disabledTapTick: Int = 0
    var presentationPhase: LaunchWheelPresentationPhase = .entering
    var activeStyle: LaunchWheelStyleVariant = .liquidGlass
}

nonisolated enum LaunchWheelMetrics {
    static let canvasSize = CGSize(width: 248, height: 248)
    static let outerRadius: CGFloat = WheelGestureEngine.defaultOuterRadius
    static let deadZoneRadius: CGFloat = WheelGestureEngine.defaultDeadZoneRadius
    static let visibleEdgePadding: CGFloat = 26
    static let visibleEdgeRadius: CGFloat = outerRadius + visibleEdgePadding
    static let labelRingRadius: CGFloat = 60
}

nonisolated struct SectorSpec: Sendable {
    let origin: SketchOrigin
    let title: String
    let symbolName: String
    let startDegrees: Double
    let endDegrees: Double
    let midDegrees: Double

    var start: Angle { .degrees(startDegrees) }
    var end: Angle { .degrees(endDegrees) }

    var radialUnitVector: CGSize {
        let radians = midDegrees * .pi / 180.0
        return CGSize(width: cos(radians), height: sin(radians))
    }

    func offset(atRadius radius: CGFloat) -> CGSize {
        let unit = radialUnitVector
        return CGSize(width: unit.width * radius, height: unit.height * radius)
    }

    var labelOffset: CGSize {
        offset(atRadius: LaunchWheelMetrics.labelRingRadius)
    }

    private static func swiftUISector(
        origin: SketchOrigin,
        title: String,
        symbolName: String,
        swiftUIMidDegrees: Double,
        spanDegrees: Double = 120
    ) -> SectorSpec {
        let halfSpan = spanDegrees / 2
        return SectorSpec(
            origin: origin,
            title: title,
            symbolName: symbolName,
            startDegrees: swiftUIMidDegrees - halfSpan,
            endDegrees: swiftUIMidDegrees + halfSpan,
            midDegrees: swiftUIMidDegrees
        )
    }

    static let all: [SectorSpec] = [
        swiftUISector(
            origin: .blankSheet,
            title: "空白画纸",
            symbolName: "square.and.pencil",
            swiftUIMidDegrees: 270
        ),
        swiftUISector(
            origin: .regionCapture,
            title: "框选截图",
            symbolName: "viewfinder",
            swiftUIMidDegrees: 30
        ),
        swiftUISector(
            origin: .clipboardImage,
            title: "剪贴板图片",
            symbolName: "clipboard",
            swiftUIMidDegrees: 150
        ),
    ]

    static func midAngleDegrees(for origin: SketchOrigin) -> Double {
        switch origin {
        case .blankSheet: 270
        case .regionCapture: 30
        case .clipboardImage: 150
        }
    }

    static func shortestAngularDelta(from current: Double, to target: Double) -> Double {
        let raw = (target - current).truncatingRemainder(dividingBy: 360.0)
        if raw > 180.0 { return raw - 360.0 }
        if raw < -180.0 { return raw + 360.0 }
        return raw
    }
}
