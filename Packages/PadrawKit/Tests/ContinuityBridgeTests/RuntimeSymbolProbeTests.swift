@testable import ContinuityBridge
import Foundation
import PadrawModels
import Testing

@Suite("RuntimeSymbolProbe")
struct RuntimeSymbolProbeTests {
    @Test("Classifies iPad devices from deviceTypeIdentifier, model, localizedDeviceType, and name")
    func classifiesSidecarDevicesAsIPadOrNonIPad() {
        let ipadByTypeID = SidecarDeviceDescriptor(
            id: "1",
            name: "Studio Tablet",
            model: nil,
            deviceTypeIdentifier: "com.apple.ipad-pro-12point9-5th-1",
            localizedDeviceType: nil
        )
        #expect(ipadByTypeID.isIPad)
        #expect(ipadByTypeID.toTargetDevice() == TargetDevice(id: "1", name: "Studio Tablet", isIPad: true))

        let ipadByModel = SidecarDeviceDescriptor(
            id: "2",
            name: "Drawing Board",
            model: "iPad14,3",
            deviceTypeIdentifier: nil,
            localizedDeviceType: nil
        )
        #expect(ipadByModel.isIPad)

        let ipadByLocalizedType = SidecarDeviceDescriptor(
            id: "3",
            name: "Sketchpad",
            model: nil,
            deviceTypeIdentifier: nil,
            localizedDeviceType: "iPad"
        )
        #expect(ipadByLocalizedType.isIPad)

        let ipadByNameFallback = SidecarDeviceDescriptor(
            id: "4",
            name: "Alex's iPad mini",
            model: nil,
            deviceTypeIdentifier: nil,
            localizedDeviceType: nil
        )
        #expect(ipadByNameFallback.isIPad)

        let iphoneWithMisleadingName = SidecarDeviceDescriptor(
            id: "5",
            name: "iPad Backup Phone",
            model: "iPhone17,3",
            deviceTypeIdentifier: "com.apple.iphone-16-1",
            localizedDeviceType: "iPhone"
        )
        #expect(!iphoneWithMisleadingName.isIPad)
    }

    @Test("Reports automated capability when all MarkupUI and AKSidecarController selectors exist")
    func reportsAutomatedWhenAllRequiredSymbolsExist() {
        let probe = RuntimeSymbolProbe.simulated(
            hasClass: { _ in true },
            respondsToSelector: { _, _ in true }
        )

        #expect(probe.capabilities.markupAvailable)
        #expect(probe.capabilities.sidecarAutomationAvailable)
        #expect(probe.capabilities.markupUnavailableReason == nil)
        #expect(probe.capabilities.sidecarFallbackReason == nil)
    }

    @Test("Falls back to manual toolbar reason when a private Sidecar selector is missing")
    func reportsManualToolbarFallbackWhenSidecarSelectorMissing() throws {
        let probe = RuntimeSymbolProbe.simulated(
            hasClass: { _ in true },
            respondsToSelector: { className, selector in
                !(className == "AKSidecarController" && selector == "shareWithDevice:")
            }
        )

        #expect(probe.capabilities.markupAvailable)
        #expect(!probe.capabilities.sidecarAutomationAvailable)
        let reason = try #require(probe.capabilities.sidecarFallbackReason)
        #expect(reason.contains("shareWithDevice:"))
    }

    @Test("Falls back to manual toolbar reason when AKSidecarController class is missing")
    func reportsManualToolbarFallbackWhenSidecarClassMissing() {
        let probe = RuntimeSymbolProbe.simulated(
            hasClass: { className in className != "AKSidecarController" },
            respondsToSelector: { _, _ in true }
        )

        #expect(probe.capabilities.markupAvailable)
        #expect(!probe.capabilities.sidecarAutomationAvailable)
        #expect(probe.capabilities.sidecarFallbackReason?.contains("AKSidecarController") == true)
    }

    @Test("Reports Markup unavailable when MarkupViewController class is missing")
    func reportsMarkupUnavailableWhenMarkupClassMissing() {
        let probe = RuntimeSymbolProbe.simulated(
            hasClass: { className in className != "MarkupViewController" },
            respondsToSelector: { _, _ in true }
        )

        #expect(!probe.capabilities.markupAvailable)
        #expect(probe.capabilities.markupUnavailableReason?.contains("MarkupViewController") == true)
    }

    @Test("Live macOS probe loads private frameworks without crashing and resolves MarkupViewController cleanly")
    func liveProbeSucceedsSafelyOnMacOS() {
        let probe = RuntimeSymbolProbe.live()
        #expect(probe.capabilities.markupAvailable)
        #expect(probe.capabilities.markupUnavailableReason == nil)
        if probe.capabilities.sidecarAutomationAvailable {
            #expect(probe.capabilities.sidecarFallbackReason == nil)
        } else {
            #expect(probe.capabilities.sidecarFallbackReason?.isEmpty == false)
        }
    }
}
