import Foundation
import Observation
import PadrawDiagnostics
import PadrawModels

@MainActor
@Observable
public final class SettingsStore {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String

    public var settings: PadrawSettings {
        didSet {
            guard settings != oldValue else { return }
            persist(settings)
        }
    }

    public var archiveFolderURL: URL {
        let trimmed = settings.archiveFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectivePath = trimmed.isEmpty ? PadrawSettings.defaultArchiveFolderPath : trimmed
        let expandedPath = (effectivePath as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expandedPath, isDirectory: true)
    }

    public init(
        defaults: UserDefaults = .standard,
        key: String = "com.yangyuxuan.padraw.settings"
    ) {
        self.defaults = defaults
        self.key = key
        let (loaded, migratedLegacyWheelStyle) = Self.load(from: defaults, key: key)
        self.settings = loaded
        if migratedLegacyWheelStyle {
            persist(loaded)
            defaults.removeObject(forKey: LaunchWheelStyleVariant.legacyDefaultsKey)
        }
    }

    private static func load(from defaults: UserDefaults, key: String) -> (PadrawSettings, migratedLegacyWheelStyle: Bool) {
        var decoded: PadrawSettings
        if let data = defaults.data(forKey: key) {
            do {
                decoded = try JSONDecoder().decode(PadrawSettings.self, from: data)
            } catch {
                PadrawLog.settings.error("Failed to decode PadrawSettings for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
                decoded = PadrawSettings()
            }
        } else {
            decoded = PadrawSettings()
        }

        if let legacyRaw = defaults.string(forKey: LaunchWheelStyleVariant.legacyDefaultsKey) {
            if let legacyVariant = LaunchWheelStyleVariant(rawValue: legacyRaw) {
                decoded.launchWheelStyle = legacyVariant
            }
            return (decoded, true)
        }
        return (decoded, false)
    }

    private func persist(_ value: PadrawSettings) {
        do {
            let data = try JSONEncoder().encode(value)
            defaults.set(data, forKey: key)
        } catch {
            PadrawLog.settings.error("Failed to encode PadrawSettings for key \(self.key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
