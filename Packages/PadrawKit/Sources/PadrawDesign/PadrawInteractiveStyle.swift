import SwiftUI

public struct PadrawInteractiveButtonStyle: ButtonStyle {
    public nonisolated static let defaultPressedScale: CGFloat = 0.97

    public let cornerRadius: CGFloat
    public let baseFill: Color
    public let hoverFill: Color
    public let pressedFill: Color
    public let baseBorder: Color
    public let hoverBorder: Color

    public init(
        cornerRadius: CGFloat = PadrawSurface.controlCornerRadius,
        baseFill: Color = PadrawSurface.controlFill,
        hoverFill: Color = PadrawSurface.controlHoverFill,
        pressedFill: Color = PadrawSurface.controlPressedFill,
        baseBorder: Color = PadrawSurface.controlBorder,
        hoverBorder: Color = PadrawSurface.controlHoverBorder
    ) {
        self.cornerRadius = cornerRadius
        self.baseFill = baseFill
        self.hoverFill = hoverFill
        self.pressedFill = pressedFill
        self.baseBorder = baseBorder
        self.hoverBorder = hoverBorder
    }

    public nonisolated static func pressScale(
        isPressed: Bool,
        reduceMotion: Bool
    ) -> CGFloat {
        guard isPressed, !reduceMotion else { return 1.0 }
        return defaultPressedScale
    }

    public func makeBody(configuration: Configuration) -> some View {
        InteractiveButtonBody(
            configuration: configuration,
            style: self
        )
    }
}

private struct InteractiveButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let style: PadrawInteractiveButtonStyle

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    private var activeFill: Color {
        guard isEnabled else { return style.baseFill.opacity(0.5) }
        if configuration.isPressed { return style.pressedFill }
        if isHovered { return style.hoverFill }
        return style.baseFill
    }

    private var activeBorder: Color {
        guard isEnabled else { return style.baseBorder.opacity(0.5) }
        return (isHovered || configuration.isPressed) ? style.hoverBorder : style.baseBorder
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
        let scale = PadrawInteractiveButtonStyle.pressScale(
            isPressed: configuration.isPressed && isEnabled,
            reduceMotion: reduceMotion
        )
        let colorAnimation = PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion)
        let spatialAnimation = PadrawMotion.spatialAnimation(for: .micro, reduceMotion: reduceMotion)

        configuration.label
            .background {
                shape
                    .fill(activeFill)
                    .animation(colorAnimation, value: isHovered)
                    .animation(colorAnimation, value: configuration.isPressed)
            }
            .overlay {
                shape
                    .strokeBorder(activeBorder, lineWidth: PadrawSurface.borderLineWidth)
                    .animation(colorAnimation, value: isHovered)
                    .animation(colorAnimation, value: configuration.isPressed)
            }
            .scaleEffect(scale)
            .animation(spatialAnimation, value: configuration.isPressed)
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

public extension ButtonStyle where Self == PadrawInteractiveButtonStyle {
    static var padrawInteractive: PadrawInteractiveButtonStyle {
        PadrawInteractiveButtonStyle()
    }

    static func padrawInteractive(
        cornerRadius: CGFloat = PadrawSurface.controlCornerRadius,
        baseFill: Color = PadrawSurface.controlFill,
        hoverFill: Color = PadrawSurface.controlHoverFill,
        pressedFill: Color = PadrawSurface.controlPressedFill,
        baseBorder: Color = PadrawSurface.controlBorder,
        hoverBorder: Color = PadrawSurface.controlHoverBorder
    ) -> PadrawInteractiveButtonStyle {
        PadrawInteractiveButtonStyle(
            cornerRadius: cornerRadius,
            baseFill: baseFill,
            hoverFill: hoverFill,
            pressedFill: pressedFill,
            baseBorder: baseBorder,
            hoverBorder: hoverBorder
        )
    }
}
