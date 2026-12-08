import AppKit
import Carbon.HIToolbox
import CoreGraphics
import PadrawModels

public nonisolated enum HotkeyPhase: Sendable, Equatable {
    case pressed(cursorScreenPoint: CGPoint)
    case released(cursorScreenPoint: CGPoint)
}

public nonisolated enum HotkeyMonitorError: Error, LocalizedError, Equatable, Sendable {
    case handlerInstallationFailed(OSStatus)
    case registrationFailed(OSStatus)

    public var errorDescription: String? {
        switch self {
        case let .handlerInstallationFailed(status):
            "无法安装全局快捷键监听器（错误码 \(status)）"
        case let .registrationFailed(status):
            "快捷键注册失败（可能已被其他应用占用，错误码 \(status)）"
        }
    }
}

@MainActor
public protocol HotkeyMonitor: AnyObject {
    var onEvent: ((HotkeyPhase) -> Void)? { get set }
    func register(_ combo: KeyCombo) throws
    func unregister()
}

@MainActor
public final class CarbonHotkeyAdapter: HotkeyMonitor {
    private static let hotKeySignature: OSType = fourCharCode("PDRW")
    private static var nextHotKeyID: UInt32 = 1

    private static func fourCharCode(_ code: StaticString) -> OSType {
        code.withUTF8Buffer { buffer in
            precondition(buffer.count == 4)
            return buffer.reduce(OSType(0)) { ($0 << 8) | OSType($1) }
        }
    }

    public var onEvent: ((HotkeyPhase) -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private var activeHotKeyID: UInt32?

    public init() {}

    isolated deinit {
        unregister()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    public func register(_ combo: KeyCombo) throws {
        unregister()
        try installEventHandlerIfNeeded()

        let identifier = Self.allocateHotKeyID()
        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: identifier)
        var newHotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &newHotKeyRef
        )
        guard status == noErr, let newHotKeyRef else {
            throw HotkeyMonitorError.registrationFailed(status)
        }

        hotKeyRef = newHotKeyRef
        activeHotKeyID = identifier
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        activeHotKeyID = nil
    }

    private func installEventHandlerIfNeeded() throws {
        guard eventHandlerRef == nil else {
            return
        }

        let eventTypes = [
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            ),
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyReleased)
            ),
        ]

        var handlerRef: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            carbonHotKeyEventHandler,
            eventTypes.count,
            eventTypes,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
        guard status == noErr, let handlerRef else {
            throw HotkeyMonitorError.handlerInstallationFailed(status)
        }
        eventHandlerRef = handlerRef
    }

    fileprivate func handleCarbonEvent(kind: UInt32, hotKeyID: EventHotKeyID) -> Bool {
        guard hotKeyID.signature == Self.hotKeySignature,
              hotKeyID.id == activeHotKeyID else {
            return false
        }

        let cursorScreenPoint = NSEvent.mouseLocation
        switch kind {
        case UInt32(kEventHotKeyPressed):
            onEvent?(.pressed(cursorScreenPoint: cursorScreenPoint))
            return true
        case UInt32(kEventHotKeyReleased):
            onEvent?(.released(cursorScreenPoint: cursorScreenPoint))
            return true
        default:
            return false
        }
    }

    private static func allocateHotKeyID() -> UInt32 {
        let current = nextHotKeyID
        nextHotKeyID = nextHotKeyID &+ 1
        if nextHotKeyID == 0 {
            nextHotKeyID = 1
        }
        return current
    }
}

private nonisolated func carbonHotKeyEventHandler(
    _: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else {
        return OSStatus(eventNotHandledErr)
    }

    var incomingID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &incomingID
    )
    guard status == noErr else {
        return OSStatus(eventNotHandledErr)
    }

    let kind = GetEventKind(event)
    let adapter = Unmanaged<CarbonHotkeyAdapter>.fromOpaque(userData).takeUnretainedValue()
    let handled = MainActor.assumeIsolated {
        adapter.handleCarbonEvent(kind: kind, hotKeyID: incomingID)
    }
    return handled ? noErr : OSStatus(eventNotHandledErr)
}
