public nonisolated enum MarkupConnectionMode: Equatable, Hashable, Sendable {
    case automated(activeDevice: TargetDevice?, isConnected: Bool = false)
    case manualToolbarFallback(reason: String)
}
