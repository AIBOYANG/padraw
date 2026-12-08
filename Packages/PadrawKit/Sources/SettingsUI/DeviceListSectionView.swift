import PadrawDesign
import PadrawModels
import SwiftUI

struct DeviceListSectionView: View {
    let devices: [TargetDevice]
    @Binding var selectedDeviceID: TargetDevice.ID?
    let onRefresh: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var refreshTick = 0

    var body: some View {
        let preferredID = TargetDevice.selectPreferred(from: devices, preferredID: selectedDeviceID)?.id
        let layoutAnimation = PadrawMotion.popoverLayoutAnimation(reduceMotion: reduceMotion)

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Text("在线目标设备")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PadrawPopoverPalette.secondaryText)
                Spacer()
                if selectedDeviceID != nil {
                    Button("自动") {
                        withAnimation(layoutAnimation) {
                            selectedDeviceID = nil
                        }
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(PadrawPopoverPalette.secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .buttonStyle(
                        .padrawInteractive(
                            cornerRadius: 5,
                            baseFill: .clear,
                            hoverFill: PadrawPopoverPalette.controlHoverFill,
                            pressedFill: PadrawPopoverPalette.controlPressedFill,
                            baseBorder: .clear,
                            hoverBorder: .clear
                        )
                    )
                    .transition(
                        PadrawMotion.transition(
                            .opacity.combined(with: .scale(scale: 0.92)),
                            reduceMotion: reduceMotion
                        )
                    )
                }
                Button {
                    if !reduceMotion {
                        refreshTick += 1
                    }
                    onRefresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PadrawPopoverPalette.secondaryText)
                        .symbolEffect(.rotate, options: .nonRepeating, value: refreshTick)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(
                    .padrawInteractive(
                        cornerRadius: 5,
                        baseFill: .clear,
                        hoverFill: PadrawPopoverPalette.controlHoverFill,
                        pressedFill: PadrawPopoverPalette.controlPressedFill,
                        baseBorder: .clear,
                        hoverBorder: .clear
                    )
                )
                .help("刷新在线设备")
            }
            .animation(layoutAnimation, value: selectedDeviceID != nil)

            if devices.isEmpty {
                Text("未检测到附近在线设备（点击刷新重试）")
                    .font(.system(size: 11))
                    .foregroundStyle(PadrawPopoverPalette.tertiaryText)
            } else {
                VStack(spacing: 5) {
                    ForEach(devices) { device in
                        deviceRow(
                            device,
                            isSelected: selectedDeviceID == device.id,
                            isAutoPreferred: selectedDeviceID == nil && preferredID == device.id,
                            layoutAnimation: layoutAnimation
                        )
                    }
                }
                .animation(layoutAnimation, value: devices.map(\.id))
            }
        }
    }

    private func deviceRow(
        _ device: TargetDevice,
        isSelected: Bool,
        isAutoPreferred: Bool,
        layoutAnimation: Animation?
    ) -> some View {
        Button {
            withAnimation(layoutAnimation) {
                selectedDeviceID = device.id
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: device.isIPad ? "ipad.landscape" : "iphone")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isSelected ? PadrawPopoverPalette.accent : PadrawPopoverPalette.secondaryText)
                    .frame(width: 15)
                Text(device.name)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(PadrawPopoverPalette.primaryText)
                    .lineLimit(1)
                Spacer()
                ZStack(alignment: .trailing) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(PadrawPopoverPalette.accent)
                            .transition(
                                PadrawMotion.transition(
                                    .opacity.combined(with: .scale(scale: 0.75)),
                                    reduceMotion: reduceMotion
                                )
                            )
                    } else if isAutoPreferred {
                        Text("默认")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(PadrawPopoverPalette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(PadrawPopoverPalette.accentSoftFill)
                            )
                            .transition(.opacity)
                    }
                }
                .animation(layoutAnimation, value: isSelected)
                .animation(layoutAnimation, value: isAutoPreferred)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(
            .padrawInteractive(
                cornerRadius: 8,
                baseFill: isSelected ? PadrawPopoverPalette.accentSoftFill : Color.white.opacity(0.04),
                hoverFill: isSelected ? PadrawPopoverPalette.accentHoverFill : PadrawPopoverPalette.controlHoverFill,
                pressedFill: isSelected ? PadrawPopoverPalette.accentHoverFill : PadrawPopoverPalette.controlPressedFill,
                baseBorder: isSelected ? PadrawPopoverPalette.accentBorder : Color.white.opacity(0.08),
                hoverBorder: isSelected ? PadrawPopoverPalette.accentBorder : PadrawPopoverPalette.controlHoverBorder
            )
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
