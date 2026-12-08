import AppKit

public nonisolated enum PadrawHapticKind: CaseIterable, Sendable {
    case sectorCrossing
    case confirm
    case reject
}

public enum PadrawHaptics {
    public nonisolated static func pattern(
        for kind: PadrawHapticKind
    ) -> NSHapticFeedbackManager.FeedbackPattern {
        switch kind {
        case .sectorCrossing: .alignment
        case .confirm: .levelChange
        case .reject: .generic
        }
    }

    public static func perform(
        _ kind: PadrawHapticKind,
        performer: any NSHapticFeedbackPerformer = NSHapticFeedbackManager.defaultPerformer
    ) {
        performer.perform(pattern(for: kind), performanceTime: .now)
    }
}
