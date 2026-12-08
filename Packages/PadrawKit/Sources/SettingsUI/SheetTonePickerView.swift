import PadrawDesign
import PadrawModels
import SwiftUI

struct SheetTonePickerView: View {
    @Binding var selection: SheetTone

    @Namespace private var toneNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("默认空白画纸底色")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PadrawPopoverPalette.primaryText)
            HStack(spacing: 6) {
                ForEach(SheetTone.allCases, id: \.self) { tone in
                    let isSelected = selection == tone
                    Button {
                        guard selection != tone else { return }
                        withAnimation(PadrawMotion.spatialAnimation(for: .control, reduceMotion: reduceMotion)) {
                            selection = tone
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(tone.swatchColor)
                                .frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(tone.swatchBorderColor, lineWidth: 0.75))
                            Text(tone.displayLabel)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .padding(.horizontal, 6)
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(ToneOptionButtonStyle(isSelected: isSelected))
                    .background {
                        selectionPlate(isSelected: isSelected)
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .animation(
                PadrawMotion.spatialAnimation(for: .control, reduceMotion: reduceMotion),
                value: selection
            )
        }
    }

    @ViewBuilder
    private func selectionPlate(isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        if reduceMotion {
            shape
                .fill(isSelected ? PadrawPopoverPalette.accentSoftFill : .clear)
                .overlay {
                    shape.strokeBorder(
                        isSelected ? PadrawPopoverPalette.accentBorder : Color.clear,
                        lineWidth: 0.75
                    )
                }
                .animation(
                    PadrawMotion.animation(for: .control, reduceMotion: true),
                    value: isSelected
                )
        } else if isSelected {
            shape
                .fill(PadrawPopoverPalette.accentSoftFill)
                .overlay {
                    shape.strokeBorder(PadrawPopoverPalette.accentBorder, lineWidth: 0.75)
                }
                .matchedGeometryEffect(id: "toneSelection", in: toneNamespace)
        }
    }
}

private struct ToneOptionButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        ToneOptionButtonBody(configuration: configuration, isSelected: isSelected)
    }
}

private struct ToneOptionButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fillColor: Color {
        if isSelected {
            return configuration.isPressed ? PadrawPopoverPalette.accentHoverFill : .clear
        }
        if configuration.isPressed { return PadrawPopoverPalette.controlPressedFill }
        if isHovered { return PadrawPopoverPalette.controlHoverFill }
        return PadrawPopoverPalette.controlFill
    }

    private var borderColor: Color {
        if isSelected { return .clear }
        if isHovered || configuration.isPressed { return PadrawPopoverPalette.controlHoverBorder }
        return PadrawPopoverPalette.controlBorder
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let colorAnimation = PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion)
        let pressAnimation = PadrawMotion.spatialAnimation(for: .micro, reduceMotion: reduceMotion)

        configuration.label
            .foregroundStyle(isSelected || isHovered ? PadrawPopoverPalette.primaryText : PadrawPopoverPalette.secondaryText)
            .background {
                shape
                    .fill(fillColor)
                    .animation(colorAnimation, value: isSelected)
                    .animation(colorAnimation, value: isHovered)
                    .animation(colorAnimation, value: configuration.isPressed)
            }
            .overlay {
                shape
                    .strokeBorder(borderColor, lineWidth: 0.75)
                    .animation(colorAnimation, value: isSelected)
                    .animation(colorAnimation, value: isHovered)
                    .animation(colorAnimation, value: configuration.isPressed)
            }
            .scaleEffect(
                PadrawInteractiveButtonStyle.pressScale(
                    isPressed: configuration.isPressed,
                    reduceMotion: reduceMotion
                )
            )
            .animation(pressAnimation, value: configuration.isPressed)
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

private extension SheetTone {
    var displayLabel: String {
        switch self {
        case .warmGray: "微暖浅灰白"
        case .pureWhite: "纯白"
        case .pureBlack: "纯黑"
        }
    }

    var swatchColor: Color {
        switch self {
        case .pureBlack:
            return Color(white: 0.08)
        case .warmGray, .pureWhite:
            let rgb = backgroundRGB
            return Color(
                red: Double(rgb.red) / 255.0,
                green: Double(rgb.green) / 255.0,
                blue: Double(rgb.blue) / 255.0
            )
        }
    }

    var swatchBorderColor: Color {
        switch self {
        case .pureBlack: Color.white.opacity(0.34)
        case .warmGray, .pureWhite: Color.white.opacity(0.22)
        }
    }
}
