import CoreGraphics
import PadrawModels
import SystemIO

@MainActor
public final class SimulatedHotkeyAdapter: HotkeyMonitor {
    public var onEvent: ((HotkeyPhase) -> Void)?
    public private(set) var registeredCombo: KeyCombo?
    public var registrationError: (any Error)?

    public init() {}

    public func register(_ combo: KeyCombo) throws {
        if let registrationError {
            throw registrationError
        }
        registeredCombo = combo
    }

    public func unregister() {
        registeredCombo = nil
    }

    public func simulatePress(at cursorScreenPoint: CGPoint = .zero) {
        onEvent?(.pressed(cursorScreenPoint: cursorScreenPoint))
    }

    public func simulateRelease(at cursorScreenPoint: CGPoint = .zero) {
        onEvent?(.released(cursorScreenPoint: cursorScreenPoint))
    }
}
