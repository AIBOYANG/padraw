import AppKit
import PadrawDesign
import PadrawModels
import SwiftUI

@MainActor
struct StageChromeView: View {
    let viewModel: StageViewModel
    let onAction: (StageAction) -> Void

    @State private var containerWidth: CGFloat = StageWindowGeometry.defaultStageSize.width
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showsResizeGrip: Bool {
        switch viewModel.displayState {
        case .live, .completed:
            return true
        case .hidden, .error:
            return false
        }
    }

    private var activeBannerKey: String {
        switch viewModel.displayState {
        case let .live(_, _, .manualToolbarFallback(reason)):
            return "fallback:\(reason)"
        case let .completed(_, _, _, _, _, _, statusWarning) where !(statusWarning?.isEmpty ?? true):
            return "warning:\(statusWarning ?? "")"
        case .hidden, .live, .completed, .error:
            return "none"
        }
    }

    var body: some View {
        let cornerRadius = PadrawSurface.panelCornerRadius
        let panelShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Group {
            switch viewModel.displayState {
            case .hidden:
                Color.clear
            case .live, .completed:
                stageCanvasShell
            case let .error(message, canDiscard, recovery):
                errorContent(message: message, canDiscard: canDiscard, recovery: recovery)
            }
        }
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(
                    colors: [
                        Color(red: 0.045, green: 0.05, blue: 0.062, opacity: 0.86),
                        Color(red: 0.02, green: 0.022, blue: 0.028, opacity: 0.93),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                StageWindowDragArea()
            }
        }
        .clipShape(panelShape)
        .overlay {
            panelShape
                .strokeBorder(PadrawSurface.specularBorderGradient, lineWidth: PadrawSurface.borderLineWidth)
                .allowsHitTesting(false)
        }
        .overlay {
            RoundedRectangle(cornerRadius: max(0, cornerRadius - 0.5), style: .continuous)
                .inset(by: 0.5)
                .strokeBorder(
                    LinearGradient(
                        colors: [PadrawSurface.borderTopHighlight, .clear, .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomLeading) {
            if showsResizeGrip {
                BottomLeftResizeGrip()
                    .stroke(
                        Color.white.opacity(viewModel.isHoveringBottomLeftResize ? 0.65 : 0.24),
                        style: StrokeStyle(lineWidth: 1.25, lineCap: .round)
                    )
                    .frame(width: 10, height: 10)
                    .padding(.leading, 4)
                    .padding(.bottom, 4)
                    .animation(
                        PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion),
                        value: viewModel.isHoveringBottomLeftResize
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
    }

    private var stageCanvasShell: some View {
        let bannerTransition = PadrawMotion.transition(
            .move(edge: .top).combined(with: .opacity),
            reduceMotion: reduceMotion
        )
        let actionBarTransition = PadrawMotion.transition(
            .move(edge: .bottom).combined(with: .opacity),
            reduceMotion: reduceMotion
        )

        return VStack(spacing: 0) {
            sharedTopBar
                .padding(.horizontal, 12)
                .padding(.vertical, 9)

            Divider().overlay(PadrawSurface.dividerStroke)

            if case let .live(_, _, .manualToolbarFallback(reason)) = viewModel.displayState {
                VStack(spacing: 0) {
                    StageFallbackBanner(reason: reason)
                    Divider().overlay(PadrawSurface.dividerStroke)
                }
                .transition(bannerTransition)
            } else if case let .completed(_, _, _, _, _, _, statusWarning) = viewModel.displayState,
                      let statusWarning,
                      !statusWarning.isEmpty {
                VStack(spacing: 0) {
                    StageWarningBanner(message: statusWarning)
                    Divider().overlay(PadrawSurface.dividerStroke)
                }
                .transition(bannerTransition)
            }

            stageMiddleCanvas

            if case let .completed(_, _, _, _, _, savedURL, _) = viewModel.displayState {
                VStack(spacing: 0) {
                    Divider().overlay(PadrawSurface.dividerStroke)
                    StageCompletedActionBar(
                        savedURL: savedURL,
                        isCompact: containerWidth < StageCompletedLayout.regularActionBarMinWidth,
                        onAction: onAction
                    )
                }
                .transition(actionBarTransition)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            containerWidth = newWidth
        }
        .animation(
            PadrawMotion.spatialAnimation(for: .control, reduceMotion: reduceMotion),
            value: viewModel.displayState.isCompleted
        )
        .animation(
            PadrawMotion.spatialAnimation(for: .control, reduceMotion: reduceMotion),
            value: activeBannerKey
        )
        .animation(
            PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion),
            value: viewModel.discardFeedbackMessage
        )
    }

    @ViewBuilder
    private var sharedTopBar: some View {
        if let discardMessage = viewModel.discardFeedbackMessage {
            discardFeedbackBar(message: discardMessage)
                .transition(.opacity)
        } else {
            switch viewModel.displayState {
            case let .live(_, devices, mode):
                StageLiveTopBar(
                    liveSessionID: viewModel.liveSessionID,
                    devices: devices,
                    mode: mode,
                    onAction: onAction
                )
                .transition(.opacity)
            case let .completed(_, _, _, canToggleCrop, isCropped, _, _):
                StageCompletedTopBar(
                    viewModel: viewModel,
                    canToggleCrop: canToggleCrop,
                    isCropped: isCropped,
                    showsDragHint: containerWidth >= StageCompletedLayout.dragHintMinWidth,
                    onAction: onAction
                )
                .transition(.opacity)
            case .hidden, .error:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var stageMiddleCanvas: some View {
        switch viewModel.displayState {
        case let .live(canvasView, _, _):
            LiveCanvasHostView(canvasView: canvasView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.30))
                .transition(.identity)
                .task(id: viewModel.liveSessionID) {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(2))
                        guard !Task.isCancelled else { break }
                        onAction(.refreshDevices)
                    }
                }
        case let .completed(image, pngData, hasTransparency, _, _, _, _):
            DraggableArtworkView(image: image, pngData: pngData, hasTransparency: hasTransparency)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.28))
                .transition(.opacity)
        case .hidden, .error:
            EmptyView()
        }
    }

    private func discardFeedbackBar(message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PadrawSurface.highlightTint)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 22)
    }

    private func errorContent(
        message: String,
        canDiscard: Bool,
        recovery: StageErrorRecovery
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let discardMessage = viewModel.discardFeedbackMessage {
                discardFeedbackBar(message: discardMessage)
                    .transition(.opacity)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.orange)

                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    Spacer(minLength: 0)

                    if recovery == .openScreenRecordingSettings {
                        Button {
                            Self.openScreenRecordingSettings()
                        } label: {
                            Text("打开录屏设置")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(PadrawSurface.highlightTint)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                        }
                        .buttonStyle(
                            .padrawInteractive(
                                baseFill: PadrawSurface.highlightFillSoft,
                                hoverFill: PadrawSurface.highlightFillStrong,
                                pressedFill: PadrawSurface.highlightFillStrong,
                                baseBorder: PadrawSurface.highlightTint.opacity(0.32),
                                hoverBorder: PadrawSurface.highlightTint.opacity(0.55)
                            )
                        )
                    }

                    if canDiscard {
                        Button(role: .destructive) {
                            onAction(.discard)
                        } label: {
                            Text("放弃（恢复原剪贴板）")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color.red.opacity(0.95))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                        }
                        .buttonStyle(
                            .padrawInteractive(
                                baseFill: Color.red.opacity(0.15),
                                hoverFill: Color.red.opacity(0.24),
                                pressedFill: Color.red.opacity(0.32),
                                baseBorder: Color.red.opacity(0.30),
                                hoverBorder: Color.red.opacity(0.45)
                            )
                        )
                    }

                    Button {
                        onAction(.close)
                    } label: {
                        Text("关闭")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.padrawInteractive)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(
            PadrawMotion.animation(for: .micro, reduceMotion: reduceMotion),
            value: viewModel.discardFeedbackMessage
        )
    }

    private static func openScreenRecordingSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}

private struct BottomLeftResizeGrip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 1.5, y: rect.minY + 2.5))
        path.addLine(to: CGPoint(x: rect.maxX - 2.5, y: rect.maxY - 1.5))

        path.move(to: CGPoint(x: rect.minX + 1.5, y: rect.minY + 6.0))
        path.addLine(to: CGPoint(x: rect.maxX - 6.0, y: rect.maxY - 1.5))
        return path
    }
}

