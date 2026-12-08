import CoreGraphics
import Foundation
import PadrawDesign
import PadrawModels
import SwiftUI

enum StageCompletedLayout {
    static let dragHintMinWidth: CGFloat = 410
    static let regularActionBarMinWidth: CGFloat = 420
    static let fixedActionLabelMinWidth: CGFloat = 58
}

@MainActor
struct StageCompletedTopBar: View {
    let viewModel: StageViewModel
    let canToggleCrop: Bool
    let isCropped: Bool
    let showsDragHint: Bool
    let onAction: (StageAction) -> Void
    var reduceMotionOverride: Bool? = nil

    @State private var cropToastMessage: String?
    @State private var cropToastTask: Task<Void, Never>?
    @State private var trackedCompletionID: UInt64?
    @State private var checkmarkBounceTrigger: UInt64 = 0
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var reduceMotion: Bool {
        reduceMotionOverride ?? systemReduceMotion
    }

    private var completionID: UInt64 {
        viewModel.completionID
    }

    private var statusText: String {
        cropToastMessage ?? "已完成 · 已复制"
    }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce.up, value: checkmarkBounceTrigger)

                Text(statusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(cropToastMessage != nil ? Color.primary : Color.green)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .id(statusText)
                    .transition(.opacity)
                    .animation(
                        PadrawMotion.spatialAnimation(for: .micro, reduceMotion: reduceMotion),
                        value: statusText
                    )
            }
            .layoutPriority(cropToastMessage != nil ? 1 : 0)
            .allowsHitTesting(false)

            if canToggleCrop {
                Button {
                    onAction(.toggleAutoCrop)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isCropped ? "crop" : "rectangle.dashed")
                            .font(.system(size: 10.5, weight: .medium))
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        Text(isCropped ? "已自动裁边" : "整张画纸")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.padrawInteractive(cornerRadius: 6))
                .fixedSize()
                .accessibilityIdentifier("stage.cropToggle")
                .help("在自动裁边与整张画纸之间切换")
            }

            Spacer(minLength: 4)

            if showsDragHint && cropToastMessage == nil {
                Label("可拖出图片", systemImage: "arrow.up.forward.square")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            trackedCompletionID = completionID
            triggerCompletionBounceIfNeeded(for: completionID)
        }
        .onChange(of: completionID) { _, newValue in
            trackedCompletionID = newValue
            clearCropToast()
            triggerCompletionBounceIfNeeded(for: newValue)
        }
        .onChange(of: isCropped) { _, newValue in
            guard trackedCompletionID == completionID else { return }
            showCropToast(isCropped: newValue)
        }
        .onDisappear {
            clearCropToast()
        }
    }

    private func triggerCompletionBounceIfNeeded(for id: UInt64) {
        guard id > 0, viewModel.lastBouncedCompletionID != id else { return }
        viewModel.lastBouncedCompletionID = id
        guard !reduceMotion else { return }
        checkmarkBounceTrigger = id
    }

    private func showCropToast(isCropped: Bool) {
        let message = isCropped
            ? "已切换为自动裁边 · 剪贴板已更新"
            : "已切换为整张画纸 · 剪贴板已更新"
        PadrawHaptics.perform(.confirm)
        cropToastTask?.cancel()
        PadrawMotion.animate(.micro, reduceMotion: reduceMotion) {
            cropToastMessage = message
        }
        cropToastTask = Task {
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            PadrawMotion.animate(.micro, reduceMotion: reduceMotion) {
                cropToastMessage = nil
            }
        }
    }

    private func clearCropToast() {
        cropToastTask?.cancel()
        cropToastTask = nil
        cropToastMessage = nil
    }
}

@MainActor
struct StageCompletedActionBar: View {
    let savedURL: URL?
    let isCompact: Bool
    let onAction: (StageAction) -> Void

    @State private var recentlyCopied = false
    @State private var copyResetTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSaved: Bool {
        savedURL != nil
    }

    private var confirmedFill: Color { Color.green.opacity(0.18) }
    private var confirmedBorder: Color { Color.green.opacity(0.36) }
    private var destructiveFill: Color { Color.red.opacity(0.15) }
    private var destructiveHoverFill: Color { Color.red.opacity(0.24) }
    private var destructivePressedFill: Color { Color.red.opacity(0.32) }
    private var destructiveBorder: Color { Color.red.opacity(0.30) }
    private var destructiveHoverBorder: Color { Color.red.opacity(0.45) }

    var body: some View {
        let saveTitle = isSaved ? "已保存" : "保存"
        let saveIcon = isSaved ? "checkmark.circle.fill" : "square.and.arrow.down"
        let copyTitle = recentlyCopied ? "已复制" : "复制"
        let copyIcon = recentlyCopied ? "checkmark" : "doc.on.doc"

        HStack(spacing: isCompact ? 4 : 6) {
            Button {
                guard !isSaved else { return }
                PadrawHaptics.perform(.confirm)
                onAction(.saveToArchive)
            } label: {
                actionButtonLabel(
                    title: saveTitle,
                    systemImage: saveIcon,
                    fixedMinWidth: StageCompletedLayout.fixedActionLabelMinWidth
                )
                .foregroundStyle(isSaved ? Color.green : Color.primary)
            }
            .buttonStyle(
                .padrawInteractive(
                    baseFill: isSaved ? confirmedFill : PadrawSurface.controlFill,
                    hoverFill: isSaved ? confirmedFill : PadrawSurface.controlHoverFill,
                    pressedFill: isSaved ? confirmedFill : PadrawSurface.controlPressedFill,
                    baseBorder: isSaved ? confirmedBorder : PadrawSurface.controlBorder,
                    hoverBorder: isSaved ? confirmedBorder : PadrawSurface.controlHoverBorder
                )
            )
            .fixedSize()
            .accessibilityLabel(saveTitle)
            .help(isSaved ? "已保存到归档目录" : "保存成品图到归档目录")

            Button {
                onAction(.resumeSketch)
            } label: {
                actionButtonLabel(title: "补两笔", systemImage: "pencil.and.outline")
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.padrawInteractive)
            .fixedSize()
            .accessibilityLabel("补两笔")
            .help("推回目标设备继续补两笔")

            Button {
                PadrawHaptics.perform(.confirm)
                triggerCopyFeedback()
                onAction(.copyAgain)
            } label: {
                actionButtonLabel(
                    title: copyTitle,
                    systemImage: copyIcon,
                    fixedMinWidth: StageCompletedLayout.fixedActionLabelMinWidth
                )
                .foregroundStyle(recentlyCopied ? Color.green : Color.primary)
            }
            .buttonStyle(
                .padrawInteractive(
                    baseFill: recentlyCopied ? confirmedFill : PadrawSurface.controlFill,
                    hoverFill: recentlyCopied ? Color.green.opacity(0.24) : PadrawSurface.controlHoverFill,
                    pressedFill: recentlyCopied ? Color.green.opacity(0.30) : PadrawSurface.controlPressedFill,
                    baseBorder: recentlyCopied ? confirmedBorder : PadrawSurface.controlBorder,
                    hoverBorder: recentlyCopied ? Color.green.opacity(0.46) : PadrawSurface.controlHoverBorder
                )
            )
            .fixedSize()
            .accessibilityLabel(copyTitle)
            .help("再次复制成品图到剪贴板")

            Spacer(minLength: 4)

            Button(role: .destructive) {
                onAction(.discard)
            } label: {
                Text("放弃")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.red.opacity(0.95))
                    .padding(.horizontal, isCompact ? 8 : 9)
                    .padding(.vertical, 5)
            }
            .buttonStyle(
                .padrawInteractive(
                    baseFill: destructiveFill,
                    hoverFill: destructiveHoverFill,
                    pressedFill: destructivePressedFill,
                    baseBorder: destructiveBorder,
                    hoverBorder: destructiveHoverBorder
                )
            )
            .fixedSize()
            .accessibilityLabel("放弃")
            .help("关闭并恢复开画前剪贴板")

            Button {
                onAction(.close)
            } label: {
                Text("关闭")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, isCompact ? 8 : 9)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.padrawInteractive)
            .fixedSize()
            .accessibilityLabel("关闭")
            .help("关闭小画框并保留剪贴板图片")
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
            recentlyCopied = false
        }
    }

    @ViewBuilder
    private func actionButtonLabel(
        title: String,
        systemImage: String,
        fixedMinWidth: CGFloat? = nil
    ) -> some View {
        let symbolTransition: ContentTransition = reduceMotion ? .identity : .symbolEffect(.replace)
        if isCompact {
            Image(systemName: systemImage)
                .font(.system(size: 11.5, weight: .medium))
                .contentTransition(symbolTransition)
                .frame(minWidth: 16, minHeight: 14)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
        } else {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .medium))
                    .contentTransition(symbolTransition)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .frame(minWidth: fixedMinWidth)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        }
    }

    private func triggerCopyFeedback() {
        copyResetTask?.cancel()
        PadrawMotion.animateOpacity(.micro, reduceMotion: reduceMotion) {
            recentlyCopied = true
        }
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            PadrawMotion.animateOpacity(.micro, reduceMotion: reduceMotion) {
                recentlyCopied = false
            }
        }
    }
}

@MainActor
struct StageWarningBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.14))
    }
}
