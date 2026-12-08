import Foundation
import ObjectiveC
import PadrawDiagnostics

nonisolated enum ContinuitySelectors {
    static let markupViewControllerClass = "MarkupViewController"
    static let akControllerClass = "AKController"
    static let akSidecarControllerClass = "AKSidecarController"
    static let sidecarServiceClass = "SidecarService"
    static let sidecarDeviceClass = "SidecarDevice"

    static let allServices = "allServices"
    static let allDevices = "allDevices"
    static let serviceIdentifier = "serviceIdentifier"
    static let devices = "devices"
    static let annotationServiceIdentifier = "com.apple.sidecar.annotation"
    static let sketchServiceIdentifier = "com.apple.sidecar.sketch"

    static let setWantsToolbarAndPadding = "setWantsToolbarAndPadding:"
    static let setDataWithArchivedModel = "setData:withArchivedModelData:"
    static let setImageWithArchivedModel = "setImage:withArchivedModelData:"
    static let flattenedData = "flattenedDataForCurrentRepresentation:"
    static let dataRepresentationWithError = "dataRepresentationWithError:"
    static let createArchivedModelData = "createArchivedModelData"
    static let annotationController = "annotationController"

    static let commitEditing = "commitEditing"
    static let sidecarController = "sidecarController"

    static let availableDevices = "availableDevices"
    static let connectedDevice = "connectedDevice"
    static let request = "request"
    static let shareWithDevice = "shareWithDevice:"
    static let done = "done"

    static let isFinished = "isFinished"
    static let isCancelled = "isCancelled"
    static let finishedKeyPath = "finished"
    static let cancelledKeyPath = "cancelled"
    static let error = "error"

    static let identifier = "identifier"
    static let name = "name"
    static let model = "model"
    static let deviceTypeIdentifier = "deviceTypeIdentifier"
    static let localizedDeviceType = "localizedDeviceType"

    static let requiredSidecarSelectors: [String] = [
        availableDevices,
        connectedDevice,
        request,
        shareWithDevice,
        done,
    ]
}

nonisolated enum ObjCRuntimeInvoker {
    static func responds(_ target: AnyObject, selector: String) -> Bool {
        class_getInstanceMethod(object_getClass(target), NSSelectorFromString(selector)) != nil
    }

    static func callVoid(_ target: AnyObject, selector: String) -> Bool {
        typealias Function = @convention(c) (AnyObject, Selector) -> Void
        let sel = NSSelectorFromString(selector)
        guard let method = class_getInstanceMethod(object_getClass(target), sel) else {
            PadrawLog.continuity.debug("Missing ObjC selector \(selector, privacy: .public) on \(String(describing: type(of: target)), privacy: .public)")
            return false
        }
        unsafeBitCast(method_getImplementation(method), to: Function.self)(target, sel)
        return true
    }

    static func callBoolSetter(_ target: AnyObject, selector: String, value: Bool) -> Bool {
        typealias Function = @convention(c) (AnyObject, Selector, ObjCBool) -> Void
        let sel = NSSelectorFromString(selector)
        guard let method = class_getInstanceMethod(object_getClass(target), sel) else { return false }
        unsafeBitCast(method_getImplementation(method), to: Function.self)(target, sel, ObjCBool(value))
        return true
    }

    static func callBoolGetter(_ target: AnyObject, selector: String) -> Bool? {
        typealias Function = @convention(c) (AnyObject, Selector) -> ObjCBool
        let sel = NSSelectorFromString(selector)
        guard let method = class_getInstanceMethod(object_getClass(target), sel) else { return nil }
        return unsafeBitCast(method_getImplementation(method), to: Function.self)(target, sel).boolValue
    }

    static func callObjectGetter(_ target: AnyObject, selector: String) -> AnyObject? {
        typealias Function = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
        let sel = NSSelectorFromString(selector)
        guard let method = class_getInstanceMethod(object_getClass(target), sel) else { return nil }
        return unsafeBitCast(method_getImplementation(method), to: Function.self)(target, sel)?.takeUnretainedValue()
    }

    static func callClassObjectGetter(_ cls: AnyClass, selector: String) -> AnyObject? {
        typealias Function = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let sel = NSSelectorFromString(selector)
        guard let method = class_getClassMethod(cls, sel) else { return nil }
        return unsafeBitCast(method_getImplementation(method), to: Function.self)(cls, sel)?.takeUnretainedValue()
    }

    static func callOneObjectVoid(_ target: AnyObject, selector: String, arg: AnyObject) -> Bool {
        typealias Function = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        let sel = NSSelectorFromString(selector)
        guard let method = class_getInstanceMethod(object_getClass(target), sel) else { return false }
        unsafeBitCast(method_getImplementation(method), to: Function.self)(target, sel, arg)
        return true
    }

    static func callTwoObjectVoid(
        _ target: AnyObject,
        selector: String,
        arg1: AnyObject?,
        arg2: AnyObject?
    ) -> Bool {
        typealias Function = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?) -> Void
        let sel = NSSelectorFromString(selector)
        guard let method = class_getInstanceMethod(object_getClass(target), sel) else { return false }
        unsafeBitCast(method_getImplementation(method), to: Function.self)(target, sel, arg1, arg2)
        return true
    }

    static func callOneObjectGetter(_ target: AnyObject, selector: String, arg: AnyObject?) -> AnyObject? {
        typealias Function = @convention(c) (AnyObject, Selector, AnyObject?) -> Unmanaged<AnyObject>?
        let sel = NSSelectorFromString(selector)
        guard let method = class_getInstanceMethod(object_getClass(target), sel) else { return nil }
        return unsafeBitCast(method_getImplementation(method), to: Function.self)(target, sel, arg)?.takeUnretainedValue()
    }

    static func callObjectWithError(_ target: AnyObject, selector: String) -> AnyObject? {
        typealias Function = @convention(c) (
            AnyObject,
            Selector,
            AutoreleasingUnsafeMutablePointer<NSError?>?
        ) -> Unmanaged<AnyObject>?
        let sel = NSSelectorFromString(selector)
        guard let method = class_getInstanceMethod(object_getClass(target), sel) else { return nil }
        var error: NSError?
        return unsafeBitCast(method_getImplementation(method), to: Function.self)(target, sel, &error)?
            .takeUnretainedValue()
    }
}
