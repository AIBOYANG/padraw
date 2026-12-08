import AppKit
import ContinuityBridge
import CoreGraphics
import Foundation
import PadrawModels
import PadrawTestSupport
import Testing

@Suite("SimulatedMarkupAdapter")
struct SimulatedMarkupAdapterTests {
    private static func makeTestImage(width: Int = 8, height: Int = 8) -> CGImage {
        TestImageFixtures.makeSolidImage(width: width, height: height)
    }

    @Test("Selects preferred online device, or first iPad when preferred is absent")
    func selectsPreferredOrFirstIPadDevice() throws {
        let iphone = TargetDevice(id: "iphone-1", name: "iPhone", isIPad: false)
        let ipad = TargetDevice(id: "ipad-1", name: "iPad Pro", isIPad: true)
        let adapter = SimulatedMarkupAdapter(devices: [iphone, ipad])

        let basePNG = Data([0x89, 0x50, 0x4E, 0x47])
        let archivedModel = Data([0x01, 0x02])

        let first = try adapter.beginSession(
            basePNG: basePNG,
            archivedModel: archivedModel,
            preferredDeviceID: nil,
            onEvent: { _ in }
        )
        #expect(first.mode == .automated(activeDevice: ipad))
        #expect(adapter.beginCalls.count == 1)
        #expect(adapter.beginCalls[0].basePNG == basePNG)
        #expect(adapter.beginCalls[0].archivedModel == archivedModel)
        #expect(adapter.beginCalls[0].preferredDeviceID == nil)

        let second = try adapter.beginSession(
            basePNG: basePNG,
            archivedModel: nil,
            preferredDeviceID: iphone.id,
            onEvent: { _ in }
        )
        #expect(second.mode == .automated(activeDevice: iphone))
        #expect(adapter.availableDevices() == [iphone, ipad])
    }

    @Test("Supports switching to an online device and rejects unknown device IDs")
    func switchesDeviceAndValidatesAvailability() throws {
        let ipadA = TargetDevice(id: "ipad-a", name: "iPad Pro", isIPad: true)
        let ipadB = TargetDevice(id: "ipad-b", name: "iPad mini", isIPad: true)
        let adapter = SimulatedMarkupAdapter(devices: [ipadA, ipadB])

        #expect(throws: MarkupDriverError.sessionNotActive) {
            try adapter.switchDevice(to: ipadB.id)
        }

        _ = try adapter.beginSession(
            basePNG: Data([1, 2, 3]),
            archivedModel: nil,
            preferredDeviceID: ipadA.id,
            onEvent: { _ in }
        )

        try adapter.switchDevice(to: ipadB.id)
        #expect(adapter.switchDeviceCalls == [ipadB.id])
        #expect(adapter.activeDevice == ipadB)

        #expect(throws: MarkupDriverError.deviceNotFound("unknown-id")) {
            try adapter.switchDevice(to: "unknown-id")
        }
    }

    @Test("Exports configured image and archived model during an active session")
    func exportsCurrentImageDuringSession() throws {
        let image = Self.makeTestImage(width: 12, height: 10)
        let model = Data("vector-strokes".utf8)
        let adapter = SimulatedMarkupAdapter(
            exportedImage: image,
            exportedArchivedModel: model
        )

        #expect(throws: MarkupDriverError.sessionNotActive) {
            _ = try adapter.exportCurrentImage()
        }

        _ = try adapter.beginSession(
            basePNG: Data([1]),
            archivedModel: nil,
            preferredDeviceID: nil,
            onEvent: { _ in }
        )

        let exported = try adapter.exportCurrentImage()
        #expect(exported.image.width == 12)
        #expect(exported.image.height == 10)
        #expect(exported.archivedModel == model)
    }

    @Test("Delivers remote completion and disconnect events until endSession stops delivery")
    func deliversRemoteEventsAndStopsAfterEndSession() throws {
        let ipad = TargetDevice(id: "ipad-1", name: "iPad Air", isIPad: true)
        let adapter = SimulatedMarkupAdapter(devices: [ipad])
        var connectedCount = 0
        var completedWidths: [Int] = []
        var completedModels: [Data?] = []
        var disconnectReasons: [String] = []

        _ = try adapter.beginSession(
            basePNG: Data([1]),
            archivedModel: nil,
            preferredDeviceID: nil,
            onEvent: { event in
                switch event {
                case .deviceConnected:
                    connectedCount += 1
                case let .remoteCompleted(image, archivedModel):
                    completedWidths.append(image.width)
                    completedModels.append(archivedModel)
                case let .deviceDisconnected(reason):
                    disconnectReasons.append(reason)
                }
            }
        )

        let finishedImage = Self.makeTestImage(width: 24, height: 16)
        let model = Data([9, 8, 7])
        adapter.simulateDeviceConnected()
        adapter.simulateRemoteCompleted(image: finishedImage, archivedModel: model)
        adapter.simulateDisconnect(reason: "iPad locked")

        #expect(connectedCount == 1)
        #expect(completedWidths == [24])
        #expect(completedModels == [model])
        #expect(disconnectReasons == ["iPad locked"])

        adapter.endSession()
        #expect(adapter.endSessionCount == 1)

        adapter.simulateDeviceConnected()
        adapter.simulateRemoteCompleted(image: finishedImage, archivedModel: nil)
        adapter.simulateDisconnect(reason: "ignored")
        #expect(connectedCount == 1)
        #expect(completedWidths == [24])
        #expect(disconnectReasons == ["iPad locked"])
    }

    @Test("Honors explicit manual toolbar fallback connection mode")
    func honorsConfiguredFallbackMode() throws {
        let fallback = MarkupConnectionMode.manualToolbarFallback(reason: "Sidecar disabled")
        let adapter = SimulatedMarkupAdapter(connectionMode: fallback)

        let result = try adapter.beginSession(
            basePNG: Data([1]),
            archivedModel: nil,
            preferredDeviceID: nil,
            onEvent: { _ in }
        )

        #expect(result.mode == fallback)
        #expect(throws: MarkupDriverError.sidecarUnavailable("Sidecar disabled")) {
            try adapter.switchDevice(to: "any")
        }
    }
}
