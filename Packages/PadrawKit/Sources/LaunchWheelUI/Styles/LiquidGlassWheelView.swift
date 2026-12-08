import PadrawDesign
import PadrawModels
import SwiftUI

struct LiquidGlassWheelView: View {
    let state: LaunchWheelDisplayState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var highlightAngleDegrees: Double = SectorSpec.midAngleDegrees(for: .blankSheet)
    @State private var highlightVisible = false

    private var activeVisualSector: SketchOrigin? {
        if case let .committing(origin) = state.presentationPhase {
            return origin
        }
        return state.hoveredSector
    }

    private var isCommittingNonRegion: Bool {
        if case let .committing(origin) = state.presentationPhase {
            return origin != .regionCapture
        }
        return false
    }

    private var containerOpacity: Double {
        switch state.presentationPhase {
        case .entering, .committing, .cancelling: 0
        case .visible: 1
        }
    }

    private var containerScale: CGFloat {
        guard !reduceMotion else { return 1.0 }
        switch state.presentationPhase {
        case .entering: return 0.88
        case .visible: return 1.0
        case .committing(.regionCapture): return 1.0
        case .committing: return 0.96
        case .cancelling: return 0.93
        }
    }

    private var phaseAnimation: Animation? {
        LaunchWheelTiming.phaseAnimation(for: state.presentationPhase, reduceMotion: reduceMotion)
    }

    var body: some View {
        let diameter = LaunchWheelMetrics.outerRadius * 2
        let opacityAnimation = PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion)

        ZStack {
            discBase(diameter: diameter)
            disabledClipboardVeil(opacityAnimation: opacityAnimation)
            continuousSectorHighlight
            taperedDividers
            sectorLabels
            WheelCenterHubView(
                style: .liquidGlass,
                isSticky: state.isSticky,
                isHoveringDeadZone: state.isHoveringDeadZone
            )
            WheelPointerIndicatorView(state: state, kind: .liquidDroplet)
        }
        .frame(width: LaunchWheelMetrics.canvasSize.width, height: LaunchWheelMetrics.canvasSize.height)
        .scaleEffect(containerScale)
        .opacity(containerOpacity)
        .animation(phaseAnimation, value: state.presentationPhase)
        .onAppear {
            syncHighlight(to: activeVisualSector, animated: false)
        }
        .onChange(of: activeVisualSector) { _, nextSector in
            syncHighlight(to: nextSector, animated: true)
        }
    }

    private func discBase(diameter: CGFloat) -> some View {
        ZStack {
            ExternalShapeShadow(
                shape: CenteredCircle(radius: LaunchWheelMetrics.outerRadius),
                ambientColor: Color.black.opacity(0.28),
                ambientRadius: 9,
                ambientYOffset: 4,
                contactColor: Color.black.opacity(0.36),
                contactRadius: 2.5,
                contactYOffset: 1.5
            )

            NativeGlassShapeBackdrop(mask: .circle, material: .hudWindow)
                .frame(width: diameter, height: diameter)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.04, green: 0.044, blue: 0.055, opacity: 0.84),
                            Color(red: 0.015, green: 0.017, blue: 0.022, opacity: 0.92),
                        ],
                        center: .center,
                        startRadius: LaunchWheelMetrics.deadZoneRadius,
                        endRadius: LaunchWheelMetrics.outerRadius
                    )
                )
                .frame(width: diameter, height: diameter)

            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.085),
                            Color.white.opacity(0.015),
                            Color.clear,
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
                .frame(width: diameter - 2, height: diameter - 2)

            Circle()
                .strokeBorder(PadrawSurface.specularBorderGradient, lineWidth: PadrawSurface.borderLineWidth)
                .frame(width: diameter, height: diameter)

            Circle()
                .stroke(Color.black.opacity(0.42), lineWidth: 0.75)
                .frame(width: diameter + 0.75, height: diameter + 0.75)
        }
    }

    private func disabledClipboardVeil(opacityAnimation: Animation?) -> some View {
        let showDisabled = !state.hasClipboardImage
        let opacity = showDisabled ? (state.hoveredDisabledClipboard ? 0.26 : 0.16) : 0.0

        return SectorWedge(
            inner: LaunchWheelMetrics.deadZoneRadius,
            outer: LaunchWheelMetrics.outerRadius,
            start: .degrees(90),
            end: .degrees(210)
        )
        .fill(Color.black.opacity(opacity))
        .animation(opacityAnimation, value: showDisabled)
        .animation(opacityAnimation, value: state.hoveredDisabledClipboard)
    }

    @ViewBuilder
    private var continuousSectorHighlight: some View {
        let boost = isCommittingNonRegion
        if reduceMotion {
            let fadeAnimation = PadrawMotion.animation(for: .micro, reduceMotion: true)
            ZStack {
                ForEach(SectorSpec.all, id: \.origin) { spec in
                    let isActive = state.hoveredSector == spec.origin
                    highlightWedgeArtwork(boost: boost && isActive)
                        .rotationEffect(.degrees(spec.midDegrees))
                        .opacity(isActive ? 1 : 0)
                        .animation(fadeAnimation, value: isActive)
                }
            }
        } else {
            highlightWedgeArtwork(boost: boost)
                .rotationEffect(.degrees(highlightAngleDegrees))
                .opacity(highlightVisible ? 1 : 0)
        }
    }

    private func highlightWedgeArtwork(boost: Bool) -> some View {
        let innerGlowOpacity = boost ? 0.18 : 0.09
        let outerGlowOpacity = boost ? 0.32 : 0.19
        let arcOpacity = boost ? 1.0 : 0.86

        return ZStack {
            SectorWedge(
                inner: LaunchWheelMetrics.deadZoneRadius + 1,
                outer: LaunchWheelMetrics.outerRadius - 1,
                start: .degrees(-60),
                end: .degrees(60)
            )
            .fill(
                RadialGradient(
                    colors: [
                        Color.white.opacity(innerGlowOpacity),
                        Color.white.opacity(outerGlowOpacity),
                    ],
                    center: .center,
                    startRadius: LaunchWheelMetrics.deadZoneRadius,
                    endRadius: LaunchWheelMetrics.outerRadius
                )
            )

            SectorOuterArc(
                radius: LaunchWheelMetrics.outerRadius - 3.5,
                start: .degrees(-57),
                end: .degrees(57)
            )
            .stroke(
                Color.white.opacity(arcOpacity),
                style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
            )
            .shadow(color: Color.white.opacity(boost ? 0.55 : 0.30), radius: boost ? 6 : 4)
        }
    }

    private var taperedDividers: some View {
        Path { path in
            let center = CGPoint(
                x: LaunchWheelMetrics.canvasSize.width / 2,
                y: LaunchWheelMetrics.canvasSize.height / 2
            )
            let startR = LaunchWheelMetrics.deadZoneRadius + 4
            let endR = LaunchWheelMetrics.outerRadius - 6
            for degrees in [210.0, 330.0, 90.0] {
                let rad = degrees * .pi / 180.0
                let dx = CGFloat(cos(rad))
                let dy = CGFloat(sin(rad))
                path.move(to: CGPoint(x: center.x + dx * startR, y: center.y + dy * startR))
                path.addLine(to: CGPoint(x: center.x + dx * endR, y: center.y + dy * endR))
            }
        }
        .stroke(Color.white.opacity(0.11), style: StrokeStyle(lineWidth: 0.75, lineCap: .round))
    }

    private var sectorLabels: some View {
        ForEach(SectorSpec.all, id: \.origin) { spec in
            let isEnabled = spec.origin != .clipboardImage || state.hasClipboardImage
            let isHovered = isEnabled && state.hoveredSector == spec.origin
            let isCommitting: Bool = {
                if case let .committing(origin) = state.presentationPhase {
                    return origin == spec.origin && origin != .regionCapture
                }
                return false
            }()

            WheelSectorLabelView(
                spec: spec,
                isEnabled: isEnabled,
                isHovered: isHovered,
                isCommitting: isCommitting,
                hoveredDisabledClipboard: state.hoveredDisabledClipboard,
                disabledTapTick: state.disabledTapTick,
                iconActiveColor: .white,
                iconIdleColor: Color.white.opacity(0.82),
                textActiveColor: .white,
                textIdleColor: Color.white.opacity(0.76),
                hoverScale: 1.08,
                hoverRadialNudge: 2.0
            )
            .offset(spec.labelOffset)
        }
    }

    private func syncHighlight(to target: SketchOrigin?, animated: Bool) {
        let opacityAnimation = animated ? PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion) : nil
        let rotationAnimation = animated ? PadrawMotion.spatialAnimation(for: .micro, reduceMotion: reduceMotion) : nil

        guard let target else {
            withAnimation(opacityAnimation) {
                highlightVisible = false
            }
            return
        }

        let targetAngle = SectorSpec.midAngleDegrees(for: target)
        let delta = SectorSpec.shortestAngularDelta(from: highlightAngleDegrees, to: targetAngle)

        if !highlightVisible || !animated || reduceMotion {
            var snap = Transaction(animation: nil)
            snap.disablesAnimations = true
            withTransaction(snap) {
                highlightAngleDegrees = targetAngle
            }
            withAnimation(opacityAnimation) {
                highlightVisible = true
            }
        } else {
            withAnimation(rotationAnimation) {
                highlightAngleDegrees += delta
            }
        }
    }
}
