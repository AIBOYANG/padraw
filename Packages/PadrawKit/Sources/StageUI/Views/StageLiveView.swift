import AppKit
import PadrawDesign
import PadrawModels
import SwiftUI

nonisolated enum StageConnectionIndicatorState: Equatable, Sendable {
    case noDevice
    case waking(deviceName: String)
    case liveSyncing(deviceName: String)

    var statusText: String {
        switch self {
        case .noDevice:
            return "正在同步绘制"
        case let .waking(deviceName):
            return "正在点亮 · \(deviceName)"
        case let .liveSyncing(deviceName):
            return "正在同步绘制 · \(deviceName)"
        }
    }
}

@MainActor
struct StageLiveTopBar: View {
    let liveSessionID: UInt64
    let devices: [TargetDevice]
    let mode: MarkupConnectionMode
    let onAction: (StageAction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeDevice: TargetDevice? {
        if case let .automated(device, _) = mode {
            return device
        }
        return nil
    }

    private var indicatorState: StageConnectionIndicatorState {
        guard case let .automated(device?, isConnected) = mode else {
            return .noDevice
        }
        return isConnected
            ? .liveSyncing(deviceName: device.name)
            : .waking(deviceName: device.name)
    }

    var body: some View {
        HStack(spacing: 8) {
            StageConnectionDot(state: indicatorState)
                .allowsHitTesting(false)

            Text(indicatorState.statusText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .id(indicatorState.statusText)
                .transition(.opacity)
                .animation(
                    PadrawMotion.animation(for: .control, reduceMotion: reduceMotion),
                    value: indicatorState.statusText
                )
                .allowsHitTesting(false)

            Spacer(minLength: 6)

            deviceMenu

            Button("完成") {
                onAction(.finishFromMac)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .fixedSize()

            Button {
                onAction(.close)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(
                .padrawInteractive(
                    cornerRadius: 6,
                    baseFill: .clear,
                    hoverFill: PadrawSurface.controlHoverFill,
                    pressedFill: PadrawSurface.controlPressedFill,
                    baseBorder: .clear,
                    hoverBorder: PadrawSurface.controlBorder
                )
            )
            .accessibilityLabel("关闭")
            .help("关闭")
        }
    }

    private var deviceMenu: some View {
        Menu {
            if devices.isEmpty {
                Text("暂无在线设备")
            } else {
                ForEach(devices) { device in
                    let isSelected = device.id == activeDevice?.id
                    Toggle(isOn: Binding(
                        get: { isSelected },
                        set: { _ in onAction(.selectDevice(device.id)) }
                    )) {
                        Label(
                            device.name,
                            systemImage: device.isIPad ? "ipad.landscape" : "iphone"
                        )
                    }
                }
            }
            Divider()
            Button {
                onAction(.refreshDevices)
            } label: {
                Label("刷新设备列表", systemImage: "arrow.clockwise")
            }
        } label: {
            Label(
                "设备",
                systemImage: activeDevice?.isIPad == false ? "iphone" : "ipad.landscape"
            )
            .font(.system(size: 11, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("切换目标设备")
    }
}

@MainActor
struct StageConnectionDot: View {
    let state: StageConnectionIndicatorState

    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var dotColor: Color {
        switch state {
        case .noDevice:
            return .orange
        case .waking:
            return PadrawSurface.highlightTint
        case .liveSyncing:
            return .green
        }
    }

    private var targetOpacity: Double {
        guard !reduceMotion else { return 1.0 }
        switch state {
        case .noDevice:
            return 1.0
        case .waking:
            return isPulsing ? 0.35 : 1.0
        case .liveSyncing:
            return isPulsing ? 0.52 : 1.0
        }
    }

    private var pulseAnimation: Animation? {
        guard !reduceMotion else { return nil }
        switch state {
        case .noDevice:
            return nil
        case .waking:
            return .easeInOut(duration: 0.65).repeatForever(autoreverses: true)
        case .liveSyncing:
            return PadrawMotion.animation(for: .ambient, reduceMotion: false)
        }
    }

    private var animationIdentity: String {
        "\(state)-\(reduceMotion)"
    }

    var body: some View {
        Circle()
            .fill(dotColor)
            .frame(width: 7, height: 7)
            .opacity(targetOpacity)
            .id(animationIdentity)
            .onAppear {
                restartPulseIfNeeded()
            }
            .onChange(of: animationIdentity) { _, _ in
                restartPulseIfNeeded()
            }
            .accessibilityHidden(true)
    }

    private func restartPulseIfNeeded() {
        isPulsing = false
        guard let pulseAnimation else { return }
        withAnimation(pulseAnimation) {
            isPulsing = true
        }
    }
}

@MainActor
struct StageFallbackBanner: View {
    let reason: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.yellow)
            Text("请点击下方画布工具栏中的设备图标手动投送")
                .font(.system(size: 11))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.yellow.opacity(0.14))
    }
}
