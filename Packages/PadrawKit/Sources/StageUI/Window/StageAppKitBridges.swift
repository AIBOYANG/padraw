import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Drag-scoped Carbon Esc hotkey so non-activating resize cancellation works across apps
/// without requiring macOS Accessibility or Input Monitoring permission.
@MainActor
final class DragEscapeHotKeySession {
    private static let hotKeySignature: OSType = fourCharCode("PRDR")
    private static let hotKeyID: UInt32 = 1

    private static func fourCharCode(_ code: StaticString) -> OSType {
        code.withUTF8Buffer { buffer in
            precondition(buffer.count == 4)
            return buffer.reduce(OSType(0)) { ($0 << 8) | OSType($1) }
        }
    }

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private let onEscape: () -> Void

    var isRegistered: Bool {
        eventHandlerRef != nil && hotKeyRef != nil
    }

    init(onEscape: @escaping () -> Void) {
        self.onEscape = onEscape
        register()
    }

    isolated deinit {
        invalidate()
    }

    func invalidate() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func register() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        var handlerRef: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetEventDispatcherTarget(),
            Self.carbonHandler,
            1,
            &eventSpec,
            selfPointer,
            &handlerRef
        )
        guard installStatus == noErr, let handlerRef else {
            return
        }

        let id = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyID)
        var registeredRef: EventHotKeyRef?
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_Escape),
            0,
            id,
            GetEventDispatcherTarget(),
            0,
            &registeredRef
        )
        guard registerStatus == noErr, let registeredRef else {
            RemoveEventHandler(handlerRef)
            return
        }

        self.eventHandlerRef = handlerRef
        self.hotKeyRef = registeredRef
    }

    private static let carbonHandler: EventHandlerUPP = { _, event, userData in
        guard let event, let userData else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr,
              hotKeyID.signature == DragEscapeHotKeySession.hotKeySignature,
              hotKeyID.id == DragEscapeHotKeySession.hotKeyID else {
            return OSStatus(eventNotHandledErr)
        }
        let session = Unmanaged<DragEscapeHotKeySession>.fromOpaque(userData).takeUnretainedValue()
        MainActor.assumeIsolated {
            session.onEscape()
        }
        return noErr
    }
}

@MainActor
struct StageWindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> StageWindowDragNSView {
        StageWindowDragNSView()
    }

    func updateNSView(_ nsView: StageWindowDragNSView, context: Context) {}
}

@MainActor
final class StageWindowDragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        if let stagePanel = window as? StagePanel {
            _ = stagePanel.cancelInFlightFrameAnimation()
        }

        let startMouse = NSEvent.mouseLocation
        let startOrigin = window.frame.origin

        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { trackedEvent, stop in
            guard let trackedEvent else {
                stop.pointee = true
                return
            }
            switch trackedEvent.type {
            case .leftMouseDragged:
                let currentMouse = NSEvent.mouseLocation
                window.setFrameOrigin(
                    NSPoint(
                        x: startOrigin.x + (currentMouse.x - startMouse.x),
                        y: startOrigin.y + (currentMouse.y - startMouse.y)
                    )
                )
            case .leftMouseUp:
                stop.pointee = true
            default:
                break
            }
        }
    }
}
