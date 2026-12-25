import Foundation
import PadrawDiagnostics

@MainActor
final class SidecarKVOBridge: NSObject {
    private nonisolated(unsafe) static var kvoContext: UInt8 = 0
    nonisolated static let unexpectedDisconnectMessage = "目标设备连接意外断开"
    nonisolated static let cancelledSessionMessage = "目标设备已取消本次绘画回合"
    nonisolated static let timeoutMessage = "连接目标设备超时，请确认设备已解锁并在附近"

    private weak var sidecarController: NSObject?
    private var observedRequest: NSObject?
    private var observedControllerKeyPaths: [String] = []
    private var observedRequestKeyPaths: [String] = []
    private var hasSeenActiveSession = false
    private var didNotifyConnected = false
    private var didDeliverTerminalEvent = false
    private var isStopped = false
    private var pendingConnectedTask: Task<Void, Never>?
    private var pendingTerminalTask: Task<Void, Never>?

    private let onConnected: @MainActor () -> Void
    private let onCompleted: @MainActor () -> Void
    private let onDisconnected: @MainActor (String) -> Void

    init(
        sidecarController: NSObject,
        alreadyConnected: Bool = false,
        onConnected: @escaping @MainActor () -> Void = {},
        onCompleted: @escaping @MainActor () -> Void,
        onDisconnected: @escaping @MainActor (String) -> Void
    ) {
        self.sidecarController = sidecarController
        self.hasSeenActiveSession = alreadyConnected
        self.didNotifyConnected = alreadyConnected
        self.onConnected = onConnected
        self.onCompleted = onCompleted
        self.onDisconnected = onDisconnected
        super.init()
        startObserving(sidecarController)
    }

    isolated deinit {
        stopObserving()
    }

    func stopObserving() {
        isStopped = true
        didDeliverTerminalEvent = true
        pendingConnectedTask?.cancel()
        pendingConnectedTask = nil
        pendingTerminalTask?.cancel()
        pendingTerminalTask = nil
        removeAllObservers()
    }

    private func removeAllObservers() {
        detachRequestObserver()
        if let controller = sidecarController {
            for keyPath in observedControllerKeyPaths {
                controller.removeObserver(self, forKeyPath: keyPath, context: &Self.kvoContext)
            }
        }
        observedControllerKeyPaths.removeAll()
        sidecarController = nil
    }

    override nonisolated func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard context == &Self.kvoContext else {
            super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
            return
        }
        guard let keyPath else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                self.handleKeyPathChange(keyPath)
            }
        } else {
            Task { @MainActor [weak self] in
                self?.handleKeyPathChange(keyPath)
            }
        }
    }

    private func startObserving(_ controller: NSObject) {
        if ObjCRuntimeInvoker.responds(controller, selector: ContinuitySelectors.request) {
            controller.addObserver(
                self,
                forKeyPath: ContinuitySelectors.request,
                options: [.initial, .new],
                context: &Self.kvoContext
            )
            observedControllerKeyPaths.append(ContinuitySelectors.request)
        }
        if ObjCRuntimeInvoker.responds(controller, selector: ContinuitySelectors.connectedDevice) {
            controller.addObserver(
                self,
                forKeyPath: ContinuitySelectors.connectedDevice,
                options: [.old, .new],
                context: &Self.kvoContext
            )
            observedControllerKeyPaths.append(ContinuitySelectors.connectedDevice)
            if ObjCRuntimeInvoker.callObjectGetter(controller, selector: ContinuitySelectors.connectedDevice) != nil {
                hasSeenActiveSession = true
                deliverConnectedIfNeeded()
            }
        }
    }

    private func handleKeyPathChange(_ keyPath: String) {
        guard !didDeliverTerminalEvent, let controller = sidecarController else { return }

        switch keyPath {
        case ContinuitySelectors.request:
            let nextRequest = ObjCRuntimeInvoker.callObjectGetter(
                controller,
                selector: ContinuitySelectors.request
            ) as? NSObject
            handleRequestTransition(to: nextRequest)
        case ContinuitySelectors.finishedKeyPath, ContinuitySelectors.cancelledKeyPath:
            if let request = observedRequest {
                evaluateRequestTerminalState(request, forceTerminal: false)
            }
        case ContinuitySelectors.connectedDevice:
            let connected = ObjCRuntimeInvoker.callObjectGetter(
                controller,
                selector: ContinuitySelectors.connectedDevice
            )
            if connected != nil {
                hasSeenActiveSession = true
                deliverConnectedIfNeeded()
            } else if hasSeenActiveSession {
                if let request = observedRequest {
                    evaluateRequestTerminalState(request, forceTerminal: true)
                } else {
                    deliverDisconnect(Self.unexpectedDisconnectMessage)
                }
            }
        default:
            break
        }
    }

    private func handleRequestTransition(to nextRequest: NSObject?) {
        guard nextRequest !== observedRequest else { return }
        let previousRequest = observedRequest
        detachRequestObserver()

        if let nextRequest {
            hasSeenActiveSession = true
            attachRequestObserver(nextRequest)
            evaluateRequestTerminalState(nextRequest, forceTerminal: false)
        } else if let previousRequest, hasSeenActiveSession {
            evaluateRequestTerminalState(previousRequest, forceTerminal: true)
        }
    }

    private func attachRequestObserver(_ request: NSObject) {
        observedRequest = request
        let candidates: [(keyPath: String, getter: String)] = [
            (ContinuitySelectors.finishedKeyPath, ContinuitySelectors.isFinished),
            (ContinuitySelectors.cancelledKeyPath, ContinuitySelectors.isCancelled),
        ]
        for candidate in candidates where ObjCRuntimeInvoker.responds(request, selector: candidate.getter) {
            request.addObserver(self, forKeyPath: candidate.keyPath, options: [.new], context: &Self.kvoContext)
            observedRequestKeyPaths.append(candidate.keyPath)
        }
    }

    private func detachRequestObserver() {
        if let request = observedRequest {
            for keyPath in observedRequestKeyPaths {
                request.removeObserver(self, forKeyPath: keyPath, context: &Self.kvoContext)
            }
        }
        observedRequestKeyPaths.removeAll()
        observedRequest = nil
    }

    private func evaluateRequestTerminalState(_ request: NSObject, forceTerminal: Bool) {
        guard !didDeliverTerminalEvent else { return }

        let isCancelled = ObjCRuntimeInvoker.callBoolGetter(request, selector: ContinuitySelectors.isCancelled) ?? false
        let isFinished = ObjCRuntimeInvoker.callBoolGetter(request, selector: ContinuitySelectors.isFinished) ?? false
        let error = ObjCRuntimeInvoker.callObjectGetter(request, selector: ContinuitySelectors.error) as? NSError
        let isUserCancel = Self.isUserCancelledError(error)

        // In Continuity Markup, strokes stream live over AKSidecarController.annotationsStream.
        // Tapping ✓ (Done) on the iPad closes the active SidecarRequest with isCancelled == true
        // and either error == nil or NSUserCancelledError. Once the device actually connected,
        // treat that clean termination as normal completion so streamed strokes export cleanly.
        if let error, !isUserCancel, isFinished || isCancelled || forceTerminal {
            PadrawLog.continuity.error(
                "Sidecar request failed domain=\(error.domain, privacy: .public) code=\(error.code, privacy: .public) finished=\(isFinished, privacy: .public) cancelled=\(isCancelled, privacy: .public) desc=\(error.localizedDescription, privacy: .public)"
            )
            deliverDisconnect(Self.localizedDisconnectMessage(for: error, fallback: Self.unexpectedDisconnectMessage))
        } else if isCancelled || isUserCancel {
            if didNotifyConnected {
                PadrawLog.continuity.info("Sidecar request closed after connection; treating as remote completion")
                deliverCompletion()
            } else {
                PadrawLog.continuity.warning("Sidecar request cancelled before device connected")
                deliverDisconnect(Self.localizedDisconnectMessage(for: error, fallback: Self.cancelledSessionMessage))
            }
        } else if isFinished {
            PadrawLog.continuity.info("Sidecar request finished cleanly")
            deliverCompletion()
        } else if forceTerminal {
            PadrawLog.continuity.warning("Sidecar session terminated without request error")
            deliverDisconnect(Self.unexpectedDisconnectMessage)
        }
    }

    private static func isUserCancelledError(_ error: NSError?) -> Bool {
        guard let error else { return false }
        return error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError
    }

    private static func localizedDisconnectMessage(for error: NSError?, fallback: String) -> String {
        guard let error else { return fallback }
        if (error.domain == NSURLErrorDomain && error.code == NSURLErrorTimedOut)
            || (error.domain == NSPOSIXErrorDomain && error.code == Int(ETIMEDOUT)) {
            return Self.timeoutMessage
        }
        if error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError {
            return Self.cancelledSessionMessage
        }
        return fallback
    }

    private func deliverConnectedIfNeeded() {
        guard !isStopped, !didDeliverTerminalEvent, !didNotifyConnected else { return }
        didNotifyConnected = true
        let callback = onConnected
        pendingConnectedTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, !self.isStopped else { return }
            self.pendingConnectedTask = nil
            callback()
        }
    }

    private func deliverCompletion() {
        let callback = onCompleted
        scheduleTerminalDelivery {
            callback()
        }
    }

    private func deliverDisconnect(_ reason: String) {
        let callback = onDisconnected
        scheduleTerminalDelivery {
            callback(reason)
        }
    }

    private func scheduleTerminalDelivery(_ action: @escaping @MainActor () -> Void) {
        guard !isStopped, !didDeliverTerminalEvent else { return }
        didDeliverTerminalEvent = true
        removeAllObservers()
        pendingTerminalTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, !self.isStopped else { return }
            self.pendingTerminalTask = nil
            action()
        }
    }
}
