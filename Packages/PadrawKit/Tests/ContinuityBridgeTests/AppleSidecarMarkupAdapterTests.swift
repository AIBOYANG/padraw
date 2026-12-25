import AppKit
@testable import ContinuityBridge
import CoreGraphics
import Foundation
import PadrawModels
import Testing

@Suite("AppleSidecarMarkupAdapter")
struct AppleSidecarMarkupAdapterTests {
    private static func makePNGData(width: Int = 32, height: Int = 24) throws -> Data {
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: width,
                pixelsHigh: height,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    @Test("Throws markupFrameworkUnavailable when MarkupViewController cannot be loaded")
    func throwsWhenMarkupFrameworkUnavailable() throws {
        let probe = RuntimeSymbolProbe.simulated(
            hasClass: { className in className != "MarkupViewController" },
            respondsToSelector: { _, _ in true }
        )
        let adapter = AppleSidecarMarkupAdapter(probe: probe)
        let png = try Self.makePNGData()

        #expect(throws: MarkupDriverError.markupFrameworkUnavailable("MarkupViewController class unavailable")) {
            _ = try adapter.beginSession(
                basePNG: png,
                archivedModel: nil,
                preferredDeviceID: nil,
                onEvent: { _ in }
            )
        }
    }

    @Test("Throws invalidBaseImage when basePNG cannot be decoded as an image")
    func throwsOnInvalidBasePNG() {
        let adapter = AppleSidecarMarkupAdapter(probe: .live())

        #expect(throws: MarkupDriverError.invalidBaseImage) {
            _ = try adapter.beginSession(
                basePNG: Data("not-a-png".utf8),
                archivedModel: nil,
                preferredDeviceID: nil,
                onEvent: { _ in }
            )
        }
    }

    @Test("Falls back to manual toolbar mode when Sidecar selectors are missing and still exports image")
    func fallsBackToManualToolbarAndExportsImage() throws {
        let probe = RuntimeSymbolProbe.simulated(
            hasClass: { _ in true },
            respondsToSelector: { className, selector in
                !(className == "AKSidecarController" && selector == "shareWithDevice:")
            }
        )
        let adapter = AppleSidecarMarkupAdapter(probe: probe)
        let png = try Self.makePNGData(width: 40, height: 30)

        let session = try adapter.beginSession(
            basePNG: png,
            archivedModel: nil,
            preferredDeviceID: nil,
            onEvent: { _ in }
        )

        guard case let .manualToolbarFallback(reason) = session.mode else {
            Issue.record("Expected manualToolbarFallback mode, got \(session.mode)")
            return
        }
        #expect(reason.contains("shareWithDevice:"))
        #expect(Self.countButtons(in: session.canvasView) > 0)

        let exported = try adapter.exportCurrentImage()
        #expect(exported.image.width == 40)
        #expect(exported.image.height == 30)

        #expect(throws: MarkupDriverError.sidecarUnavailable(reason)) {
            _ = try adapter.switchDevice(to: "any-device")
        }

        // Round-trip exported archivedModel into a resumed session ("补两笔").
        let resumed = try adapter.beginSession(
            basePNG: png,
            archivedModel: exported.archivedModel,
            preferredDeviceID: nil,
            onEvent: { _ in }
        )
        #expect(resumed.mode == .manualToolbarFallback(reason: reason))
        let resumedExport = try adapter.exportCurrentImage()
        #expect(resumedExport.image.width == 40)
        #expect(resumedExport.image.height == 30)

        adapter.endSession()
        adapter.endSession() // idempotent

        #expect(throws: MarkupDriverError.sessionNotActive) {
            _ = try adapter.exportCurrentImage()
        }
    }

    @Test("Throws sessionNotActive when exporting or switching before beginSession")
    func throwsSessionNotActiveBeforeBegin() {
        let adapter = AppleSidecarMarkupAdapter(probe: .live())

        #expect(throws: MarkupDriverError.sessionNotActive) {
            _ = try adapter.exportCurrentImage()
        }
        #expect(throws: MarkupDriverError.sessionNotActive) {
            _ = try adapter.switchDevice(to: "ipad-1")
        }
    }

    @Test("SidecarKVOBridge fires onConnected once and remote completion once when request finishes cleanly")
    func kvoBridgeFiresConnectedAndCompletionOnceOnFinishedRequest() async {
        final class FakeRequest: NSObject {
            @objc dynamic var finished: Bool = false
            @objc(isFinished) var isFinished: Bool { finished }
            @objc dynamic var cancelled: Bool = false
            @objc(isCancelled) var isCancelled: Bool { cancelled }
            @objc dynamic var error: NSError?
        }
        final class FakeSidecarController: NSObject {
            @objc dynamic var request: FakeRequest?
            @objc dynamic var connectedDevice: NSObject?
        }

        let controller = FakeSidecarController()
        var connectedCount = 0
        var completions = 0
        var disconnects: [String] = []
        let bridge = SidecarKVOBridge(
            sidecarController: controller,
            onConnected: { connectedCount += 1 },
            onCompleted: { completions += 1 },
            onDisconnected: { disconnects.append($0) }
        )

        let req = FakeRequest()
        controller.connectedDevice = NSObject()
        controller.connectedDevice = NSObject() // must not double-notify connected
        controller.request = req

        req.finished = true
        controller.connectedDevice = nil // subsequent teardown must NOT double-fire
        controller.request = nil
        await Task.yield()

        #expect(connectedCount == 1)
        #expect(completions == 1)
        #expect(disconnects.isEmpty)

        bridge.stopObserving()
    }

    @Test("SidecarKVOBridge treats cancel after active connection as completion (iPad Done) and pre-connect cancel as disconnect")
    func kvoBridgeDistinguishesActiveDoneFromPreConnectCancellation() async {
        final class FakeRequest: NSObject {
            @objc dynamic var finished: Bool = false
            @objc(isFinished) var isFinished: Bool { finished }
            @objc dynamic var cancelled: Bool = false
            @objc(isCancelled) var isCancelled: Bool { cancelled }
            @objc dynamic var error: NSError?
        }
        final class FakeSidecarController: NSObject {
            @objc dynamic var request: FakeRequest?
            @objc dynamic var connectedDevice: NSObject?
        }

        // Case 1: Active connected session -> tapping ✓ on iPad sets cancelled/finished -> completes cleanly
        let connectedController = FakeSidecarController()
        var completions = 0
        var disconnects: [String] = []
        let connectedBridge = SidecarKVOBridge(
            sidecarController: connectedController,
            onCompleted: { completions += 1 },
            onDisconnected: { disconnects.append($0) }
        )

        let activeReq = FakeRequest()
        connectedController.connectedDevice = NSObject()
        connectedController.request = activeReq
        activeReq.error = NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        activeReq.cancelled = true
        activeReq.finished = true
        await Task.yield()

        #expect(completions == 1)
        #expect(disconnects.isEmpty)
        connectedBridge.stopObserving()

        // Case 2: Cancelled before iPad ever connected -> reports localized cancellation disconnect
        let preConnectController = FakeSidecarController()
        var preConnectCompletions = 0
        var preConnectDisconnects: [String] = []
        let preConnectBridge = SidecarKVOBridge(
            sidecarController: preConnectController,
            onCompleted: { preConnectCompletions += 1 },
            onDisconnected: { preConnectDisconnects.append($0) }
        )

        let pendingReq = FakeRequest()
        preConnectController.request = pendingReq
        pendingReq.cancelled = true
        pendingReq.finished = true
        await Task.yield()

        #expect(preConnectCompletions == 0)
        #expect(preConnectDisconnects == [SidecarKVOBridge.cancelledSessionMessage])
        preConnectBridge.stopObserving()
    }

    @Test("SidecarKVOBridge suppresses events after stopObserving during endSession")
    func kvoBridgeSuppressesEventsAfterStopObserving() async {
        final class FakeRequest: NSObject {
            @objc dynamic var finished: Bool = false
            @objc(isFinished) var isFinished: Bool { finished }
            @objc dynamic var cancelled: Bool = false
            @objc(isCancelled) var isCancelled: Bool { cancelled }
            @objc dynamic var error: NSError?
        }
        final class FakeSidecarController: NSObject {
            @objc dynamic var request: FakeRequest?
            @objc dynamic var connectedDevice: NSObject?
        }

        let controller = FakeSidecarController()
        var completions = 0
        var disconnects: [String] = []
        let bridge = SidecarKVOBridge(
            sidecarController: controller,
            onCompleted: { completions += 1 },
            onDisconnected: { disconnects.append($0) }
        )

        let req = FakeRequest()
        controller.connectedDevice = NSObject()
        controller.request = req

        bridge.stopObserving()
        req.finished = true
        controller.connectedDevice = nil
        await Task.yield()

        #expect(completions == 0)
        #expect(disconnects.isEmpty)
    }

    @Test("SidecarKVOBridge cancels queued async delivery when stopObserving runs before the next turn")
    func kvoBridgeCancelsQueuedDeliveryOnStopObserving() async {
        final class FakeRequest: NSObject {
            @objc dynamic var finished: Bool = false
            @objc(isFinished) var isFinished: Bool { finished }
            @objc dynamic var cancelled: Bool = false
            @objc(isCancelled) var isCancelled: Bool { cancelled }
            @objc dynamic var error: NSError?
        }
        final class FakeSidecarController: NSObject {
            @objc dynamic var request: FakeRequest?
            @objc dynamic var connectedDevice: NSObject?
        }

        let controller = FakeSidecarController()
        var connectedCount = 0
        var completions = 0
        var disconnects: [String] = []
        let bridge = SidecarKVOBridge(
            sidecarController: controller,
            onConnected: { connectedCount += 1 },
            onCompleted: { completions += 1 },
            onDisconnected: { disconnects.append($0) }
        )

        let req = FakeRequest()
        controller.connectedDevice = NSObject()
        controller.request = req
        req.finished = true

        // Stop before yielding (simulates user clicking Done/Discard on Mac in the same turn).
        bridge.stopObserving()
        await Task.yield()

        #expect(connectedCount == 0)
        #expect(completions == 0)
        #expect(disconnects.isEmpty)
    }

    @Test("SidecarKVOBridge defers terminal callbacks past AKSidecarController._releaseRequest: to avoid re-entrant done crash")
    func kvoBridgeAvoidsReentrantDoneCrashDuringReleaseRequest() async {
        // Mirrors Apple's -[AKSidecarController _releaseRequest:] order:
        // 1. removeObserver for cancelled/finished
        // 2. [request cancel] (fires KVO synchronously while self.request is still non-nil!)
        // 3. self.request = nil
        // Calling controller.done() synchronously from inside step 2 would re-enter _releaseRequest:
        // and throw NSRangeException from duplicate removeObserver.
        final class ReentrantRequest: NSObject {
            @objc dynamic var finished: Bool = false
            @objc(isFinished) var isFinished: Bool { finished }
            @objc dynamic var cancelled: Bool = false
            @objc(isCancelled) var isCancelled: Bool { cancelled }
            @objc dynamic var error: NSError?

            func cancel() {
                cancelled = true
                finished = true
            }
        }

        final class ReentrantSidecarController: NSObject {
            private nonisolated(unsafe) static var internalKVOContext: UInt8 = 0
            @objc dynamic var request: ReentrantRequest?
            @objc dynamic var connectedDevice: NSObject?
            var releaseRequestCallCount = 0
            var doneCallCount = 0

            func attach(_ req: ReentrantRequest) {
                req.addObserver(self, forKeyPath: "cancelled", options: [.new], context: &Self.internalKVOContext)
                req.addObserver(self, forKeyPath: "finished", options: [.new], context: &Self.internalKVOContext)
                request = req
            }

            func releaseRequest() {
                guard let req = request else { return }
                releaseRequestCallCount += 1
                // Step 1: Remove observers BEFORE cancel (exact AnnotationKit order).
                // A re-entrant second call while request != nil will throw NSRangeException here!
                req.removeObserver(self, forKeyPath: "cancelled", context: &Self.internalKVOContext)
                req.removeObserver(self, forKeyPath: "finished", context: &Self.internalKVOContext)
                // Step 2: Synchronously fire KVO while self.request is STILL non-nil.
                req.cancel()
                // Step 3: Clear self.request only after cancel returns.
                request = nil
            }

            func done() {
                doneCallCount += 1
                if request != nil {
                    releaseRequest()
                }
            }

            override nonisolated func observeValue(
                forKeyPath keyPath: String?,
                of object: Any?,
                change: [NSKeyValueChangeKey: Any]?,
                context: UnsafeMutableRawPointer?
            ) {
                guard context == &Self.internalKVOContext else {
                    super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
                    return
                }
            }
        }

        let controller = ReentrantSidecarController()
        let req = ReentrantRequest()
        controller.connectedDevice = NSObject()
        controller.attach(req)

        var completions = 0
        var deliveredSynchronously = false
        let bridge = SidecarKVOBridge(
            sidecarController: controller,
            alreadyConnected: true,
            onCompleted: {
                completions += 1
                controller.done()
            },
            onDisconnected: { _ in
                controller.done()
            }
        )

        controller.releaseRequest()
        deliveredSynchronously = (completions > 0)
        #expect(!deliveredSynchronously)

        await Task.yield()

        #expect(completions == 1)
        #expect(controller.releaseRequestCallCount == 1)
        #expect(controller.doneCallCount == 1)
        bridge.stopObserving()
    }

    @Test("SidecarKVOBridge maps timeout and unknown errors to localized Chinese disconnect messages")
    func kvoBridgeReportsLocalizedDisconnectMessageWhenConnectedDeviceDropsWithError() async {
        final class FakeRequest: NSObject {
            @objc dynamic var finished: Bool = false
            @objc(isFinished) var isFinished: Bool { finished }
            @objc dynamic var cancelled: Bool = false
            @objc(isCancelled) var isCancelled: Bool { cancelled }
            @objc dynamic var error: NSError?
        }
        final class FakeSidecarController: NSObject {
            @objc dynamic var request: FakeRequest?
            @objc dynamic var connectedDevice: NSObject?
        }

        let controller = FakeSidecarController()
        var disconnects: [String] = []
        let bridge = SidecarKVOBridge(
            sidecarController: controller,
            onCompleted: {},
            onDisconnected: { disconnects.append($0) }
        )

        let req = FakeRequest()
        controller.connectedDevice = NSObject()
        controller.request = req

        req.error = NSError(
            domain: NSURLErrorDomain,
            code: NSURLErrorTimedOut,
            userInfo: [NSLocalizedDescriptionKey: "The request timed out."]
        )
        controller.connectedDevice = nil
        await Task.yield()

        #expect(disconnects == [SidecarKVOBridge.timeoutMessage])
        bridge.stopObserving()
    }

    @Test("SidecarKVOBridge fires disconnect (never completion) on unexpected drop with isFinished == false and error == nil")
    func kvoBridgeFiresDisconnectOnUnexpectedDropWithoutFinishOrError() async {
        final class FakeRequest: NSObject {
            @objc dynamic var finished: Bool = false
            @objc(isFinished) var isFinished: Bool { finished }
            @objc dynamic var cancelled: Bool = false
            @objc(isCancelled) var isCancelled: Bool { cancelled }
            @objc dynamic var error: NSError?
        }
        final class FakeSidecarController: NSObject {
            @objc dynamic var request: FakeRequest?
            @objc dynamic var connectedDevice: NSObject?
        }

        let controller = FakeSidecarController()
        var completions = 0
        var disconnects: [String] = []
        let bridge = SidecarKVOBridge(
            sidecarController: controller,
            onCompleted: { completions += 1 },
            onDisconnected: { disconnects.append($0) }
        )

        let req = FakeRequest()
        controller.connectedDevice = NSObject()
        controller.request = req

        controller.connectedDevice = nil
        await Task.yield()

        #expect(completions == 0)
        #expect(disconnects == [SidecarKVOBridge.unexpectedDisconnectMessage])

        bridge.stopObserving()
    }

    @Test("MarkupDriverError provides Chinese localized descriptions")
    func markupDriverErrorProvidesChineseDescriptions() {
        #expect(MarkupDriverError.sessionNotActive.localizedDescription == "当前没有进行中的绘画回合")
        #expect(MarkupDriverError.invalidBaseImage.localizedDescription == "底图数据无效，无法开始绘制")
        #expect(MarkupDriverError.sidecarUnavailable("AKSidecarController missing").localizedDescription == "暂无法自动投送到目标设备")
        #expect(MarkupDriverError.exportFailed("导出异常").localizedDescription == "导出异常")
    }

    @Test("availableDevices discovers idle Sidecar devices before any markup session starts")
    func availableDevicesDiscoversIdleDevicesBeforeSession() {
        let expected = [
            TargetDevice(id: "ipad-idle-1", name: "iPad Pro", isIPad: true),
            TargetDevice(id: "iphone-idle-1", name: "iPhone", isIPad: false),
        ]
        let probe = RuntimeSymbolProbe(
            capabilities: ContinuityCapabilities(
                markupAvailable: true,
                sidecarAutomationAvailable: true,
                markupUnavailableReason: nil,
                sidecarFallbackReason: nil
            ),
            idleDevicesLoader: { expected }
        )
        let adapter = AppleSidecarMarkupAdapter(probe: probe)
        #expect(adapter.availableDevices() == expected)
    }

    private static func countButtons(in view: NSView) -> Int {
        let own = (view is NSButton) ? 1 : 0
        return own + view.subviews.reduce(0) { $0 + countButtons(in: $1) }
    }
}
