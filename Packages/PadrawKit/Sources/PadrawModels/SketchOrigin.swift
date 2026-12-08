public nonisolated enum SketchOrigin: String, Sendable, CaseIterable, Hashable, Codable {
    case blankSheet
    case regionCapture
    case clipboardImage
}
