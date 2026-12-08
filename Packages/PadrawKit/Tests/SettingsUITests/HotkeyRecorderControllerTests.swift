import AppKit
import Carbon.HIToolbox
import PadrawModels
@testable import SettingsUI
import Testing

@Suite("HotkeyRecorderController")
struct HotkeyRecorderControllerTests {
    @Test("Escape cancels recording without committing or rejecting")
    @MainActor
    func escapeCancelsRecording() {
        var rejectHapticCount = 0
        var committed: [KeyCombo] = []
        let controller = HotkeyRecorderController(onRejectHaptic: { rejectHapticCount += 1 })

        controller.startRecording(installEventMonitor: false) { committed.append($0) }
        #expect(controller.isRecording)

        let handled = controller.processKeyDown(keyCode: UInt16(kVK_Escape), modifierFlags: [])
        #expect(handled)
        #expect(!controller.isRecording)
        #expect(!controller.needsModifierHint)
        #expect(controller.rejectionCount == 0)
        #expect(rejectHapticCount == 0)
        #expect(committed.isEmpty)
    }

    @Test("Key without modifier rejects, sets hint, increments counter, and triggers haptic while staying in recording state")
    @MainActor
    func modifierlessKeyRejectsAndStaysRecording() {
        var rejectHapticCount = 0
        var committed: [KeyCombo] = []
        let controller = HotkeyRecorderController(onRejectHaptic: { rejectHapticCount += 1 })

        controller.startRecording(installEventMonitor: false) { committed.append($0) }

        let handled = controller.processKeyDown(keyCode: UInt16(kVK_Space), modifierFlags: [])
        #expect(handled)
        #expect(controller.isRecording)
        #expect(controller.needsModifierHint)
        #expect(controller.rejectionCount == 1)
        #expect(rejectHapticCount == 1)
        #expect(committed.isEmpty)
    }

    @Test("Valid key combo commits mapped Carbon modifiers and stops recording")
    @MainActor
    func validComboCommitsAndStopsRecording() {
        var committed: [KeyCombo] = []
        let controller = HotkeyRecorderController(onRejectHaptic: {})

        controller.startRecording(installEventMonitor: false) { committed.append($0) }

        let handled = controller.processKeyDown(
            keyCode: UInt16(kVK_ANSI_D),
            modifierFlags: [.command, .option, .shift]
        )
        #expect(handled)
        #expect(!controller.isRecording)
        #expect(!controller.needsModifierHint)
        #expect(committed == [
            KeyCombo(
                keyCode: UInt32(kVK_ANSI_D),
                carbonModifiers: UInt32(cmdKey | optionKey | shiftKey)
            )
        ])
    }

    @Test("Ignores key events when not recording")
    @MainActor
    func ignoresKeyDownWhenIdle() {
        let controller = HotkeyRecorderController(onRejectHaptic: {})
        #expect(!controller.processKeyDown(keyCode: UInt16(kVK_Space), modifierFlags: [.option]))
    }

    @Test("Maps only device-independent modifier flags to Carbon modifier bits")
    func carbonModifierMapping() {
        let mapped = HotkeyRecorderController.carbonModifiers(
            from: [.command, .option, .control, .shift, .capsLock, .function]
        )
        #expect(mapped == UInt32(cmdKey | optionKey | controlKey | shiftKey))
        #expect(HotkeyRecorderController.carbonModifiers(from: [.capsLock, .numericPad]) == 0)
    }
}
