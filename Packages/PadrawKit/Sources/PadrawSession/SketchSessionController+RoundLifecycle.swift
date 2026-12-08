import ContinuityBridge
import CoreGraphics
import Foundation
import ImageStudio
import PadrawDiagnostics
import PadrawModels

@MainActor
extension SketchSessionController {
    func prepareBaseImage(for origin: SketchOrigin, token: UInt64) async throws -> PreparedBaseImage? {
        switch origin {
        case .blankSheet:
            return try ImageStudio.prepareBlankSheet(tone: settings.settings.defaultTone)
        case .regionCapture:
            setPhase(.capturingRegion)
            let captureTask = Task { @MainActor [capturer] in
                try await capturer.captureInteractiveRegion()
            }
            activeCaptureTask = captureTask
            defer {
                if activeCaptureTask == captureTask {
                    activeCaptureTask = nil
                }
            }
            let captured: CGImage?
            do {
                captured = try await captureTask.value
            } catch is CancellationError {
                return nil
            }
            guard !Task.isCancelled, sessionToken == token, let captured else { return nil }
            return try ImageStudio.prepareExternalImage(captured, origin: .regionCapture)
        case .clipboardImage:
            guard let image = clipboard.readImage() else { return nil }
            return try ImageStudio.prepareExternalImage(image, origin: .clipboardImage)
        }
    }

    func beginDrawingRound(
        base: PreparedBaseImage,
        archivedModel: Data?,
        preferredDeviceID: TargetDevice.ID?,
        token: UInt64
    ) {
        cancelWheelSelection()

        do {
            let (canvasView, mode) = try markup.beginSession(
                basePNG: base.dispatchPNG,
                archivedModel: archivedModel,
                preferredDeviceID: preferredDeviceID
            ) { [weak self] event in
                self?.handleMarkupEvent(event, token: token)
            }

            let activeDevice: TargetDevice? = if case let .automated(device, _) = mode {
                device
            } else {
                nil
            }
            if let activeDevice {
                lastActiveDeviceID = activeDevice.id
            }

            currentBase = base
            currentCanvasView = canvasView
            isMarkupActive = true
            isStageVisible = true
            setStatusWarning(nil)
            setPhase(.drawing(origin: base.origin, activeDevice: activeDevice, mode: mode))

            let devices = markup.availableDevices()
            guard sessionToken == token,
                  isMarkupActive,
                  case let .drawing(_, _, latestMode) = phase else {
                return
            }
            lastPresentedDevices = devices
            stage.showLiveSession(
                canvasView: canvasView,
                devices: devices,
                mode: latestMode
            )
        } catch {
            failSessionPreservingClipboard(message: describeError(error))
        }
    }

    func handleMarkupEvent(_ event: MarkupSessionEvent, token: UInt64) {
        guard token == sessionToken, isMarkupActive else { return }

        switch event {
        case .deviceConnected:
            guard let canvasView = currentCanvasView else { return }
            switch phase {
            case let .drawing(origin, activeDevice, .automated(device, false)):
                let connectedMode = MarkupConnectionMode.automated(activeDevice: device, isConnected: true)
                setPhase(.drawing(origin: origin, activeDevice: activeDevice, mode: connectedMode))
                stage.showLiveSession(
                    canvasView: canvasView,
                    devices: lastPresentedDevices,
                    mode: connectedMode
                )
            case .pickingOrigin:
                guard case let .drawing(origin, activeDevice, .automated(device, false)) = phaseBeforeWheel else {
                    return
                }
                let connectedMode = MarkupConnectionMode.automated(activeDevice: device, isConnected: true)
                phaseBeforeWheel = .drawing(origin: origin, activeDevice: activeDevice, mode: connectedMode)
                stage.showLiveSession(
                    canvasView: canvasView,
                    devices: lastPresentedDevices,
                    mode: connectedMode
                )
            default:
                return
            }
        case let .remoteCompleted(image, archivedModel):
            if wheelTask != nil {
                cancelWheelSelection()
            }
            completeCurrentRound(rendered: image, archivedModel: archivedModel)
        case let .deviceDisconnected(reason):
            if wheelTask != nil {
                cancelWheelSelection()
            }
            let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            failSessionPreservingClipboard(message: trimmed.isEmpty ? "设备连接已断开" : trimmed)
        }
    }

    func completeCurrentRound(rendered: CGImage, archivedModel: Data?) {
        guard let base = currentBase else { return }
        sessionToken &+= 1
        endActiveMarkupIfNeeded()

        do {
            let artwork = try ImageStudio.finalize(rendered: rendered, from: base)
            lastArchivedModel = archivedModel
            currentCanvasView = nil
            lastPresentedDevices.removeAll()
            savedURLByCropState.removeAll()

            let isCropped = artwork.canToggleCrop
            let activeImage = artwork.activeImage(cropped: isCropped)
            let activePNG = artwork.activePNG(cropped: isCropped)

            clipboard.writeFinishedPNG(activePNG)

            var savedURL: URL?
            var warning: String?
            if settings.settings.autoSaveEnabled {
                do {
                    let url = try archive.savePNG(
                        activePNG,
                        to: settings.archiveFolderURL,
                        timestamp: now()
                    )
                    savedURL = url
                    savedURLByCropState[isCropped] = url
                } catch {
                    PadrawLog.session.error("Auto-save failed: \(error.localizedDescription, privacy: .public)")
                    warning = "自动保存失败：\(describeError(error))"
                }
            }

            setStatusWarning(warning)
            isStageVisible = true
            setPhase(.completed(artwork: artwork, isCropped: isCropped, savedURL: savedURL))
            stage.showCompleted(
                image: activeImage,
                pngData: activePNG,
                hasTransparency: artwork.hasTransparency,
                canToggleCrop: artwork.canToggleCrop,
                isCropped: isCropped,
                savedURL: savedURL,
                statusWarning: warning
            )
        } catch {
            failSessionPreservingClipboard(message: describeError(error))
        }
    }

    func endActiveMarkupIfNeeded() {
        guard isMarkupActive else { return }
        isMarkupActive = false
        markup.endSession()
    }

    func clearRoundArtifacts() {
        originalBase = nil
        currentBase = nil
        currentCanvasView = nil
        lastArchivedModel = nil
        lastActiveDeviceID = nil
        lastPresentedDevices.removeAll()
        savedURLByCropState.removeAll()
        setStatusWarning(nil)
    }

    func failSessionPreservingClipboard(
        message: String,
        recovery: StageErrorRecovery = .none
    ) {
        PadrawLog.session.error("Session failed (recovery=\(String(describing: recovery), privacy: .public)): \(message, privacy: .public)")
        sessionToken &+= 1
        cancelWheelSelection()
        endActiveMarkupIfNeeded()
        currentCanvasView = nil
        lastPresentedDevices.removeAll()
        setStatusWarning(nil)
        isStageVisible = true
        setPhase(.failed(message: message))
        stage.showError(
            message: message,
            canDiscard: preSessionClipboardSnapshot != nil,
            recovery: recovery
        )
    }

    func hideStageIfVisible() {
        guard isStageVisible else { return }
        isStageVisible = false
        stage.hide()
    }

    func describeError(_ error: any Error) -> String {
        let localized = error.localizedDescription
        return localized.isEmpty ? String(describing: error) : localized
    }
}
