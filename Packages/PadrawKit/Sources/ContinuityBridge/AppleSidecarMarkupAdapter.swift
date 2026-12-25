import AppKit
import CoreGraphics
import Foundation
import ImageIO
import PadrawDiagnostics
import PadrawModels

@MainActor
public final class AppleSidecarMarkupAdapter: MarkupDriver {
    private let probe: RuntimeSymbolProbe
    private var markupViewController: NSViewController?
    private var sidecarController: NSObject?
    private var activeMode: MarkupConnectionMode?
    private var eventHandler: (@MainActor (MarkupSessionEvent) -> Void)?
    private var kvoBridge: SidecarKVOBridge?

    public convenience init() { self.init(probe: .live()) }

    init(probe: RuntimeSymbolProbe) { self.probe = probe }

    isolated deinit {
        kvoBridge?.stopObserving()
        kvoBridge = nil
    }

    public func availableDevices() -> [TargetDevice] {
        if let sidecarController {
            return mappedDevices(from: sidecarController).map(\.0)
        }
        return probe.discoverIdleDevices()
    }

    public func beginSession(
        basePNG: Data,
        archivedModel: Data?,
        preferredDeviceID: TargetDevice.ID?,
        onEvent: @escaping @MainActor (MarkupSessionEvent) -> Void
    ) throws -> (canvasView: NSView, mode: MarkupConnectionMode) {
        endSession()
        guard Self.decodeCGImage(from: basePNG) != nil else { throw MarkupDriverError.invalidBaseImage }
        if let reason = probe.capabilities.markupUnavailableReason {
            throw MarkupDriverError.markupFrameworkUnavailable(reason)
        }

        let automatedRequested = probe.capabilities.sidecarAutomationAvailable
        var (controller, canvasView) = try makeConfiguredController(wantsToolbar: !automatedRequested, basePNG: basePNG, archivedModel: archivedModel)
        markupViewController = controller
        eventHandler = onEvent

        if let fallbackReason = probe.capabilities.sidecarFallbackReason {
            PadrawLog.continuity.warning("Sidecar automation unavailable, using manual toolbar fallback: \(fallbackReason, privacy: .public)")
            if let sidecar = resolveSidecarController(from: controller) {
                sidecarController = sidecar
                attachKVOBridgeIfObservable(to: sidecar)
            }
            let mode = MarkupConnectionMode.manualToolbarFallback(reason: fallbackReason)
            activeMode = mode
            return (canvasView: canvasView, mode: mode)
        }

        guard let sidecar = resolveSidecarController(from: controller) else {
            // Re-instantiate with wantsToolbarAndPadding set BEFORE loading view so toolbar buttons populate.
            (controller, canvasView) = try makeConfiguredController(wantsToolbar: true, basePNG: basePNG, archivedModel: archivedModel)
            markupViewController = controller
            let reason = "\(ContinuitySelectors.akSidecarControllerClass) instance unavailable at runtime"
            PadrawLog.continuity.warning("Falling back to manual toolbar: \(reason, privacy: .public)")
            let mode = MarkupConnectionMode.manualToolbarFallback(reason: reason)
            activeMode = mode
            return (canvasView: canvasView, mode: mode)
        }

        sidecarController = sidecar
        let pairs = mappedDevices(from: sidecar)
        let chosen = TargetDevice.selectPreferred(from: pairs.map(\.0), preferredID: preferredDeviceID)

        if let chosen, let rawTarget = pairs.first(where: { $0.0.id == chosen.id })?.1 {
            PadrawLog.continuity.info("Sharing markup session with device id=\(chosen.id, privacy: .public) isIPad=\(chosen.isIPad, privacy: .public)")
            _ = ObjCRuntimeInvoker.callOneObjectVoid(sidecar, selector: ContinuitySelectors.shareWithDevice, arg: rawTarget)
        } else {
            PadrawLog.continuity.info("No Sidecar device available at session start (discovered=\(pairs.count, privacy: .public))")
        }
        let isConnected = chosen != nil && isSidecarConnected(on: sidecar)
        attachKVOBridgeIfObservable(to: sidecar, alreadyConnected: isConnected)

        let mode = MarkupConnectionMode.automated(activeDevice: chosen, isConnected: isConnected)
        activeMode = mode
        return (canvasView: canvasView, mode: mode)
    }

    @discardableResult
    public func switchDevice(to deviceID: TargetDevice.ID) throws -> MarkupConnectionMode {
        guard markupViewController != nil else { throw MarkupDriverError.sessionNotActive }
        if case let .manualToolbarFallback(reason) = activeMode {
            throw MarkupDriverError.sidecarUnavailable(reason)
        }
        guard let sidecarController else {
            throw MarkupDriverError.sidecarUnavailable("\(ContinuitySelectors.akSidecarControllerClass) unavailable")
        }
        guard let (targetDevice, rawTarget) = mappedDevices(from: sidecarController).first(where: { $0.0.id == deviceID }) else {
            throw MarkupDriverError.deviceNotFound(deviceID)
        }

        kvoBridge?.stopObserving()
        kvoBridge = nil

        if ObjCRuntimeInvoker.callObjectGetter(sidecarController, selector: ContinuitySelectors.connectedDevice) != nil
            || ObjCRuntimeInvoker.callObjectGetter(sidecarController, selector: ContinuitySelectors.request) != nil
        {
            _ = ObjCRuntimeInvoker.callVoid(sidecarController, selector: ContinuitySelectors.done)
        }

        _ = ObjCRuntimeInvoker.callOneObjectVoid(sidecarController, selector: ContinuitySelectors.shareWithDevice, arg: rawTarget)
        let isConnected = isSidecarConnected(on: sidecarController)
        attachKVOBridgeIfObservable(to: sidecarController, alreadyConnected: isConnected)
        let mode = MarkupConnectionMode.automated(activeDevice: targetDevice, isConnected: isConnected)
        activeMode = mode
        return mode
    }

    public func exportCurrentImage() throws -> (image: CGImage, archivedModel: Data?) {
        guard let controller = markupViewController else { throw MarkupDriverError.sessionNotActive }
        if let annotationController = ObjCRuntimeInvoker.callObjectGetter(controller, selector: ContinuitySelectors.annotationController) {
            _ = ObjCRuntimeInvoker.callVoid(annotationController, selector: ContinuitySelectors.commitEditing)
        }

        let exportedData =
            (ObjCRuntimeInvoker.callOneObjectGetter(controller, selector: ContinuitySelectors.flattenedData, arg: nil) as? Data)
            ?? (ObjCRuntimeInvoker.callObjectWithError(controller, selector: ContinuitySelectors.dataRepresentationWithError) as? Data)

        guard let exportedData, let image = Self.decodeCGImage(from: exportedData) else {
            throw MarkupDriverError.exportFailed("Unable to export flattened image from \(ContinuitySelectors.markupViewControllerClass)")
        }
        let archivedModel = ObjCRuntimeInvoker.callObjectGetter(controller, selector: ContinuitySelectors.createArchivedModelData) as? Data
        return (image: image, archivedModel: archivedModel)
    }

    public func endSession() {
        eventHandler = nil
        kvoBridge?.stopObserving()
        kvoBridge = nil
        if let sidecarController {
            _ = ObjCRuntimeInvoker.callVoid(sidecarController, selector: ContinuitySelectors.done)
        }
        sidecarController = nil
        markupViewController = nil
        activeMode = nil
    }

    private func makeConfiguredController(
        wantsToolbar: Bool,
        basePNG: Data,
        archivedModel: Data?
    ) throws -> (controller: NSViewController, canvasView: NSView) {
        guard let controller = probe.instantiateMarkupViewController() else {
            throw MarkupDriverError.markupFrameworkUnavailable("Failed to instantiate \(ContinuitySelectors.markupViewControllerClass)")
        }
        _ = ObjCRuntimeInvoker.callBoolSetter(controller, selector: ContinuitySelectors.setWantsToolbarAndPadding, value: wantsToolbar)
        let canvasView = controller.view
        guard loadBaseContent(basePNG: basePNG, archivedModel: archivedModel, onto: controller) else {
            throw MarkupDriverError.markupFrameworkUnavailable("Failed to load base image into \(ContinuitySelectors.markupViewControllerClass)")
        }
        return (controller, canvasView)
    }

    private func isSidecarConnected(on sidecar: NSObject) -> Bool {
        ObjCRuntimeInvoker.responds(sidecar, selector: ContinuitySelectors.connectedDevice)
            && ObjCRuntimeInvoker.callObjectGetter(sidecar, selector: ContinuitySelectors.connectedDevice) != nil
    }

    private func attachKVOBridgeIfObservable(to sidecar: NSObject, alreadyConnected: Bool = false) {
        guard ObjCRuntimeInvoker.responds(sidecar, selector: ContinuitySelectors.request)
            || ObjCRuntimeInvoker.responds(sidecar, selector: ContinuitySelectors.connectedDevice)
        else { return }
        kvoBridge = SidecarKVOBridge(
            sidecarController: sidecar,
            alreadyConnected: alreadyConnected,
            onConnected: { [weak self] in self?.eventHandler?(.deviceConnected) },
            onCompleted: { [weak self] in self?.handleRemoteCompleted() },
            onDisconnected: { [weak self] reason in self?.eventHandler?(.deviceDisconnected(reason)) }
        )
    }

    private func handleRemoteCompleted() {
        guard let handler = eventHandler else { return }
        do {
            let exported = try exportCurrentImage()
            handler(.remoteCompleted(exported.image, archivedModel: exported.archivedModel))
        } catch {
            handler(.deviceDisconnected("Failed to export completed markup: \(error)"))
        }
    }

    private func loadBaseContent(basePNG: Data, archivedModel: Data?, onto controller: NSViewController) -> Bool {
        if ObjCRuntimeInvoker.callTwoObjectVoid(controller, selector: ContinuitySelectors.setDataWithArchivedModel, arg1: basePNG as NSData, arg2: archivedModel as NSData?) {
            return true
        }
        guard let nsImage = NSImage(data: basePNG) else { return false }
        return ObjCRuntimeInvoker.callTwoObjectVoid(controller, selector: ContinuitySelectors.setImageWithArchivedModel, arg1: nsImage, arg2: archivedModel as NSData?)
    }

    private func resolveSidecarController(from controller: NSViewController) -> NSObject? {
        guard let annotationController = ObjCRuntimeInvoker.callObjectGetter(controller, selector: ContinuitySelectors.annotationController) else {
            return nil
        }
        return ObjCRuntimeInvoker.callObjectGetter(annotationController, selector: ContinuitySelectors.sidecarController) as? NSObject
    }

    private func mappedDevices(from sidecarController: NSObject) -> [(TargetDevice, NSObject)] {
        let rawList = (ObjCRuntimeInvoker.callObjectGetter(sidecarController, selector: ContinuitySelectors.availableDevices) as? [NSObject]) ?? []
        return rawList.compactMap { raw in
            guard let descriptor = RuntimeSymbolProbe.deviceDescriptor(from: raw) else { return nil }
            return (descriptor.toTargetDevice(), raw)
        }
    }

    private static func decodeCGImage(from data: Data) -> CGImage? {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
