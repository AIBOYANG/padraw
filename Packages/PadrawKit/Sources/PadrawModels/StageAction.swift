public nonisolated enum StageAction: Equatable, Hashable, Sendable {
    case selectDevice(TargetDevice.ID)
    case refreshDevices
    case finishFromMac
    case toggleAutoCrop
    case saveToArchive
    case resumeSketch
    case copyAgain
    case discard
    case close
}
