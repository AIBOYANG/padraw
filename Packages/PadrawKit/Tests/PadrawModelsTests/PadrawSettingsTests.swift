import Foundation
import PadrawModels
import Testing

@Suite("PadrawSettings defaults and Codable")
struct PadrawSettingsTests {
    @Test("Provides spec-defined defaults on initialization")
    func defaultValuesMatchSpec() {
        let settings = PadrawSettings()

        #expect(settings.hotkey == KeyCombo(keyCode: 49, carbonModifiers: 2048))
        #expect(settings.defaultTone == .warmGray)
        #expect(settings.autoSaveEnabled == false)
        #expect(settings.archiveFolderPath == "~/Pictures/Padraw")
        #expect(settings.defaultDeviceID == nil)
        #expect(settings.preferredStageSize == nil)
    }

    @Test("Round-trips customized settings through JSON encoding and decoding")
    func codableRoundTripWithCustomValues() throws {
        let original = PadrawSettings(
            hotkey: KeyCombo(keyCode: 2, carbonModifiers: 2048 | 512),
            defaultTone: .pureBlack,
            autoSaveEnabled: true,
            archiveFolderPath: "/tmp/custom-padraw",
            defaultDeviceID: "ipad-pro-13",
            preferredStageSize: StageSize(width: 640, height: 520)
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PadrawSettings.self, from: data)

        #expect(decoded == original)
        #expect(decoded.preferredStageSize == StageSize(width: 640, height: 520))
    }

    @Test("Round-trips default settings with nil optionals through JSON")
    func codableRoundTripWithDefaults() throws {
        let original = PadrawSettings()

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PadrawSettings.self, from: data)

        #expect(decoded == original)
        #expect(decoded.defaultDeviceID == nil)
        #expect(decoded.preferredStageSize == nil)
    }

    @Test("Decodes legacy JSON without preferredStageSize cleanly as nil")
    func decodesLegacyJSONWithoutPreferredStageSize() throws {
        let legacyJSON = """
        {
          "hotkey": { "keyCode": 49, "carbonModifiers": 2048 },
          "defaultTone": "warmGray",
          "autoSaveEnabled": true,
          "archiveFolderPath": "~/Pictures/Padraw",
          "defaultDeviceID": "legacy-ipad"
        }
        """
        let data = Data(legacyJSON.utf8)
        let decoded = try JSONDecoder().decode(PadrawSettings.self, from: data)

        #expect(decoded.hotkey == KeyCombo(keyCode: 49, carbonModifiers: 2048))
        #expect(decoded.defaultTone == .warmGray)
        #expect(decoded.autoSaveEnabled == true)
        #expect(decoded.archiveFolderPath == "~/Pictures/Padraw")
        #expect(decoded.defaultDeviceID == "legacy-ipad")
        #expect(decoded.preferredStageSize == nil)
    }
}
