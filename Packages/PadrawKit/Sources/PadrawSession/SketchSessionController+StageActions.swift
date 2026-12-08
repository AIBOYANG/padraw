import ContinuityBridge
import Foundation
import ImageStudio
import PadrawModels

@MainActor
extension SketchSessionController {
    public func handleStageAction(_ action: StageAction) async {
        switch action {
        case let .selectDevice(deviceID):
            selectTargetDevice(deviceID)
        case .refreshDevices:
            refreshAvailableDevices()
        case .finishFromMac:
            finishCurrentSessionFromMac()
        case .toggleAutoCrop:
            toggleAutoCrop()
        case .saveToArchive:
            saveActiveArtworkToArchive()
        case .resumeSketch:
            resumeCurrentSketch()
        case .copyAgain:
            copyActiveArtworkToClipboard()
        case .discard:
            discardCurrentSession()
        case .close:
            closeCurrentSession()
        }
    }

    private func selectTargetDevice(_ deviceID: TargetDevice.ID) {
        guard case let .drawing(origin, _, _) = phase,
              let canvasView = currentCanvasView else {
            return
        }

        let activeToken = sessionToken
        do {
            let nextMode = try markup.switchDevice(to: deviceID)
            guard sessionToken == activeToken, isMarkupActive else { return }

            let initialSelected: TargetDevice? = if case let .automated(device, _) = nextMode {
                device
            } else {
                lastPresentedDevices.first(where: { $0.id == deviceID })
            }

            settings.settings.defaultDeviceID = deviceID
            lastActiveDeviceID = deviceID
            setPhase(.drawing(origin: origin, activeDevice: initialSelected, mode: nextMode))

            let devices = markup.availableDevices()
            guard sessionToken == activeToken,
                  isMarkupActive,
                  case let .drawing(latestOrigin, latestSelected, latestMode) = phase else {
                return
            }

            let resolvedSelected = latestSelected ?? devices.first(where: { $0.id == deviceID })
            lastPresentedDevices = devices
            if resolvedSelected != latestSelected {
                setPhase(.drawing(origin: latestOrigin, activeDevice: resolvedSelected, mode: latestMode))
            }
            stage.showLiveSession(canvasView: canvasView, devices: devices, mode: latestMode)
        } catch {
            guard sessionToken == activeToken, isMarkupActive, case .drawing = phase else { return }
            failSessionPreservingClipboard(message: describeError(error))
        }
    }

    private func refreshAvailableDevices() {
        guard case .drawing = phase,
              let canvasView = currentCanvasView else {
            return
        }

        let activeToken = sessionToken
        let devices = markup.availableDevices()
        guard sessionToken == activeToken,
              isMarkupActive,
              case let .drawing(_, _, latestMode) = phase else {
            return
        }
        guard devices != lastPresentedDevices else { return }
        lastPresentedDevices = devices
        stage.showLiveSession(canvasView: canvasView, devices: devices, mode: latestMode)
    }

    private func finishCurrentSessionFromMac() {
        guard case .drawing = phase else { return }
        let activeToken = sessionToken
        do {
            let exported = try markup.exportCurrentImage()
            guard sessionToken == activeToken, isMarkupActive, case .drawing = phase else { return }
            completeCurrentRound(rendered: exported.image, archivedModel: exported.archivedModel)
        } catch {
            guard sessionToken == activeToken, isMarkupActive, case .drawing = phase else { return }
            failSessionPreservingClipboard(message: describeError(error))
        }
    }

    private func toggleAutoCrop() {
        guard case let .completed(artwork, isCropped, _) = phase,
              artwork.canToggleCrop else {
            return
        }

        let nextCropped = !isCropped
        let activeImage = artwork.activeImage(cropped: nextCropped)
        let activePNG = artwork.activePNG(cropped: nextCropped)
        let restoredSavedURL = savedURLByCropState[nextCropped]
        let nextWarning = restoredSavedURL != nil ? nil : statusWarning

        clipboard.writeFinishedPNG(activePNG)
        setStatusWarning(nextWarning)
        setPhase(.completed(artwork: artwork, isCropped: nextCropped, savedURL: restoredSavedURL))
        stage.showCompleted(
            image: activeImage,
            pngData: activePNG,
            hasTransparency: artwork.hasTransparency,
            canToggleCrop: artwork.canToggleCrop,
            isCropped: nextCropped,
            savedURL: restoredSavedURL,
            statusWarning: nextWarning
        )
    }

    private func saveActiveArtworkToArchive() {
        guard case let .completed(artwork, isCropped, savedURL) = phase else { return }
        guard savedURL == nil, savedURLByCropState[isCropped] == nil else { return }

        let activeImage = artwork.activeImage(cropped: isCropped)
        let activePNG = artwork.activePNG(cropped: isCropped)

        do {
            let url = try archive.savePNG(
                activePNG,
                to: settings.archiveFolderURL,
                timestamp: now()
            )
            savedURLByCropState[isCropped] = url
            setStatusWarning(nil)
            setPhase(.completed(artwork: artwork, isCropped: isCropped, savedURL: url))
            stage.showCompleted(
                image: activeImage,
                pngData: activePNG,
                hasTransparency: artwork.hasTransparency,
                canToggleCrop: artwork.canToggleCrop,
                isCropped: isCropped,
                savedURL: url,
                statusWarning: nil
            )
        } catch {
            let warning = "保存失败：\(describeError(error))"
            setStatusWarning(warning)
            stage.showCompleted(
                image: activeImage,
                pngData: activePNG,
                hasTransparency: artwork.hasTransparency,
                canToggleCrop: artwork.canToggleCrop,
                isCropped: isCropped,
                savedURL: nil,
                statusWarning: warning
            )
        }
    }

    private func resumeCurrentSketch() {
        guard case let .completed(artwork, _, _) = phase else { return }
        sessionToken &+= 1
        let activeToken = sessionToken

        let dispatchBase: PreparedBaseImage
        if lastArchivedModel != nil, let originalBase {
            dispatchBase = originalBase
        } else {
            dispatchBase = artwork.resumeBase
            originalBase = artwork.resumeBase
        }

        beginDrawingRound(
            base: dispatchBase,
            archivedModel: lastArchivedModel,
            preferredDeviceID: lastActiveDeviceID ?? settings.settings.defaultDeviceID,
            token: activeToken
        )
    }

    private func copyActiveArtworkToClipboard() {
        guard case let .completed(artwork, isCropped, _) = phase else { return }
        clipboard.writeFinishedPNG(artwork.activePNG(cropped: isCropped))
    }

    private func discardCurrentSession() {
        cancelWheelSelection()
        cancelActiveCapture()
        sessionToken &+= 1
        endActiveMarkupIfNeeded()
        let didRestoreClipboard: Bool
        if let snapshot = preSessionClipboardSnapshot {
            clipboard.restore(snapshot)
            didRestoreClipboard = true
        } else {
            didRestoreClipboard = false
        }
        preSessionClipboardSnapshot = nil
        clearRoundArtifacts()
        isStageVisible = false
        if didRestoreClipboard {
            stage.hideAfterDiscardFeedback()
        } else {
            stage.hide()
        }
        setPhase(.idle)
    }

    private func closeCurrentSession() {
        cancelWheelSelection()
        cancelActiveCapture()
        sessionToken &+= 1
        endActiveMarkupIfNeeded()
        preSessionClipboardSnapshot = nil
        clearRoundArtifacts()
        isStageVisible = false
        stage.hide()
        setPhase(.idle)
    }
}
