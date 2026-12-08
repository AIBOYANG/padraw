import PadrawDesign
import PadrawModels
import SwiftUI

struct FloatingPetalsWheelView: View {
    let state: LaunchWheelDisplayState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let petalInnerRadius: CGFloat = LaunchWheelMetrics.deadZoneRadius + 6
    private static let hoverRadialShift: CGFloat = 4
    private static let outerKeylineWidth: CGFloat = 1.6
    private static let petalOuterRadius: CGFloat = LaunchWheelMetrics.outerRadius - ceil(hoverRadialShift + outerKeylineWidth / 2)
    private static let petalAngularGapHalfDegrees: Double = 4.2
    private static let petalInnerCornerRadius: CGFloat = 8
    private static let petalOuterCornerRadius: CGFloat = 14

    private var phaseAnimation: Animation? {
        LaunchWheelTiming.phaseAnimation(for: state.presentationPhase, reduceMotion: reduceMotion)
    }

    var body: some View {
        ZStack {
            ForEach(SectorSpec.all, id: \.origin) { spec in
                petalView(for: spec)
            }

            floatingCenterHub
        }
        .frame(width: LaunchWheelMetrics.canvasSize.width, height: LaunchWheelMetrics.canvasSize.height)
    }

    private func petalView(for spec: SectorSpec) -> some View {
        let isEnabled = spec.origin != .clipboardImage || state.hasClipboardImage
        let isHovered = isEnabled && state.hoveredSector == spec.origin
        let anotherEnabledHovered = state.hoveredSector != nil && state.hoveredSector != spec.origin

        let committedOrigin: SketchOrigin? = {
            if case let .committing(origin) = state.presentationPhase { return origin }
            return nil
        }()
        let isChosenCommit = committedOrigin == spec.origin && committedOrigin != .regionCapture

        let startDeg = spec.startDegrees + Self.petalAngularGapHalfDegrees
        let endDeg = spec.endDegrees - Self.petalAngularGapHalfDegrees

        let petalShape = RoundedAnnularPetal(
            innerRadius: Self.petalInnerRadius,
            outerRadius: Self.petalOuterRadius,
            startDegrees: startDeg,
            endDegrees: endDeg,
            innerCornerRadius: Self.petalInnerCornerRadius,
            outerCornerRadius: Self.petalOuterCornerRadius
        )

        let maskKind = GlassBackdropMaskKind.petal(
            innerRadius: Self.petalInnerRadius,
            outerRadius: Self.petalOuterRadius,
            startDegrees: startDeg,
            endDegrees: endDeg,
            innerCornerRadius: Self.petalInnerCornerRadius,
            outerCornerRadius: Self.petalOuterCornerRadius
        )

        let radialShift: CGFloat = {
            guard !reduceMotion else { return 0 }
            switch state.presentationPhase {
            case .entering:
                return -10
            case .visible:
                return isHovered ? Self.hoverRadialShift : 0
            case .committing(.regionCapture):
                return 0
            case let .committing(origin):
                return origin == spec.origin ? 7 : -4
            case .cancelling:
                return -6
            }
        }()

        let petalScale: CGFloat = {
            guard !reduceMotion else { return 1.0 }
            switch state.presentationPhase {
            case .entering: return 0.86
            case .visible: return 1.0
            case .committing(.regionCapture): return 1.0
            case let .committing(origin): return origin == spec.origin ? 1.02 : 0.94
            case .cancelling: return 0.92
            }
        }()

        let petalOpacity: Double = {
            switch state.presentationPhase {
            case .entering, .committing, .cancelling:
                return 0
            case .visible:
                if !isEnabled {
                    return 1.0
                }
                if isHovered {
                    return 1.0
                }
                return anotherEnabledHovered ? 0.84 : 1.0
            }
        }()

        let hoverSpatialAnimation = PadrawMotion.spatialAnimation(for: .micro, reduceMotion: reduceMotion)
        let hoverOpacityAnimation = PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion)

        return ZStack {
            ExternalShapeShadow(
                shape: petalShape,
                ambientColor: Color.black.opacity(isHovered ? 0.34 : 0.24),
                ambientRadius: isHovered ? 10 : 8,
                ambientYOffset: isHovered ? 4 : 3,
                contactColor: Color.black.opacity(isHovered ? 0.36 : 0.28),
                contactRadius: 2.5,
                contactYOffset: 1
            )

            NativeGlassShapeBackdrop(mask: maskKind, material: .hudWindow)

            petalShape
                .fill(
                    RadialGradient(
                        colors: petalFillColors(
                            isEnabled: isEnabled,
                            isHovered: isHovered,
                            isChosenCommit: isChosenCommit
                        ),
                        center: .center,
                        startRadius: Self.petalInnerRadius,
                        endRadius: Self.petalOuterRadius
                    )
                )

            petalShape
                .stroke(Color.black.opacity(0.42), lineWidth: Self.outerKeylineWidth)

            petalShape
                .stroke(
                    petalBorderGradient(isHovered: isHovered, isChosenCommit: isChosenCommit),
                    lineWidth: (isHovered || isChosenCommit) ? 1.25 : 0.9
                )

            WheelSectorLabelView(
                spec: spec,
                isEnabled: isEnabled,
                isHovered: isHovered,
                isCommitting: isChosenCommit,
                hoveredDisabledClipboard: state.hoveredDisabledClipboard,
                disabledTapTick: state.disabledTapTick,
                iconActiveColor: .white,
                iconIdleColor: Color.white.opacity(0.84),
                textActiveColor: .white,
                textIdleColor: Color.white.opacity(0.78),
                hoverScale: 1.06,
                hoverRadialNudge: 0
            )
            .offset(spec.labelOffset)
        }
        .frame(width: LaunchWheelMetrics.canvasSize.width, height: LaunchWheelMetrics.canvasSize.height)
        .scaleEffect(petalScale)
        .offset(spec.offset(atRadius: radialShift))
        .opacity(petalOpacity)
        .animation(hoverSpatialAnimation, value: isHovered)
        .animation(hoverOpacityAnimation, value: state.hoveredSector)
        .animation(hoverOpacityAnimation, value: state.hoveredDisabledClipboard)
        .animation(phaseAnimation, value: state.presentationPhase)
    }

    private var floatingCenterHub: some View {
        let hubScale: CGFloat = {
            guard !reduceMotion else { return 1.0 }
            switch state.presentationPhase {
            case .entering: return 0.86
            case .visible: return 1.0
            case .committing(.regionCapture): return 1.0
            case .committing, .cancelling: return 0.90
            }
        }()

        let hubOpacity: Double = {
            switch state.presentationPhase {
            case .entering, .committing, .cancelling: 0
            case .visible: 1
            }
        }()

        return ZStack {
            WheelCenterHubView(
                style: .floatingPetals,
                isSticky: state.isSticky,
                isHoveringDeadZone: state.isHoveringDeadZone
            )
            WheelPointerIndicatorView(state: state, kind: .floatingHubPip)
        }
        .scaleEffect(hubScale)
        .opacity(hubOpacity)
        .animation(phaseAnimation, value: state.presentationPhase)
    }

    private func petalFillColors(isEnabled: Bool, isHovered: Bool, isChosenCommit: Bool) -> [Color] {
        if !isEnabled {
            let darken = state.hoveredDisabledClipboard ? 0.92 : 0.88
            return [
                Color(red: 0.03, green: 0.033, blue: 0.04, opacity: darken),
                Color(red: 0.012, green: 0.014, blue: 0.018, opacity: min(0.96, darken + 0.06)),
            ]
        }
        if isChosenCommit {
            return [
                Color(red: 0.17, green: 0.19, blue: 0.23, opacity: 0.86),
                Color(red: 0.09, green: 0.105, blue: 0.135, opacity: 0.92),
            ]
        }
        if isHovered {
            return [
                Color(red: 0.115, green: 0.13, blue: 0.16, opacity: 0.84),
                Color(red: 0.055, green: 0.062, blue: 0.08, opacity: 0.91),
            ]
        }
        return [
            Color(red: 0.042, green: 0.046, blue: 0.058, opacity: 0.85),
            Color(red: 0.018, green: 0.02, blue: 0.026, opacity: 0.92),
        ]
    }

    private func petalBorderGradient(isHovered: Bool, isChosenCommit: Bool) -> LinearGradient {
        if isChosenCommit {
            return LinearGradient(
                colors: [Color.white.opacity(0.75), Color.white.opacity(0.32)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        if isHovered {
            return LinearGradient(
                colors: [Color.white.opacity(0.50), Color.white.opacity(0.20)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return PadrawSurface.specularBorderGradient
    }
}
