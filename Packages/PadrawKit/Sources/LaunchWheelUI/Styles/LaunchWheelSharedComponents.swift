import PadrawDesign
import PadrawModels
import SwiftUI

struct WheelSectorLabelView: View {
    let spec: SectorSpec
    let isEnabled: Bool
    let isHovered: Bool
    let isCommitting: Bool
    let hoveredDisabledClipboard: Bool
    let disabledTapTick: Int
    var iconActiveColor: Color = .white
    var iconIdleColor: Color = Color.white.opacity(0.84)
    var textActiveColor: Color = .white
    var textIdleColor: Color = Color.white.opacity(0.76)
    var hoverScale: CGFloat = 1.08
    var hoverRadialNudge: CGFloat = 2.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shakeProgress: CGFloat = 0
    @State private var rejectPulse = false
    @State private var rejectResetTask: Task<Void, Never>?

    var body: some View {
        let spatialAnimation = PadrawMotion.spatialAnimation(for: .micro, reduceMotion: reduceMotion)
        let opacityAnimation = PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion)

        let iconColor: Color = isEnabled
            ? ((isHovered || isCommitting) ? iconActiveColor : iconIdleColor)
            : Color.white.opacity(rejectPulse ? 0.64 : 0.46)

        let textColor: Color = isEnabled
            ? ((isHovered || isCommitting) ? textActiveColor : textIdleColor)
            : Color.white.opacity(rejectPulse ? 0.72 : 0.54)

        let effectiveIconScale: CGFloat = {
            guard isEnabled, !reduceMotion else { return 1.0 }
            if isCommitting { return hoverScale + 0.04 }
            if isHovered { return hoverScale }
            return 1.0
        }()

        let radialShift: CGSize = {
            guard isEnabled, isHovered || isCommitting, !reduceMotion, hoverRadialNudge != 0 else {
                return .zero
            }
            let unit = spec.radialUnitVector
            return CGSize(width: unit.width * hoverRadialNudge, height: unit.height * hoverRadialNudge)
        }()

        VStack(spacing: 3) {
            Image(systemName: spec.symbolName)
                .font(.system(size: 16.5, weight: (isHovered || isCommitting) ? .semibold : .medium))
                .foregroundStyle(iconColor)
                .scaleEffect(effectiveIconScale)
                .offset(radialShift)
                .animation(spatialAnimation, value: isHovered)
                .animation(spatialAnimation, value: isCommitting)

            Text(spec.title)
                .font(.system(size: 10.5, weight: (isHovered || isCommitting) ? .semibold : .medium))
                .foregroundStyle(textColor)
                .lineLimit(1)
        }
        .overlay(alignment: .bottom) {
            if !isEnabled {
                Text("无图片")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(
                        Color.white.opacity(rejectPulse ? 0.94 : (hoveredDisabledClipboard ? 0.80 : 0.68))
                    )
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.black.opacity(rejectPulse ? 0.56 : (hoveredDisabledClipboard ? 0.48 : 0.42)))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(rejectPulse ? 0.40 : 0.20),
                                lineWidth: 0.5
                            )
                    )
                    .offset(y: 15)
                    .animation(opacityAnimation, value: rejectPulse)
                    .animation(opacityAnimation, value: hoveredDisabledClipboard)
            }
        }
        .modifier(HorizontalMicroShake(progress: reduceMotion ? 0 : shakeProgress, amplitude: 3.5))
        .animation(opacityAnimation, value: isHovered)
        .animation(opacityAnimation, value: isCommitting)
        .onChange(of: disabledTapTick) { _, newValue in
            guard !isEnabled, newValue > 0 else { return }
            triggerDisabledRejectFeedback()
        }
        .onDisappear {
            rejectResetTask?.cancel()
            rejectResetTask = nil
        }
    }

    private func triggerDisabledRejectFeedback() {
        rejectResetTask?.cancel()
        rejectPulse = true

        if !reduceMotion {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                shakeProgress = 0
            }
            withAnimation(.easeOut(duration: 0.24)) {
                shakeProgress = 1
            }
        }

        rejectResetTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            rejectPulse = false
        }
    }
}

struct WheelPointerIndicatorView: View {
    enum VisualKind {
        case liquidDroplet
        case floatingHubPip
    }

    let state: LaunchWheelDisplayState
    let kind: VisualKind

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let angle = state.pointerState.angleRadians
        let shouldShow = !reduceMotion
            && angle != nil
            && !(state.isSticky && state.isHoveringDeadZone)
            && (state.presentationPhase == .visible || state.presentationPhase == .entering)

        let opacityAnimation = PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion)

        Group {
            if !reduceMotion, let angle {
                indicatorMark(angleRadians: angle, hasActiveSector: state.hoveredSector != nil)
            }
        }
        .opacity(shouldShow ? 1 : 0)
        .animation(opacityAnimation, value: shouldShow)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func indicatorMark(angleRadians: Double, hasActiveSector: Bool) -> some View {
        switch kind {
        case .liquidDroplet:
            let orbitRadius = LaunchWheelMetrics.deadZoneRadius + 4.0
            let x = CGFloat(cos(angleRadians)) * orbitRadius
            let y = CGFloat(sin(angleRadians)) * orbitRadius
            Circle()
                .fill(Color.white.opacity(hasActiveSector ? 0.92 : 0.56))
                .frame(width: hasActiveSector ? 4.5 : 3.5, height: hasActiveSector ? 4.5 : 3.5)
                .shadow(color: Color.white.opacity(hasActiveSector ? 0.60 : 0.22), radius: 3)
                .offset(x: x, y: y)

        case .floatingHubPip:
            let orbitRadius = LaunchWheelMetrics.deadZoneRadius + 2.8
            let x = CGFloat(cos(angleRadians)) * orbitRadius
            let y = CGFloat(sin(angleRadians)) * orbitRadius
            Capsule(style: .continuous)
                .fill(Color.white.opacity(hasActiveSector ? 0.90 : 0.52))
                .frame(width: 6.5, height: 2.2)
                .rotationEffect(.radians(angleRadians + .pi / 2))
                .shadow(color: Color.white.opacity(hasActiveSector ? 0.45 : 0.16), radius: 2.5)
                .offset(x: x, y: y)
        }
    }
}

struct WheelCenterHubView: View {
    enum Style {
        case liquidGlass
        case floatingPetals
    }

    let style: Style
    let isSticky: Bool
    let isHoveringDeadZone: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let diameter = LaunchWheelMetrics.deadZoneRadius * 2
        let opacityAnimation = PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion)

        let hoverCancel = isSticky && isHoveringDeadZone

        ZStack {
            if style == .floatingPetals {
                NativeGlassShapeBackdrop(mask: .circle, material: .hudWindow)
                    .frame(width: diameter, height: diameter)
            }

            Circle()
                .fill(hubFill(hoverCancel: hoverCancel))
                .frame(width: diameter, height: diameter)

            Circle()
                .strokeBorder(borderStyle(hoverCancel: hoverCancel), lineWidth: isSticky ? 1.2 : 0.85)
                .frame(width: diameter, height: diameter)

            if style == .floatingPetals {
                Circle()
                    .stroke(Color.black.opacity(0.45), lineWidth: 0.75)
                    .frame(width: diameter + 0.75, height: diameter + 0.75)
            }

            ZStack {
                Image(systemName: "xmark")
                    .font(
                        .system(
                            size: (hoverCancel && !reduceMotion) ? 9 : (isSticky ? 10.5 : 8.5),
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        Color.white.opacity(hoverCancel ? 0.96 : (isSticky ? 0.84 : 0.34))
                    )
                    .offset(y: (hoverCancel && !reduceMotion) ? -4 : 0)

                Text("取消")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.80))
                    .offset(y: reduceMotion ? 11.5 : 7.5)
                    .opacity(hoverCancel ? 1 : 0)
            }
            .scaleEffect(hoverCancel && !reduceMotion ? 1.04 : 1.0)
        }
        .shadow(
            color: style == .floatingPetals ? Color.black.opacity(0.32) : .clear,
            radius: style == .floatingPetals ? 7 : 0,
            y: style == .floatingPetals ? 3 : 0
        )
        .shadow(
            color: style == .floatingPetals ? Color.black.opacity(0.38) : .clear,
            radius: style == .floatingPetals ? 2 : 0,
            y: style == .floatingPetals ? 1 : 0
        )
        .animation(opacityAnimation, value: isSticky)
        .animation(opacityAnimation, value: hoverCancel)
    }

    private func hubFill(hoverCancel: Bool) -> AnyShapeStyle {
        switch style {
        case .liquidGlass:
            if hoverCancel {
                return AnyShapeStyle(Color(red: 0.12, green: 0.13, blue: 0.15, opacity: 0.95))
            }
            return AnyShapeStyle(
                RadialGradient(
                    colors: [
                        Color(red: isSticky ? 0.08 : 0.045, green: isSticky ? 0.085 : 0.05, blue: isSticky ? 0.10 : 0.06, opacity: 0.96),
                        Color(red: 0.018, green: 0.02, blue: 0.025, opacity: 0.98),
                    ],
                    center: .top,
                    startRadius: 2,
                    endRadius: LaunchWheelMetrics.deadZoneRadius * 1.4
                )
            )

        case .floatingPetals:
            if hoverCancel {
                return AnyShapeStyle(Color(red: 0.12, green: 0.13, blue: 0.15, opacity: 0.90))
            }
            return AnyShapeStyle(
                Color(
                    red: isSticky ? 0.065 : 0.035,
                    green: isSticky ? 0.07 : 0.038,
                    blue: isSticky ? 0.085 : 0.048,
                    opacity: 0.88
                )
            )
        }
    }

    private func borderStyle(hoverCancel: Bool) -> AnyShapeStyle {
        if hoverCancel {
            return AnyShapeStyle(Color.white.opacity(0.68))
        }
        if isSticky {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.white.opacity(0.48), Color.white.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        return AnyShapeStyle(PadrawSurface.specularBorderGradient)
    }
}
