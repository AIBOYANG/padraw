import Foundation
import PadrawModels
import Testing

struct LaunchWheelStyleVariantTests {
    @Test("Exposes both retained style variants with expected display names and legacy defaults key")
    func variantCatalogAndNames() {
        #expect(LaunchWheelStyleVariant.legacyDefaultsKey == "padraw.preview.launchWheelStyle")
        #expect(LaunchWheelStyleVariant.allCases == [.liquidGlass, .floatingPetals])
        #expect(LaunchWheelStyleVariant.liquidGlass.displayName == "液态深玻")
        #expect(LaunchWheelStyleVariant.floatingPetals.displayName == "浮空花瓣")
    }

    @Test("PadrawSettings decodes legacy payloads missing launchWheelStyle with liquidGlass default")
    func backwardCompatibleSettingsDecoding() throws {
        let legacyJSON = """
        {
          "hotkey": { "keyCode": 49, "carbonModifiers": 2048 },
          "defaultTone": "pureBlack",
          "autoSaveEnabled": true,
          "archiveFolderPath": "~/Pictures/Padraw"
        }
        """
        let decoded = try JSONDecoder().decode(PadrawSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.defaultTone == .pureBlack)
        #expect(decoded.autoSaveEnabled == true)
        #expect(decoded.launchWheelStyle == .liquidGlass)
    }
}
