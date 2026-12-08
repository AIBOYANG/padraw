public nonisolated struct TargetDevice: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let name: String
    public let isIPad: Bool

    public init(id: String, name: String, isIPad: Bool) {
        self.id = id
        self.name = name
        self.isIPad = isIPad
    }

    public static func selectPreferred(
        from devices: [TargetDevice],
        preferredID: TargetDevice.ID?
    ) -> TargetDevice? {
        if let preferredID, let preferred = devices.first(where: { $0.id == preferredID }) {
            return preferred
        }
        return devices.first(where: \.isIPad) ?? devices.first
    }
}
