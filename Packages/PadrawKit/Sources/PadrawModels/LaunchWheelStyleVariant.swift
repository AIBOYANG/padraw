import Foundation

public nonisolated enum LaunchWheelStyleVariant: String, CaseIterable, Hashable, Codable, Sendable {
    case liquidGlass
    case floatingPetals

    public static let legacyDefaultsKey = "padraw.preview.launchWheelStyle"

    public var displayName: String {
        switch self {
        case .liquidGlass: "液态深玻"
        case .floatingPetals: "浮空花瓣"
        }
    }
}
