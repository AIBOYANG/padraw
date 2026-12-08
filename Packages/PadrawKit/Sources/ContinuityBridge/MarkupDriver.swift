import AppKit
import CoreGraphics
import Foundation
import PadrawModels

public nonisolated enum MarkupSessionEvent: Sendable {
    case deviceConnected
    case remoteCompleted(CGImage, archivedModel: Data?)
    case deviceDisconnected(String)
}

public nonisolated enum MarkupDriverError: Error, LocalizedError, Sendable, Equatable {
    case sessionNotActive
    case deviceNotFound(TargetDevice.ID)
    case invalidBaseImage
    case markupFrameworkUnavailable(String)
    case sidecarUnavailable(String)
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .sessionNotActive:
            return "当前没有进行中的绘画回合"
        case .deviceNotFound:
            return "未找到所选目标设备，请刷新设备列表后重试"
        case .invalidBaseImage:
            return "底图数据无效，无法开始绘制"
        case let .markupFrameworkUnavailable(reason):
            return Self.localizedUserMessage(fallback: "系统标记组件当前不可用", detail: reason)
        case let .sidecarUnavailable(reason):
            return Self.localizedUserMessage(fallback: "暂无法自动投送到目标设备", detail: reason)
        case let .exportFailed(reason):
            return Self.localizedUserMessage(fallback: "导出成品图失败", detail: reason)
        }
    }

    private static func localizedUserMessage(fallback: String, detail: String) -> String {
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        var hasCJK = false
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) {
                return fallback
            }
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                hasCJK = true
            }
        }
        return hasCJK ? trimmed : fallback
    }
}

@MainActor
public protocol MarkupDriver: AnyObject {
    func availableDevices() -> [TargetDevice]

    func beginSession(
        basePNG: Data,
        archivedModel: Data?,
        preferredDeviceID: TargetDevice.ID?,
        onEvent: @escaping @MainActor (MarkupSessionEvent) -> Void
    ) throws -> (canvasView: NSView, mode: MarkupConnectionMode)

    @discardableResult
    func switchDevice(to deviceID: TargetDevice.ID) throws -> MarkupConnectionMode
    func exportCurrentImage() throws -> (image: CGImage, archivedModel: Data?)
    func endSession()
}
