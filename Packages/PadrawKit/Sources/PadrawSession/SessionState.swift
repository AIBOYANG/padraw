import Foundation
import ImageStudio
import PadrawModels

public nonisolated enum SessionPhase: Sendable {
    case idle
    case pickingOrigin
    case capturingRegion
    case drawing(origin: SketchOrigin, activeDevice: TargetDevice?, mode: MarkupConnectionMode)
    case completed(artwork: FinishedArtwork, isCropped: Bool, savedURL: URL?)
    case failed(message: String)
}
