import AppKit
import ContinuityBridge
import CoreGraphics
import Foundation
import PadrawModels

@MainActor
public final class SimulatedMarkupAdapter: MarkupDriver {
    public nonisolated struct BeginCall: Equatable, Sendable {
        public let basePNG: Data
        public let archivedModel: Data?
        public let preferredDeviceID: TargetDevice.ID?

        public init(basePNG: Data, archivedModel: Data?, preferredDeviceID: TargetDevice.ID?) {
            self.basePNG = basePNG
            self.archivedModel = archivedModel
            self.preferredDeviceID = preferredDeviceID
        }
    }

    public var devices: [TargetDevice]
    public var connectionMode: MarkupConnectionMode?
    public var connectsSynchronouslyOnSwitch: Bool = false
    public var exportedImage: CGImage
    public var exportedArchivedModel: Data?

    public private(set) var beginCalls: [BeginCall] = []
    public private(set) var switchDeviceCalls: [TargetDevice.ID] = []
    public private(set) var endSessionCount: Int = 0
    public private(set) var isSessionActive: Bool = false
    public private(set) var activeDevice: TargetDevice?

    private var activeMode: MarkupConnectionMode?
    private var eventHandler: (@MainActor (MarkupSessionEvent) -> Void)?

    public init(
        devices: [TargetDevice] = [],
        connectionMode: MarkupConnectionMode? = nil,
        exportedImage: CGImage? = nil,
        exportedArchivedModel: Data? = nil
    ) {
        self.devices = devices
        self.connectionMode = connectionMode
        self.exportedImage = exportedImage ?? TestImageFixtures.makeSolidImage(
            width: 4,
            height: 4,
            red: 1,
            green: 1,
            blue: 1
        )
        self.exportedArchivedModel = exportedArchivedModel
    }

    public func availableDevices() -> [TargetDevice] {
        devices
    }

    public func beginSession(
        basePNG: Data,
        archivedModel: Data?,
        preferredDeviceID: TargetDevice.ID?,
        onEvent: @escaping @MainActor (MarkupSessionEvent) -> Void
    ) throws -> (canvasView: NSView, mode: MarkupConnectionMode) {
        beginCalls.append(
            BeginCall(
                basePNG: basePNG,
                archivedModel: archivedModel,
                preferredDeviceID: preferredDeviceID
            )
        )
        isSessionActive = true
        eventHandler = onEvent

        let resolvedMode: MarkupConnectionMode
        if let connectionMode {
            resolvedMode = connectionMode
            if case let .automated(device, _) = connectionMode {
                activeDevice = device
            } else {
                activeDevice = nil
            }
        } else {
            let selected = TargetDevice.selectPreferred(from: devices, preferredID: preferredDeviceID)
            activeDevice = selected
            resolvedMode = .automated(activeDevice: selected)
        }

        activeMode = resolvedMode
        return (canvasView: NSView(), mode: resolvedMode)
    }

    @discardableResult
    public func switchDevice(to deviceID: TargetDevice.ID) throws -> MarkupConnectionMode {
        guard isSessionActive else {
            throw MarkupDriverError.sessionNotActive
        }
        if case let .manualToolbarFallback(reason) = activeMode {
            throw MarkupDriverError.sidecarUnavailable(reason)
        }
        guard let target = devices.first(where: { $0.id == deviceID }) else {
            throw MarkupDriverError.deviceNotFound(deviceID)
        }
        activeDevice = target
        let mode = MarkupConnectionMode.automated(
            activeDevice: target,
            isConnected: connectsSynchronouslyOnSwitch
        )
        activeMode = mode
        switchDeviceCalls.append(deviceID)
        return mode
    }

    public func exportCurrentImage() throws -> (image: CGImage, archivedModel: Data?) {
        guard isSessionActive else {
            throw MarkupDriverError.sessionNotActive
        }
        return (image: exportedImage, archivedModel: exportedArchivedModel)
    }

    public func endSession() {
        endSessionCount += 1
        isSessionActive = false
        activeDevice = nil
        activeMode = nil
        eventHandler = nil
    }

    public func simulateDeviceConnected() {
        guard isSessionActive else { return }
        if case let .automated(device, _) = activeMode {
            activeMode = .automated(activeDevice: device, isConnected: true)
        }
        eventHandler?(.deviceConnected)
    }

    public func simulateRemoteCompleted(image: CGImage? = nil, archivedModel: Data? = nil) {
        guard isSessionActive else { return }
        let resolvedImage = image ?? exportedImage
        eventHandler?(.remoteCompleted(resolvedImage, archivedModel: archivedModel))
    }

    public func simulateDisconnect(reason: String) {
        guard isSessionActive else { return }
        eventHandler?(.deviceDisconnected(reason))
    }
}
