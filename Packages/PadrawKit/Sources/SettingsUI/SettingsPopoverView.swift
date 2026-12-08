import AppKit
import PadrawDesign
import PadrawModels
import SwiftUI

public struct SettingsPopoverView: View {
    @Binding private var settings: PadrawSettings
    private let archiveFolderExpandedPath: String
    private let hotkeyErrorMessage: String?
    private let actions: SettingsPopoverActions

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var wheelStyleNamespace
    @State private var hasClipboardImage = false
    @State private var onlineDevices: [TargetDevice] = []

    public init(
        settings: Binding<PadrawSettings>,
        archiveFolderExpandedPath: String,
        hotkeyErrorMessage: String?,
        actions: SettingsPopoverActions
    ) {
        self._settings = settings
        self.archiveFolderExpandedPath = archiveFolderExpandedPath
        self.hotkeyErrorMessage = hotkeyErrorMessage
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar(hotkeyDisplay: settings.hotkey.displayString)
            quickStartCard
            settingsCard
            if let errorMessage = hotkeyErrorMessage {
                hotkeyErrorBanner(errorMessage)
            }
            devicesCard
            footerBar(hotkeyDisplay: settings.hotkey.displayString)
        }
        .padding(12)
        .frame(width: 332)
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(
                    colors: [
                        Color(red: 0.032, green: 0.035, blue: 0.044, opacity: 0.84),
                        Color(red: 0.012, green: 0.014, blue: 0.018, opacity: 0.91),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                ObsidianPopoverWindowAppearance()
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .onAppear(perform: refreshState)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refreshState()
        }
    }

    private func headerBar(hotkeyDisplay: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "pencil.and.scribble")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PadrawPopoverPalette.accent)
            Text("Padraw")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(PadrawPopoverPalette.primaryText)
            Spacer()
            Text(hotkeyDisplay)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PadrawPopoverPalette.secondaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.07))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.75)
                )
        }
        .padding(.horizontal, 2)
    }

    private var quickStartCard: some View {
        ObsidianSectionCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("快速开始")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PadrawPopoverPalette.secondaryText)

                HStack(spacing: 8) {
                    quickActionButton(title: "空白画纸", symbol: "square.and.pencil", origin: .blankSheet, enabled: true)
                    quickActionButton(title: "框选截图", symbol: "viewfinder", origin: .regionCapture, enabled: true)
                    quickActionButton(
                        title: "剪贴板图片",
                        subtitle: hasClipboardImage ? nil : "无图片",
                        symbol: "clipboard",
                        origin: .clipboardImage,
                        enabled: hasClipboardImage
                    )
                }
            }
        }
    }

    private func quickActionButton(
        title: String,
        subtitle: String? = nil,
        symbol: String,
        origin: SketchOrigin,
        enabled: Bool
    ) -> some View {
        Button {
            dismiss()
            actions.startSketch(origin)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(enabled ? PadrawPopoverPalette.primaryText : PadrawPopoverPalette.tertiaryText)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(enabled ? PadrawPopoverPalette.primaryText : PadrawPopoverPalette.tertiaryText)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(PadrawPopoverPalette.tertiaryText)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.vertical, 4)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(
            .padrawInteractive(
                cornerRadius: 9,
                baseFill: PadrawPopoverPalette.controlFill,
                hoverFill: PadrawPopoverPalette.controlHoverFill,
                pressedFill: PadrawPopoverPalette.controlPressedFill,
                baseBorder: PadrawPopoverPalette.controlBorder,
                hoverBorder: PadrawPopoverPalette.controlHoverBorder
            )
        )
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
    }

    private var settingsCard: some View {
        ObsidianSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                wheelStylePickerRow(hotkeyDisplay: settings.hotkey.displayString)

                cardHairline

                HStack(alignment: .top) {
                    Text("全局唤起快捷键")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PadrawPopoverPalette.primaryText)
                        .padding(.top, 5)
                    Spacer()
                    HotkeyRecorderView(combo: settings.hotkey) { actions.updateHotkey($0) }
                }

                cardHairline

                SheetTonePickerView(selection: $settings.defaultTone)

                cardHairline

                HStack {
                    Text("每次画完自动保存")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PadrawPopoverPalette.primaryText)
                    Spacer()
                    Toggle("", isOn: $settings.autoSaveEnabled)
                        .labelsHidden()
                        .accessibilityLabel("每次画完自动保存")
                        .toggleStyle(.switch)
                        .tint(PadrawPopoverPalette.accent)
                        .controlSize(.small)
                }

                cardHairline

                archiveFolderSection(
                    path: settings.archiveFolderPath,
                    expandedPath: archiveFolderExpandedPath
                )
            }
        }
    }

    private func wheelStylePickerRow(hotkeyDisplay: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("发射轮风格")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PadrawPopoverPalette.primaryText)
                Spacer()
                Text("按 \(hotkeyDisplay) 体验")
                    .font(.system(size: 10))
                    .foregroundStyle(PadrawPopoverPalette.tertiaryText)
            }

            HStack(spacing: 4) {
                ForEach(LaunchWheelStyleVariant.allCases, id: \.rawValue) { variant in
                    let isSelected = settings.launchWheelStyle == variant
                    Button {
                        guard settings.launchWheelStyle != variant else { return }
                        withAnimation(PadrawMotion.spatialAnimation(for: .control, reduceMotion: reduceMotion)) {
                            settings.launchWheelStyle = variant
                        }
                    } label: {
                        Text(variant.displayName)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? PadrawPopoverPalette.primaryText : PadrawPopoverPalette.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(PadrawPopoverPalette.accentSoftFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(PadrawPopoverPalette.accentBorder, lineWidth: 0.75)
                                )
                                .matchedGeometryEffect(id: "wheelStyleSelection", in: wheelStyleNamespace)
                        }
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.black.opacity(0.36))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
            )
        }
    }

    private func archiveFolderSection(path: String, expandedPath: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("归档目录")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PadrawPopoverPalette.primaryText)
                Spacer()
                darkPillButton("更改…") {
                    dismiss()
                    Task { @MainActor in actions.chooseArchiveFolder() }
                }
                darkPillButton("打开") {
                    actions.openArchiveFolder()
                }
            }
            Text(path)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(PadrawPopoverPalette.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(expandedPath)
        }
    }

    private var devicesCard: some View {
        ObsidianSectionCard {
            DeviceListSectionView(
                devices: onlineDevices,
                selectedDeviceID: $settings.defaultDeviceID,
                onRefresh: refreshState
            )
        }
    }

    private func hotkeyErrorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(PadrawPopoverPalette.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button { actions.clearHotkeyError() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(PadrawPopoverPalette.secondaryText)
                    .padding(3)
                    .contentShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .buttonStyle(
                .padrawInteractive(
                    cornerRadius: 4,
                    baseFill: .clear,
                    hoverFill: Color.white.opacity(0.10),
                    pressedFill: Color.white.opacity(0.16),
                    baseBorder: .clear,
                    hoverBorder: .clear
                )
            )
            .accessibilityLabel("关闭")
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.14)))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.75)
        )
    }

    private func footerBar(hotkeyDisplay: String) -> some View {
        HStack {
            Text("按 \(hotkeyDisplay) 随时唤起")
                .font(.system(size: 10.5))
                .foregroundStyle(PadrawPopoverPalette.tertiaryText)
            Spacer()
            Button {
                actions.quit()
            } label: {
                Text("退出 Padraw")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PadrawPopoverPalette.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .keyboardShortcut("q", modifiers: .command)
            .buttonStyle(
                .padrawInteractive(
                    cornerRadius: 7,
                    baseFill: PadrawPopoverPalette.controlFill,
                    hoverFill: PadrawPopoverPalette.controlHoverFill,
                    pressedFill: PadrawPopoverPalette.controlPressedFill,
                    baseBorder: PadrawPopoverPalette.controlBorder,
                    hoverBorder: PadrawPopoverPalette.controlHoverBorder
                )
            )
        }
        .padding(.horizontal, 2)
    }

    private func darkPillButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(PadrawPopoverPalette.primaryText)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(
            .padrawInteractive(
                cornerRadius: 6,
                baseFill: PadrawPopoverPalette.controlFill,
                hoverFill: PadrawPopoverPalette.controlHoverFill,
                pressedFill: PadrawPopoverPalette.controlPressedFill,
                baseBorder: PadrawPopoverPalette.controlBorder,
                hoverBorder: PadrawPopoverPalette.controlHoverBorder
            )
        )
    }

    private var cardHairline: some View {
        Rectangle()
            .fill(PadrawPopoverPalette.innerDivider)
            .frame(height: 0.75)
    }

    private func refreshState() {
        hasClipboardImage = actions.hasClipboardImage()
        onlineDevices = actions.availableDevices()
    }
}

private struct ObsidianSectionCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(PadrawPopoverPalette.cardFill)
            }
            .overlay {
                shape
                    .strokeBorder(PadrawPopoverPalette.cardBorder, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
    }
}

@MainActor
private struct ObsidianPopoverWindowAppearance: NSViewRepresentable {
    func makeNSView(context: Context) -> AppearanceAnchorNSView {
        AppearanceAnchorNSView()
    }

    func updateNSView(_ nsView: AppearanceAnchorNSView, context: Context) {
        nsView.applyDarkAppearanceIfNeeded()
    }
}

@MainActor
private final class AppearanceAnchorNSView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyDarkAppearanceIfNeeded()
    }

    func applyDarkAppearanceIfNeeded() {
        guard let window else { return }
        if window.appearance?.name != .darkAqua {
            window.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
