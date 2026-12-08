import Foundation
import PadrawModels
import SystemIO
import Testing

@Suite("SettingsStore")
struct SettingsStoreTests {
    @Test("Loads default settings and expands tilde archive folder URL when empty")
    func loadsDefaultsAndExpandsTildePath() throws {
        let (defaults, suiteName) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(defaults: defaults)

        #expect(store.settings == PadrawSettings())
        let expectedURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/Padraw", isDirectory: true)
            .standardizedFileURL
        #expect(store.archiveFolderURL.standardizedFileURL == expectedURL)
    }

    @Test("Persists updated settings across fresh SettingsStore instances")
    func persistsUpdatesAcrossInstances() throws {
        let (defaults, suiteName) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let customKey = "test.padraw.settings"
        let firstStore = SettingsStore(defaults: defaults, key: customKey)

        let updated = PadrawSettings(
            hotkey: KeyCombo(keyCode: 2, carbonModifiers: KeyCombo.commandModifier | KeyCombo.shiftModifier),
            defaultTone: .pureBlack,
            autoSaveEnabled: true,
            archiveFolderPath: "/tmp/padraw-custom-archive",
            defaultDeviceID: "ipad-air-m3",
            preferredStageSize: StageSize(width: 680, height: 520),
            launchWheelStyle: .floatingPetals
        )
        firstStore.settings = updated

        let reloadedStore = SettingsStore(defaults: defaults, key: customKey)
        #expect(reloadedStore.settings == updated)
        #expect(reloadedStore.settings.preferredStageSize == StageSize(width: 680, height: 520))
        #expect(reloadedStore.settings.launchWheelStyle == .floatingPetals)
        #expect(reloadedStore.archiveFolderURL.standardizedFileURL == URL(fileURLWithPath: "/tmp/padraw-custom-archive", isDirectory: true).standardizedFileURL)
    }

    @Test("Migrates legacy launchWheelStyle UserDefaults key into PadrawSettings once and clears legacy key")
    func migratesLegacyLaunchWheelStyle() throws {
        let (defaults, suiteName) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let key = "test.padraw.legacyMigration"
        defaults.set(LaunchWheelStyleVariant.floatingPetals.rawValue, forKey: LaunchWheelStyleVariant.legacyDefaultsKey)

        let firstStore = SettingsStore(defaults: defaults, key: key)
        #expect(firstStore.settings.launchWheelStyle == .floatingPetals)
        #expect(defaults.object(forKey: LaunchWheelStyleVariant.legacyDefaultsKey) == nil)

        firstStore.settings.launchWheelStyle = .liquidGlass
        let secondStore = SettingsStore(defaults: defaults, key: key)
        #expect(secondStore.settings.launchWheelStyle == .liquidGlass)
    }

    @Test("Falls back to liquidGlass when legacy launchWheelStyle value is invalid")
    func ignoresInvalidLegacyLaunchWheelStyle() throws {
        let (defaults, suiteName) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("nonexistent-style", forKey: LaunchWheelStyleVariant.legacyDefaultsKey)

        let store = SettingsStore(defaults: defaults, key: "test.padraw.invalidLegacy")
        #expect(store.settings.launchWheelStyle == .liquidGlass)
        #expect(defaults.object(forKey: LaunchWheelStyleVariant.legacyDefaultsKey) == nil)
    }

    @Test("Falls back to default settings when stored JSON is corrupted")
    func fallsBackGracefullyOnCorruptedJSON() throws {
        let (defaults, suiteName) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let key = "test.padraw.corrupted"
        defaults.set(Data("{not valid json".utf8), forKey: key)

        let store = SettingsStore(defaults: defaults, key: key)
        #expect(store.settings == PadrawSettings())
    }

    @Test("Falls back to default archive folder URL when archiveFolderPath is blank")
    func fallsBackWhenArchivePathIsBlank() throws {
        let (defaults, suiteName) = try makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(defaults: defaults)
        store.settings.archiveFolderPath = "   "

        let expectedURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/Padraw", isDirectory: true)
            .standardizedFileURL
        #expect(store.archiveFolderURL.standardizedFileURL == expectedURL)
    }
}

private func makeIsolatedUserDefaults() throws -> (UserDefaults, String) {
    let suiteName = "com.yangyuxuan.padraw.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
}
