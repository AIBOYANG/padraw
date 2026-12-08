import PadrawModels
import Testing

@Suite("TargetDevice preferred selection")
struct TargetDeviceTests {
    @Test("Selects the preferred device when it is online, even if an iPad appears earlier")
    func selectsOnlinePreferredDevice() {
        let ipad = TargetDevice(id: "ipad-1", name: "iPad Pro", isIPad: true)
        let iphone = TargetDevice(id: "iphone-1", name: "iPhone", isIPad: false)

        let selected = TargetDevice.selectPreferred(
            from: [ipad, iphone],
            preferredID: "iphone-1"
        )

        #expect(selected == iphone)
    }

    @Test("Falls back to the first online iPad when no preferred device is configured")
    func prefersFirstOnlineIPadWhenNoPreferredID() {
        let iphone = TargetDevice(id: "iphone-1", name: "iPhone", isIPad: false)
        let firstIPad = TargetDevice(id: "ipad-1", name: "iPad Pro", isIPad: true)
        let secondIPad = TargetDevice(id: "ipad-2", name: "iPad mini", isIPad: true)

        let selected = TargetDevice.selectPreferred(
            from: [iphone, firstIPad, secondIPad],
            preferredID: nil
        )

        #expect(selected == firstIPad)
    }

    @Test("Falls back to the first online iPad when the preferred device is offline")
    func fallsBackToFirstIPadWhenPreferredIsOffline() {
        let iphone = TargetDevice(id: "iphone-1", name: "iPhone", isIPad: false)
        let ipad = TargetDevice(id: "ipad-1", name: "iPad Air", isIPad: true)

        let selected = TargetDevice.selectPreferred(
            from: [iphone, ipad],
            preferredID: "missing-device"
        )

        #expect(selected == ipad)
    }

    @Test("Falls back to the first online device when no iPad is available")
    func fallsBackToFirstOnlineNonIPadDevice() {
        let firstPhone = TargetDevice(id: "iphone-1", name: "iPhone 16 Pro", isIPad: false)
        let secondPhone = TargetDevice(id: "iphone-2", name: "iPhone 15", isIPad: false)

        let selected = TargetDevice.selectPreferred(
            from: [firstPhone, secondPhone],
            preferredID: nil
        )

        #expect(selected == firstPhone)
    }

    @Test("Returns nil when no devices are online")
    func returnsNilWhenDeviceListIsEmpty() {
        let selected = TargetDevice.selectPreferred(from: [], preferredID: "ipad-1")

        #expect(selected == nil)
    }
}
