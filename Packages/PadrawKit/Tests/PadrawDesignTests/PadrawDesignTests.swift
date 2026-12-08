import AppKit
import Observation
import PadrawDesign
import QuartzCore
import SwiftUI
import Testing

private final class SpyHapticPerformer: NSObject, NSHapticFeedbackPerformer {
    var recorded: [(pattern: NSHapticFeedbackManager.FeedbackPattern, time: NSHapticFeedbackManager.PerformanceTime)] = []

    func perform(
        _ pattern: NSHapticFeedbackManager.FeedbackPattern,
        performanceTime: NSHapticFeedbackManager.PerformanceTime
    ) {
        recorded.append((pattern, performanceTime))
    }
}

@Suite("PadrawDesign motion, haptics, and Reduce Motion contracts")
struct PadrawDesignTests {
    @Test("Normal motion specs match desktop macOS cadence for every token")
    func normalMotionSpecs() {
        #expect(
            PadrawMotion.spec(for: .micro, reduceMotion: false)
                == PadrawMotionSpec(duration: 0.12, bounce: 0.0, allowsSpatialMotion: true, repeatsForever: false)
        )
        #expect(
            PadrawMotion.spec(for: .control, reduceMotion: false)
                == PadrawMotionSpec(duration: 0.22, bounce: 0.06, allowsSpatialMotion: true, repeatsForever: false)
        )
        #expect(
            PadrawMotion.spec(for: .wheelEnter, reduceMotion: false)
                == PadrawMotionSpec(duration: 0.18, bounce: 0.12, allowsSpatialMotion: true, repeatsForever: false)
        )
        #expect(
            PadrawMotion.spec(for: .panelEnter, reduceMotion: false)
                == PadrawMotionSpec(duration: 0.24, bounce: 0.06, allowsSpatialMotion: true, repeatsForever: false)
        )
        #expect(
            PadrawMotion.spec(for: .panelExit, reduceMotion: false)
                == PadrawMotionSpec(duration: 0.13, bounce: nil, allowsSpatialMotion: true, repeatsForever: false)
        )
        #expect(
            PadrawMotion.spec(for: .stageMorph, reduceMotion: false)
                == PadrawMotionSpec(duration: 0.26, bounce: 0.04, allowsSpatialMotion: true, repeatsForever: false)
        )
        #expect(
            PadrawMotion.spec(for: .ambient, reduceMotion: false)
                == PadrawMotionSpec(duration: 1.4, bounce: nil, allowsSpatialMotion: false, repeatsForever: true)
        )

        #expect(
            PadrawMotion.spec(for: .panelExit, reduceMotion: false).duration
                < PadrawMotion.spec(for: .panelEnter, reduceMotion: false).duration
        )

        for token in PadrawMotionToken.allCases {
            #expect(PadrawMotion.animation(for: token, reduceMotion: false) != nil)
        }
    }

    @Test("Reduce Motion removes spatial motion, bounce, and ambient loops across all tokens")
    func reduceMotionDegradation() {
        for token in PadrawMotionToken.allCases {
            let reduced = PadrawMotion.spec(for: token, reduceMotion: true)
            let normal = PadrawMotion.spec(for: token, reduceMotion: false)

            #expect(reduced.allowsSpatialMotion == false)
            #expect(reduced.repeatsForever == false)
            #expect(reduced.bounce == nil)
            #expect(reduced.duration <= normal.duration)

            if token == .ambient {
                #expect(reduced.duration == 0.0)
                #expect(PadrawMotion.animation(for: token, reduceMotion: true) == nil)
            } else {
                #expect(reduced.duration > 0.0)
                #expect(reduced.duration <= 0.14)
                #expect(PadrawMotion.animation(for: token, reduceMotion: true) != nil)
            }
        }

        #expect(PadrawMotion.spec(for: .micro, reduceMotion: true).duration == 0.06)
    }

    @Test("AppKit duration and timing functions cover all tokens in both motion modes")
    func appKitMotionHelpers() {
        for token in PadrawMotionToken.allCases {
            for reduceMotion in [false, true] {
                let expectedDuration = PadrawMotion.spec(for: token, reduceMotion: reduceMotion).duration
                #expect(PadrawMotion.appKitDuration(for: token, reduceMotion: reduceMotion) == expectedDuration)

                let timing = PadrawMotion.appKitTimingFunction(for: token, reduceMotion: reduceMotion)
                var p1: [Float] = [0, 0]
                var p2: [Float] = [0, 0]
                timing.getControlPoint(at: 1, values: &p1)
                timing.getControlPoint(at: 2, values: &p2)

                #expect(p1[0] >= 0 && p1[0] <= 1)
                #expect(p2[0] >= 0 && p2[0] <= 1)

                if reduceMotion {
                    #expect(p1[1] >= 0 && p1[1] <= 1)
                    #expect(p2[1] >= 0 && p2[1] <= 1)
                }
            }
        }
    }

    @Test("Haptics map every semantic kind and forward to performer")
    func hapticsMappingAndPerformer() {
        #expect(PadrawHaptics.pattern(for: .sectorCrossing) == .alignment)
        #expect(PadrawHaptics.pattern(for: .confirm) == .levelChange)
        #expect(PadrawHaptics.pattern(for: .reject) == .generic)

        let spy = SpyHapticPerformer()
        for kind in PadrawHapticKind.allCases {
            PadrawHaptics.perform(kind, performer: spy)
        }

        #expect(spy.recorded.count == PadrawHapticKind.allCases.count)
        for (index, kind) in PadrawHapticKind.allCases.enumerated() {
            #expect(spy.recorded[index].pattern == PadrawHaptics.pattern(for: kind))
            #expect(spy.recorded[index].time == .now)
        }
    }

    @Test("Interactive button press scale collapses to 1.0 under Reduce Motion")
    func interactiveButtonPressScale() {
        #expect(PadrawInteractiveButtonStyle.pressScale(isPressed: false, reduceMotion: false) == 1.0)
        #expect(PadrawInteractiveButtonStyle.pressScale(isPressed: true, reduceMotion: false) == 0.97)
        #expect(PadrawInteractiveButtonStyle.pressScale(isPressed: true, reduceMotion: true) == 1.0)
        #expect(PadrawInteractiveButtonStyle.pressScale(isPressed: false, reduceMotion: true) == 1.0)
    }

    @Test("Spatial animation is nil under Reduce Motion and PadrawMotion.animate snaps geometry immediately")
    func reduceMotionDisablesSpatialAnimationAndGeometryInterpolation() {
        for token in PadrawMotionToken.allCases {
            #expect(PadrawMotion.spatialAnimation(for: token, reduceMotion: true) == nil)
        }
        #expect(PadrawMotion.spatialAnimation(for: .ambient, reduceMotion: false) == nil)
        #expect(PadrawMotion.spatialAnimation(for: .stageMorph, reduceMotion: false) != nil)

        let model = OffsetProbeModel()
        var recordedOffsets: [CGFloat] = []
        let hostingView = NSHostingView(
            rootView: OffsetProbeView(model: model) { value in
                recordedOffsets.append(value)
            }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()

        recordedOffsets.removeAll()
        PadrawMotion.animate(.stageMorph, reduceMotion: true) {
            model.offsetX = 80
        }
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hostingView.layoutSubtreeIfNeeded()

        let intermediateValues = recordedOffsets.filter { $0 > 0.001 && $0 < 79.999 }
        #expect(intermediateValues.isEmpty)
        #expect(recordedOffsets.last == 80)
        window.orderOut(nil)
    }
}

@Observable
private final class OffsetProbeModel {
    var offsetX: CGFloat = 0
}

private struct OffsetProbeModifier: ViewModifier, Animatable {
    var offsetX: CGFloat
    let onSample: (CGFloat) -> Void

    var animatableData: CGFloat {
        get { offsetX }
        set { offsetX = newValue }
    }

    func body(content: Content) -> some View {
        onSample(offsetX)
        return content.offset(x: offsetX)
    }
}

private struct OffsetProbeView: View {
    let model: OffsetProbeModel
    let onSample: (CGFloat) -> Void

    var body: some View {
        Color.clear
            .frame(width: 20, height: 20)
            .modifier(OffsetProbeModifier(offsetX: model.offsetX, onSample: onSample))
    }
}
