import AppKit
import Darwin
import Foundation
import ObjectiveC
import PadrawModels

nonisolated struct ContinuityCapabilities: Equatable, Sendable {
    let markupAvailable: Bool
    let sidecarAutomationAvailable: Bool
    let markupUnavailableReason: String?
    let sidecarFallbackReason: String?

    init(
        markupAvailable: Bool,
        sidecarAutomationAvailable: Bool,
        markupUnavailableReason: String?,
        sidecarFallbackReason: String?
    ) {
        self.markupAvailable = markupAvailable
        self.sidecarAutomationAvailable = sidecarAutomationAvailable
        self.markupUnavailableReason = markupUnavailableReason
        self.sidecarFallbackReason = sidecarFallbackReason
    }
}

nonisolated struct SidecarDeviceDescriptor: Equatable, Sendable {
    let id: String
    let name: String
    let model: String?
    let deviceTypeIdentifier: String?
    let localizedDeviceType: String?

    init(
        id: String,
        name: String,
        model: String? = nil,
        deviceTypeIdentifier: String? = nil,
        localizedDeviceType: String? = nil
    ) {
        self.id = id
        self.name = name
        self.model = model
        self.deviceTypeIdentifier = deviceTypeIdentifier
        self.localizedDeviceType = localizedDeviceType
    }

    var isIPad: Bool {
        for metadata in [deviceTypeIdentifier, model, localizedDeviceType] {
            if let classification = Self.classifyDeviceString(metadata) {
                return classification
            }
        }
        return Self.classifyDeviceString(name) ?? false
    }

    func toTargetDevice() -> TargetDevice {
        TargetDevice(id: id, name: name, isIPad: isIPad)
    }

    private static func classifyDeviceString(_ value: String?) -> Bool? {
        guard let normalized = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty
        else { return nil }
        if normalized.contains("ipad") { return true }
        if normalized.contains("iphone") || normalized.contains("ipod") { return false }
        return nil
    }
}

nonisolated struct RuntimeSymbolProbe: Sendable {
    private static let privateFrameworkPaths: [String] = [
        "/System/Library/PrivateFrameworks/MarkupUI.framework/MarkupUI",
        "/System/Library/PrivateFrameworks/AnnotationKit.framework/AnnotationKit",
        "/System/Library/PrivateFrameworks/SidecarUI.framework/SidecarUI",
        "/System/Library/PrivateFrameworks/SidecarCore.framework/SidecarCore",
    ]

    let capabilities: ContinuityCapabilities
    private let idleDevicesLoader: @Sendable () -> [TargetDevice]

    init(
        capabilities: ContinuityCapabilities,
        idleDevicesLoader: @escaping @Sendable () -> [TargetDevice] = { [] }
    ) {
        self.capabilities = capabilities
        self.idleDevicesLoader = idleDevicesLoader
    }

    static func loadPrivateFrameworks() {
        for path in privateFrameworkPaths {
            _ = dlopen(path, RTLD_NOW)
        }
    }

    static func live() -> RuntimeSymbolProbe {
        loadPrivateFrameworks()
        let base = simulated(
            hasClass: { NSClassFromString($0) != nil },
            respondsToSelector: { className, selectorName in
                guard let cls = NSClassFromString(className) else { return false }
                return class_getInstanceMethod(cls, NSSelectorFromString(selectorName)) != nil
            }
        )
        return RuntimeSymbolProbe(
            capabilities: base.capabilities,
            idleDevicesLoader: { Self.queryLiveIdleSidecarDevices() }
        )
    }

    func discoverIdleDevices() -> [TargetDevice] {
        idleDevicesLoader()
    }

    private static func queryLiveIdleSidecarDevices() -> [TargetDevice] {
        loadPrivateFrameworks()
        var rawDevices: [NSObject] = []

        if let serviceClass = NSClassFromString(ContinuitySelectors.sidecarServiceClass),
           let services = ObjCRuntimeInvoker.callClassObjectGetter(serviceClass, selector: ContinuitySelectors.allServices) as? [NSObject]
        {
            let preferredIDs = [
                ContinuitySelectors.annotationServiceIdentifier,
                ContinuitySelectors.sketchServiceIdentifier,
            ]
            for preferredID in preferredIDs {
                for service in services {
                    let identifier = ObjCRuntimeInvoker.callObjectGetter(service, selector: ContinuitySelectors.serviceIdentifier) as? String
                    guard identifier == preferredID else { continue }
                    if let devices = ObjCRuntimeInvoker.callObjectGetter(service, selector: ContinuitySelectors.devices) as? [NSObject],
                       !devices.isEmpty
                    {
                        rawDevices = devices
                        break
                    }
                }
                if !rawDevices.isEmpty { break }
            }
        }

        if rawDevices.isEmpty,
           let deviceClass = NSClassFromString(ContinuitySelectors.sidecarDeviceClass),
           let allDevices = ObjCRuntimeInvoker.callClassObjectGetter(deviceClass, selector: ContinuitySelectors.allDevices) as? [NSObject]
        {
            rawDevices = allDevices
        }

        var seenIDs = Set<String>()
        var result: [TargetDevice] = []
        for raw in rawDevices {
            guard let descriptor = deviceDescriptor(from: raw) else { continue }
            if seenIDs.insert(descriptor.id).inserted {
                result.append(descriptor.toTargetDevice())
            }
        }
        return result
    }

    static func simulated(
        hasClass: (String) -> Bool,
        respondsToSelector: (String, String) -> Bool
    ) -> RuntimeSymbolProbe {
        let markupUnavailable = evaluateMarkupUnavailability(
            hasClass: hasClass,
            respondsToSelector: respondsToSelector
        )
        let sidecarFallback = evaluateSidecarFallback(
            hasClass: hasClass,
            respondsToSelector: respondsToSelector
        )
        return RuntimeSymbolProbe(
            capabilities: ContinuityCapabilities(
                markupAvailable: markupUnavailable == nil,
                sidecarAutomationAvailable: markupUnavailable == nil && sidecarFallback == nil,
                markupUnavailableReason: markupUnavailable,
                sidecarFallbackReason: sidecarFallback
            )
        )
    }

    private static func evaluateMarkupUnavailability(
        hasClass: (String) -> Bool,
        respondsToSelector: (String, String) -> Bool
    ) -> String? {
        let mvcClass = ContinuitySelectors.markupViewControllerClass
        guard hasClass(mvcClass) else {
            return "\(mvcClass) class unavailable"
        }
        let canLoad = respondsToSelector(mvcClass, ContinuitySelectors.setDataWithArchivedModel)
            || respondsToSelector(mvcClass, ContinuitySelectors.setImageWithArchivedModel)
        guard canLoad else { return "\(mvcClass) lacks image/data loading selectors" }
        let canExport = respondsToSelector(mvcClass, ContinuitySelectors.flattenedData)
            || respondsToSelector(mvcClass, ContinuitySelectors.dataRepresentationWithError)
        guard canExport else { return "\(mvcClass) lacks image export selectors" }
        return nil
    }

    private static func evaluateSidecarFallback(
        hasClass: (String) -> Bool,
        respondsToSelector: (String, String) -> Bool
    ) -> String? {
        let mvcClass = ContinuitySelectors.markupViewControllerClass
        let akClass = ContinuitySelectors.akControllerClass
        let sidecarClass = ContinuitySelectors.akSidecarControllerClass

        guard respondsToSelector(mvcClass, ContinuitySelectors.annotationController) else {
            return "\(mvcClass).\(ContinuitySelectors.annotationController) unavailable"
        }
        guard hasClass(akClass),
              respondsToSelector(akClass, ContinuitySelectors.sidecarController)
        else { return "\(akClass).\(ContinuitySelectors.sidecarController) unavailable" }
        guard hasClass(sidecarClass) else {
            return "\(sidecarClass) class unavailable"
        }
        let missing = ContinuitySelectors.requiredSidecarSelectors.filter {
            !respondsToSelector(sidecarClass, $0)
        }
        if !missing.isEmpty {
            return "\(sidecarClass) missing selectors: \(missing.joined(separator: ", "))"
        }
        return nil
    }

    @MainActor
    func instantiateMarkupViewController() -> NSViewController? {
        guard capabilities.markupAvailable else { return nil }
        Self.loadPrivateFrameworks()
        guard let mvcClass = NSClassFromString(ContinuitySelectors.markupViewControllerClass) as? NSViewController.Type else {
            return nil
        }
        return mvcClass.init()
    }

    static func deviceDescriptor(from rawDevice: AnyObject) -> SidecarDeviceDescriptor? {
        guard let uuid = ObjCRuntimeInvoker.callObjectGetter(rawDevice, selector: ContinuitySelectors.identifier) as? UUID else {
            return nil
        }
        let name = (ObjCRuntimeInvoker.callObjectGetter(rawDevice, selector: ContinuitySelectors.name) as? String) ?? "Apple Device"
        let model = ObjCRuntimeInvoker.callObjectGetter(rawDevice, selector: ContinuitySelectors.model) as? String
        let typeID = ObjCRuntimeInvoker.callObjectGetter(rawDevice, selector: ContinuitySelectors.deviceTypeIdentifier) as? String
        let localizedType = ObjCRuntimeInvoker.callObjectGetter(rawDevice, selector: ContinuitySelectors.localizedDeviceType) as? String
        return SidecarDeviceDescriptor(
            id: uuid.uuidString,
            name: name,
            model: model,
            deviceTypeIdentifier: typeID,
            localizedDeviceType: localizedType
        )
    }
}
