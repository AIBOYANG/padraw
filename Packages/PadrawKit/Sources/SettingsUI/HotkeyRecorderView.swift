import AppKit
import Carbon.HIToolbox
import Observation
import PadrawDesign
import PadrawModels
import SwiftUI

struct HotkeyRecorderView: View {
    let combo: KeyCombo
    let onCommit: (KeyCombo) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var recorder = HotkeyRecorderController()
    @State private var shakeTrigger = 0

    var body: some View {
        let shouldReduceMotion = reduceMotion
        let controlAnimation = PadrawMotion.animation(for: .control, reduceMotion: shouldReduceMotion)

        VStack(alignment: .trailing, spacing: 4) {
            Button {
                if recorder.isRecording {
                    recorder.stopRecording()
                } else {
                    recorder.startRecording(onCommit: onCommit)
                }
            } label: {
                HStack(spacing: 6) {
                    if recorder.isRecording {
                        RecordingPulseDot(isWarning: recorder.needsModifierHint)
                        Text("按下新快捷键…")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PadrawPopoverPalette.primaryText)
                    } else {
                        Text(combo.displayString)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PadrawPopoverPalette.primaryText)
                    }
                }
                .transaction { $0.animation = nil }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(minWidth: 108)
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(
                HotkeyCapsuleButtonStyle(
                    isRecording: recorder.isRecording,
                    isWarning: recorder.needsModifierHint,
                    stateAnimation: controlAnimation
                )
            )
            .keyframeAnimator(
                initialValue: CGFloat.zero,
                trigger: shakeTrigger
            ) { content, offset in
                content.offset(x: shouldReduceMotion ? 0 : offset)
            } keyframes: { _ in
                LinearKeyframe(-4, duration: 0.045)
                LinearKeyframe(4, duration: 0.065)
                LinearKeyframe(-3, duration: 0.060)
                LinearKeyframe(2, duration: 0.055)
                LinearKeyframe(0, duration: 0.050)
            }
            .onChange(of: recorder.rejectionCount) { _, _ in
                guard !reduceMotion else { return }
                shakeTrigger += 1
            }

            if recorder.isRecording {
                Text(recorder.needsModifierHint ? "需包含 ⌘ / ⌥ / ⌃ / ⇧ 修饰键" : "按 Esc 取消录入")
                    .font(.system(size: 10))
                    .foregroundStyle(recorder.needsModifierHint ? .orange : PadrawPopoverPalette.secondaryText)
                    .allowsHitTesting(false)
            }
        }
        .onDisappear {
            recorder.stopRecording()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            recorder.stopRecording()
        }
    }
}

private struct HotkeyCapsuleButtonStyle: ButtonStyle {
    let isRecording: Bool
    let isWarning: Bool
    let stateAnimation: Animation?

    func makeBody(configuration: Configuration) -> some View {
        HotkeyCapsuleButtonBody(
            configuration: configuration,
            isRecording: isRecording,
            isWarning: isWarning,
            stateAnimation: stateAnimation
        )
    }
}

private struct HotkeyCapsuleButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isRecording: Bool
    let isWarning: Bool
    let stateAnimation: Animation?

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fillColor: Color {
        if isRecording {
            return isWarning ? Color.orange.opacity(0.18) : PadrawPopoverPalette.accentSoftFill
        }
        if configuration.isPressed { return PadrawPopoverPalette.controlPressedFill }
        if isHovered { return PadrawPopoverPalette.controlHoverFill }
        return PadrawPopoverPalette.controlFill
    }

    private var borderColor: Color {
        if isRecording {
            return isWarning ? .orange : PadrawPopoverPalette.accentBorder
        }
        if isHovered || configuration.isPressed { return PadrawPopoverPalette.controlHoverBorder }
        return PadrawPopoverPalette.controlBorder
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let hoverAnimation = PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion)
        let pressAnimation = PadrawMotion.spatialAnimation(for: .micro, reduceMotion: reduceMotion)

        configuration.label
            .background {
                shape
                    .fill(fillColor)
                    .animation(stateAnimation, value: isRecording)
                    .animation(stateAnimation, value: isWarning)
                    .animation(hoverAnimation, value: isHovered)
                    .animation(hoverAnimation, value: configuration.isPressed)
            }
            .overlay {
                shape
                    .strokeBorder(borderColor, lineWidth: isRecording ? 1.25 : 0.75)
                    .animation(stateAnimation, value: isRecording)
                    .animation(stateAnimation, value: isWarning)
                    .animation(hoverAnimation, value: isHovered)
                    .animation(hoverAnimation, value: configuration.isPressed)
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

private struct RecordingPulseDot: View {
    let isWarning: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        Circle()
            .fill(isWarning ? Color.orange : PadrawPopoverPalette.accent)
            .frame(width: 6, height: 6)
            .opacity(reduceMotion ? 1.0 : (isPulsing ? 0.35 : 1.0))
            .animation(
                PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion),
                value: isWarning
            )
            .onAppear {
                updatePulseState(reduceMotion: reduceMotion)
            }
            .onChange(of: reduceMotion) { _, newValue in
                updatePulseState(reduceMotion: newValue)
            }
    }

    private func updatePulseState(reduceMotion: Bool) {
        if reduceMotion {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                isPulsing = false
            }
        } else {
            withAnimation(PadrawMotion.animation(for: .ambient, reduceMotion: false)) {
                isPulsing = true
            }
        }
    }
}

nonisolated enum HotkeyCaptureOutcome: Equatable, Sendable {
    case cancelled
    case missingModifier
    case recorded(KeyCombo)
}

@MainActor
@Observable
final class HotkeyRecorderController {
    private(set) var isRecording = false
    private(set) var needsModifierHint = false
    private(set) var rejectionCount = 0

    @ObservationIgnored private let onRejectHaptic: () -> Void
    @ObservationIgnored private var eventMonitor: Any?
    @ObservationIgnored private var onCommit: ((KeyCombo) -> Void)?

    init(onRejectHaptic: @escaping () -> Void = { PadrawHaptics.perform(.reject) }) {
        self.onRejectHaptic = onRejectHaptic
    }

    isolated deinit {
        stopRecording()
    }

    func startRecording(installEventMonitor: Bool = true, onCommit: @escaping (KeyCombo) -> Void) {
        stopRecording()
        self.onCommit = onCommit
        isRecording = true
        needsModifierHint = false

        if installEventMonitor {
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKeyDown(event)
            }
        }
    }

    func stopRecording() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        onCommit = nil
        isRecording = false
        needsModifierHint = false
    }

    @discardableResult
    func processKeyDown(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
        guard isRecording else { return false }

        switch Self.interpretKeyEvent(keyCode: keyCode, modifierFlags: modifierFlags) {
        case .cancelled:
            stopRecording()
        case .missingModifier:
            needsModifierHint = true
            rejectionCount += 1
            onRejectHaptic()
        case let .recorded(combo):
            let commitHandler = onCommit
            stopRecording()
            commitHandler?(combo)
        }
        return true
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        processKeyDown(keyCode: event.keyCode, modifierFlags: event.modifierFlags) ? nil : event
    }

    nonisolated static func interpretKeyEvent(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags
    ) -> HotkeyCaptureOutcome {
        if keyCode == UInt16(kVK_Escape) {
            return .cancelled
        }

        let modifiers = carbonModifiers(from: modifierFlags)
        guard modifiers != 0 else {
            return .missingModifier
        }

        return .recorded(
            KeyCombo(
                keyCode: UInt32(keyCode),
                carbonModifiers: modifiers
            )
        )
    }

    nonisolated static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        let relevant = flags.intersection(.deviceIndependentFlagsMask)
        var result: UInt32 = 0
        if relevant.contains(.command) { result |= UInt32(cmdKey) }
        if relevant.contains(.option) { result |= UInt32(optionKey) }
        if relevant.contains(.control) { result |= UInt32(controlKey) }
        if relevant.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }
}
