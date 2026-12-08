import AppKit
import ContinuityBridge
import CoreGraphics
import Foundation
import ImageStudio
import LaunchWheelUI
import PadrawModels
import PadrawSession
import StageUI
import SystemIO
import Testing

@Suite("PadrawSession behavioral tests")
@MainActor
struct SketchSessionControllerTests {
    // MARK: - Slice 1: Initialization, Hotkey Registration & Device Listing

    @Test("Starts idle, registers current hotkey, updates hotkey atomically, and exposes available devices")
    func hotkeyRegistrationAndDeviceListing() throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        guard case .idle = rig.controller.phase else {
            Issue.record("Expected initial phase .idle, got \(rig.controller.phase)")
            return
        }

        #expect(rig.controller.availableDevices().map(\.id) == ["iphone-1", "ipad-1"])

        try rig.controller.registerCurrentHotkey()
        #expect(rig.hotkey.registeredCombo == .defaultHotkey)

        let customCombo = KeyCombo(keyCode: 2, carbonModifiers: KeyCombo.commandModifier | KeyCombo.shiftModifier)
        try rig.controller.updateHotkey(customCombo)
        #expect(rig.hotkey.registeredCombo == customCombo)
        #expect(rig.settings.settings.hotkey == customCombo)

        // Failed registration must NOT overwrite persisted hotkey setting
        let badCombo = KeyCombo(keyCode: 99, carbonModifiers: KeyCombo.optionModifier)
        rig.hotkey.registrationError = HotkeyMonitorError.registrationFailed(-9878)
        #expect(throws: HotkeyMonitorError.registrationFailed(-9878)) {
            try rig.controller.updateHotkey(badCombo)
        }
        #expect(rig.settings.settings.hotkey == customCombo)
        #expect(rig.hotkey.registeredCombo == customCombo)
    }

    // MARK: - Slice 2: Hotkey -> Wheel -> Blank Sheet -> Remote Completed

    @Test("Hotkey opens wheel, forwards release, draws blank sheet on iPad, and auto-crops + auto-copies on remote completion")
    func hotkeyToBlankSheetRemoteCompletionPipeline() async throws {
        let rig = SessionTestRig(defaultTone: .warmGray)
        defer { rig.cleanup() }

        rig.putTextOnClipboard("before-sketch")

        let pressPoint = CGPoint(x: 420, y: 310)
        let releasePoint = CGPoint(x: 420, y: 410)
        rig.hotkey.simulatePress(at: pressPoint)
        await SessionTestRig.waitUntil { rig.wheel.isPresenting }

        guard case .pickingOrigin = rig.controller.phase else {
            Issue.record("Expected .pickingOrigin while wheel is open, got \(rig.controller.phase)")
            return
        }
        #expect(rig.wheel.pickCalls == [.init(cursorScreenPoint: pressPoint, hasClipboardImage: false)])

        rig.hotkey.simulateRelease(at: releasePoint)
        #expect(rig.wheel.hotkeyReleasedCount == 1)
        #expect(rig.wheel.lastHotkeyReleasePoint == releasePoint)

        rig.wheel.completeSelection(.blankSheet)
        await SessionTestRig.waitUntil {
            if case .drawing = rig.controller.phase { return true }
            return false
        }

        // Preferred device auto-selects iPad over iPhone
        guard case let .drawing(origin, activeDevice, mode) = rig.controller.phase else {
            Issue.record("Expected .drawing phase, got \(rig.controller.phase)")
            return
        }
        #expect(origin == .blankSheet)
        #expect(activeDevice?.id == "ipad-1")
        #expect(mode == .automated(activeDevice: activeDevice))
        #expect(rig.stage.visibility == .live)
        #expect(rig.stage.latestLive?.devices.map(\.id) == ["iphone-1", "ipad-1"])
        #expect(rig.markup.beginCalls.count == 1)
        #expect(rig.markup.beginCalls[0].archivedModel == nil)

        // Simulate user drawing a small stroke in the center of the 2000x1500 sheet and tapping Done on iPad
        let renderedWithStroke = try SessionTestRig.drawStroke(
            onto: rig.markup.beginCalls[0].basePNG,
            topLeftRect: CGRect(x: 600, y: 450, width: 120, height: 80)
        )
        let archivedModel = Data("pencil-strokes-v1".utf8)
        rig.markup.simulateRemoteCompleted(image: renderedWithStroke, archivedModel: archivedModel)

        // Markup ended cleanly, phase transitioned to completed, Stage updated, clipboard has cropped PNG
        #expect(rig.markup.isSessionActive == false)
        #expect(rig.markup.endSessionCount == 1)
        #expect(rig.stage.visibility == .completed)

        guard case let .completed(artwork, isCropped, savedURL) = rig.controller.phase else {
            Issue.record("Expected .completed phase, got \(rig.controller.phase)")
            return
        }
        #expect(artwork.canToggleCrop == true)
        #expect(isCropped == true)
        #expect(savedURL == nil)
        #expect(artwork.fullImage.width == 2000 - 32)
        #expect(artwork.fullImage.height == 1500 - 32)
        #expect(artwork.croppedImage.width < artwork.fullImage.width)
        #expect(artwork.croppedImage.height < artwork.fullImage.height)

        let stageCompleted = try #require(rig.stage.latestCompleted)
        #expect(stageCompleted.isCropped == true)
        #expect(stageCompleted.canToggleCrop == true)
        #expect(stageCompleted.pngData == artwork.croppedPNG)

        let clipboardImage = try #require(rig.clipboard.readImage())
        #expect(clipboardImage.width == artwork.croppedImage.width)
        #expect(clipboardImage.height == artwork.croppedImage.height)
    }

    @Test("Cancelling launch wheel returns cleanly to idle without touching clipboard or stage")
    func cancellingWheelReturnsToIdle() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        rig.putTextOnClipboard("untouched")
        rig.hotkey.simulatePress(at: CGPoint(x: 100, y: 100))
        await SessionTestRig.waitUntil { rig.wheel.isPresenting }

        rig.wheel.completeSelection(nil)
        await SessionTestRig.waitUntil {
            if case .idle = rig.controller.phase { return true }
            return false
        }

        guard case .idle = rig.controller.phase else {
            Issue.record("Expected .idle after wheel cancel")
            return
        }
        #expect(rig.markup.beginCalls.isEmpty)
        #expect(rig.stage.visibility == .hidden)
        #expect(rig.pasteboard.string(forType: .string) == "untouched")
    }

    @Test("Unmarked blank sheet completes cleanly with border stripped and crop toggle disabled")
    func unmarkedBlankSheetCompletesWithoutCropping() async throws {
        let rig = SessionTestRig(defaultTone: .pureWhite)
        defer { rig.cleanup() }

        await rig.controller.startSession(from: .blankSheet)
        let dispatchedImage = try ImageStudio.decodePNG(rig.markup.beginCalls[0].basePNG)
        rig.markup.simulateRemoteCompleted(image: dispatchedImage, archivedModel: nil)

        guard case let .completed(artwork, isCropped, _) = rig.controller.phase else {
            Issue.record("Expected .completed phase")
            return
        }
        #expect(artwork.canToggleCrop == false)
        #expect(isCropped == false)
        #expect(artwork.fullImage.width == 2000 - 32)
        #expect(artwork.fullImage.height == 1500 - 32)
        #expect(rig.stage.latestCompleted?.canToggleCrop == false)
        #expect(rig.stage.latestCompleted?.isCropped == false)
    }

    // MARK: - Slice 3: Region Capture & Clipboard Image Origins

    @Test("Region capture preserves exact original dimensions and never auto-crops")
    func regionCapturePreservesDimensionsWithoutAutoCrop() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        let screenshot = try SessionTestRig.makeSolidImage(width: 320, height: 180, red: 1, green: 1, blue: 1)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)

        guard case let .drawing(origin, _, _) = rig.controller.phase else {
            Issue.record("Expected .drawing after region capture, got \(rig.controller.phase)")
            return
        }
        #expect(origin == .regionCapture)
        #expect(rig.capturer.invocationCount == 1)

        let annotated = try SessionTestRig.drawStroke(
            onto: rig.markup.beginCalls[0].basePNG,
            topLeftRect: CGRect(x: 120, y: 70, width: 30, height: 20),
            red: 0.9,
            green: 0.1,
            blue: 0.1
        )
        rig.markup.simulateRemoteCompleted(image: annotated, archivedModel: nil)

        guard case let .completed(artwork, isCropped, _) = rig.controller.phase else {
            Issue.record("Expected .completed after region capture finish")
            return
        }
        #expect(artwork.canToggleCrop == false)
        #expect(isCropped == false)
        #expect(artwork.fullImage.width == 320)
        #expect(artwork.fullImage.height == 180)
        #expect(artwork.croppedImage.width == 320)
        #expect(artwork.croppedImage.height == 180)

        let copied = try #require(rig.clipboard.readImage())
        #expect(copied.width == 320)
        #expect(copied.height == 180)
    }

    @Test("Cancelling region capture with Esc returns to idle without disturbing clipboard or stage")
    func regionCaptureCancelReturnsIdleUntouched() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        rig.putTextOnClipboard("keep-my-clipboard")
        rig.capturer.enqueue(image: nil)

        await rig.controller.startSession(from: .regionCapture)

        guard case .idle = rig.controller.phase else {
            Issue.record("Expected .idle after region capture Esc cancel, got \(rig.controller.phase)")
            return
        }
        #expect(rig.markup.beginCalls.isEmpty)
        #expect(rig.stage.visibility == .hidden)
        #expect(rig.pasteboard.string(forType: .string) == "keep-my-clipboard")
    }

    @Test("Region capture failure transitions to failed and displays error on stage")
    func regionCaptureErrorShowsFailedState() async {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        rig.capturer.enqueue(error: RegionCaptureError.captureFailed(exitCode: 1, stderr: "screen recording denied"))
        await rig.controller.startSession(from: .regionCapture)

        guard case let .failed(message) = rig.controller.phase else {
            Issue.record("Expected .failed phase, got \(rig.controller.phase)")
            return
        }
        #expect(!message.isEmpty)
        #expect(rig.stage.visibility == .error(message))
    }

    @Test("Clipboard image origin annotates clipboard image without auto-crop; empty clipboard returns idle")
    func clipboardImageOriginSuccessAndEmptyFallback() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        // Empty clipboard -> returns cleanly to idle without crashing or showing stage
        await rig.controller.startSession(from: .clipboardImage)
        guard case .idle = rig.controller.phase else {
            Issue.record("Expected .idle when clipboard has no image, got \(rig.controller.phase)")
            return
        }
        #expect(rig.markup.beginCalls.isEmpty)
        #expect(rig.stage.visibility == .hidden)

        // Populated clipboard -> hotkey reports hasClipboardImage == true and forwards configured wheel style
        let clipSource = try SessionTestRig.makeSolidImage(width: 260, height: 140, red: 0.95, green: 0.95, blue: 0.95)
        try rig.putImageOnClipboard(clipSource)
        rig.settings.settings.launchWheelStyle = .floatingPetals

        rig.hotkey.simulatePress(at: CGPoint(x: 200, y: 200))
        await SessionTestRig.waitUntil { rig.wheel.isPresenting }
        #expect(rig.wheel.pickCalls.last?.hasClipboardImage == true)
        #expect(rig.wheel.pickCalls.last?.style == .floatingPetals)

        rig.wheel.completeSelection(.clipboardImage)
        await SessionTestRig.waitUntil {
            if case .drawing = rig.controller.phase { return true }
            return false
        }

        let annotated = try SessionTestRig.drawStroke(
            onto: rig.markup.beginCalls[0].basePNG,
            topLeftRect: CGRect(x: 100, y: 50, width: 24, height: 24)
        )
        rig.markup.simulateRemoteCompleted(image: annotated, archivedModel: nil)

        guard case let .completed(artwork, isCropped, _) = rig.controller.phase else {
            Issue.record("Expected .completed for clipboard image")
            return
        }
        #expect(artwork.canToggleCrop == false)
        #expect(isCropped == false)
        #expect(artwork.croppedImage.width == 260)
        #expect(artwork.croppedImage.height == 140)
    }

    // MARK: - Slice 4: Auto-Save & Idempotent Manual Archive Save

    @Test("Auto-save ON writes one timestamped PNG on completion and ignores duplicate manual save")
    func autoSaveOnWritesOnceAndManualSaveIsIdempotent() async throws {
        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let rig = SessionTestRig(autoSaveEnabled: true, initialDate: fixedDate)
        defer { rig.cleanup() }

        let screenshot = try SessionTestRig.makeSolidImage(width: 120, height: 90, red: 0.2, green: 0.4, blue: 0.8)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)
        rig.markup.simulateRemoteCompleted(image: screenshot, archivedModel: nil)

        guard case let .completed(artwork, _, savedURL) = rig.controller.phase else {
            Issue.record("Expected .completed phase")
            return
        }
        let firstURL = try #require(savedURL)
        #expect(rig.stage.latestCompleted?.savedURL == firstURL)
        #expect(try rig.archivedFiles().count == 1)
        #expect(try Data(contentsOf: firstURL) == artwork.fullPNG)

        // Manual save while already saved must be a no-op
        await rig.controller.handleStageAction(.saveToArchive)
        #expect(try rig.archivedFiles().count == 1)
    }

    @Test("Auto-save OFF writes nothing until manual save, and repeated manual save produces only one file")
    func manualSaveIsIdempotentPerOutputVariant() async throws {
        let rig = SessionTestRig(autoSaveEnabled: false)
        defer { rig.cleanup() }

        let screenshot = try SessionTestRig.makeSolidImage(width: 100, height: 80, red: 0.7, green: 0.2, blue: 0.3)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)
        rig.markup.simulateRemoteCompleted(image: screenshot, archivedModel: nil)

        #expect(try rig.archivedFiles().isEmpty)
        #expect(rig.stage.latestCompleted?.savedURL == nil)

        await rig.controller.handleStageAction(.saveToArchive)
        #expect(try rig.archivedFiles().count == 1)
        let firstSaved = try #require(rig.stage.latestCompleted?.savedURL)

        // Double click save -> still only 1 file and same savedURL
        await rig.controller.handleStageAction(.saveToArchive)
        #expect(try rig.archivedFiles().count == 1)
        #expect(rig.stage.latestCompleted?.savedURL == firstSaved)
    }

    // MARK: - Slice 5: Toggle Auto-Crop, Copy Again, Close & Discard

    @Test("Toggle auto-crop switches Stage preview and clipboard between cropped and full PNG and resets savedURL")
    func toggleAutoCropUpdatesStageClipboardAndSavedURL() async throws {
        let rig = SessionTestRig(autoSaveEnabled: true)
        defer { rig.cleanup() }

        await rig.controller.startSession(from: .blankSheet)
        let rendered = try SessionTestRig.drawStroke(
            onto: rig.markup.beginCalls[0].basePNG,
            topLeftRect: CGRect(x: 500, y: 400, width: 100, height: 60)
        )
        rig.markup.simulateRemoteCompleted(image: rendered, archivedModel: nil)

        guard case let .completed(artwork, initialCropped, initialSavedURL) = rig.controller.phase else {
            Issue.record("Expected .completed")
            return
        }
        #expect(initialCropped == true)
        #expect(initialSavedURL != nil)
        #expect(try rig.archivedFiles().count == 1)

        // Toggle to full sheet
        await rig.controller.handleStageAction(.toggleAutoCrop)
        guard case let .completed(_, isCroppedFull, savedAfterToggle) = rig.controller.phase else {
            Issue.record("Expected .completed after toggle")
            return
        }
        #expect(isCroppedFull == false)
        #expect(savedAfterToggle == nil)
        #expect(rig.stage.latestCompleted?.isCropped == false)
        #expect(rig.stage.latestCompleted?.pngData == artwork.fullPNG)
        #expect(rig.stage.latestCompleted?.savedURL == nil)

        let fullClip = try #require(rig.clipboard.readImage())
        #expect(fullClip.width == artwork.fullImage.width)
        #expect(fullClip.height == artwork.fullImage.height)

        // Saving the toggled full variant writes a second distinct file
        rig.currentDate = rig.currentDate.addingTimeInterval(5)
        await rig.controller.handleStageAction(.saveToArchive)
        #expect(try rig.archivedFiles().count == 2)
        #expect(rig.stage.latestCompleted?.savedURL != nil)

        // Toggle back to cropped -> restores original savedURL and prevents duplicate archive files
        await rig.controller.handleStageAction(.toggleAutoCrop)
        #expect(rig.stage.latestCompleted?.isCropped == true)
        #expect(rig.stage.latestCompleted?.pngData == artwork.croppedPNG)
        #expect(rig.stage.latestCompleted?.savedURL == initialSavedURL)
        let croppedClip = try #require(rig.clipboard.readImage())
        #expect(croppedClip.width == artwork.croppedImage.width)
        #expect(croppedClip.height == artwork.croppedImage.height)

        await rig.controller.handleStageAction(.saveToArchive)
        #expect(try rig.archivedFiles().count == 2)
    }

    @Test("Auto-save failure surfaces non-fatal warning while preserving completed artwork and allowing manual save retry")
    func autoSaveFailureRetainsCompletedArtworkAndSurfacesNonFatalWarning() async throws {
        let rig = SessionTestRig(autoSaveEnabled: true)
        defer { rig.cleanup() }

        // Point archive folder at an existing regular file so ArchiveStore.savePNG throws
        let blockerFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("padraw-autosave-blocker-\(UUID().uuidString)")
        try Data("not-a-directory".utf8).write(to: blockerFile)
        defer { try? FileManager.default.removeItem(at: blockerFile) }
        rig.settings.settings.archiveFolderPath = blockerFile.path

        let screenshot = try SessionTestRig.makeSolidImage(width: 120, height: 90, red: 0.3, green: 0.5, blue: 0.8)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)
        rig.markup.simulateRemoteCompleted(image: screenshot, archivedModel: nil)

        // Completed artwork stays visible & copied to clipboard, with non-fatal statusWarning surfaced
        guard case let .completed(artwork, _, savedURL) = rig.controller.phase else {
            Issue.record("Expected .completed despite auto-save failure, got \(rig.controller.phase)")
            return
        }
        #expect(savedURL == nil)
        #expect(rig.controller.statusWarning != nil)
        #expect(rig.stage.visibility == .completed)
        #expect(rig.stage.latestCompleted?.savedURL == nil)
        #expect(rig.stage.latestCompleted?.statusWarning != nil)
        #expect(rig.clipboard.readImage()?.width == artwork.fullImage.width)

        // Fixing the archive path and manually saving succeeds and clears the warning
        rig.settings.settings.archiveFolderPath = rig.archiveFolder.path
        await rig.controller.handleStageAction(.saveToArchive)
        #expect(rig.controller.statusWarning == nil)
        #expect(rig.stage.latestCompleted?.savedURL != nil)
        #expect(rig.stage.latestCompleted?.statusWarning == nil)
        #expect(try rig.archivedFiles().count == 1)
    }

    @Test("Copy again restores finished artwork after clipboard is overwritten; Close keeps artwork on clipboard")
    func copyAgainAndCloseKeepFinishedArtworkOnClipboard() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        let screenshot = try SessionTestRig.makeSolidImage(width: 140, height: 100, red: 0.1, green: 0.6, blue: 0.4)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)
        rig.markup.simulateRemoteCompleted(image: screenshot, archivedModel: nil)

        // User copies unrelated text in another app
        rig.putTextOnClipboard("unrelated chat message")
        #expect(rig.clipboard.readImage() == nil)

        // Clicking Copy via Stage callback re-writes finished artwork to clipboard
        rig.stage.send(.copyAgain)
        await SessionTestRig.waitUntil { rig.clipboard.readImage() != nil }

        let restoredArtwork = try #require(rig.clipboard.readImage())
        #expect(restoredArtwork.width == 140)
        #expect(restoredArtwork.height == 100)

        // Clicking Close hides Stage, resets phase to idle, and KEEPS artwork on clipboard
        rig.stage.send(.close)
        await SessionTestRig.waitUntil {
            if case .idle = rig.controller.phase { return true }
            return false
        }

        #expect(rig.stage.visibility == .hidden)
        let keptImage = try #require(rig.clipboard.readImage())
        #expect(keptImage.width == 140)
        #expect(keptImage.height == 100)
    }

    @Test("Discard hides Stage and losslessly restores original multi-type pre-session clipboard")
    func discardRestoresOriginalMultiTypeClipboard() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        let originalRTF = Data("{\\rtf1\\ansi original formatted text}".utf8)
        rig.putTextOnClipboard("original plain text", customRTF: originalRTF)

        let screenshot = try SessionTestRig.makeSolidImage(width: 160, height: 90, red: 0.4, green: 0.4, blue: 0.9)
        rig.capturer.enqueue(image: screenshot)

        await rig.controller.startSession(from: .regionCapture)
        rig.markup.simulateRemoteCompleted(image: screenshot, archivedModel: nil)

        // Clipboard currently holds finished artwork, NOT original text
        #expect(rig.pasteboard.string(forType: .string) == nil)
        #expect(rig.clipboard.readImage() != nil)

        // Discard restores multi-type clipboard and hides Stage with discard feedback
        await rig.controller.handleStageAction(.discard)

        guard case .idle = rig.controller.phase else {
            Issue.record("Expected .idle after discard")
            return
        }
        #expect(rig.stage.visibility == .hidden)
        #expect(rig.stage.hideAfterDiscardCallCount == 1)
        #expect(rig.pasteboard.string(forType: .string) == "original plain text")
        #expect(rig.pasteboard.data(forType: .rtf) == originalRTF)
    }

    // MARK: - Slice 6: Resume Sketch (补两笔) Full Canvas + Preserved Clipboard Snapshot

    @Test("Resume sketch pushes full-dimension resumeBase with archivedModel, completes round 2, and discard still restores original pre-session clipboard")
    func resumeSketchPreservesFullCanvasArchivedModelAndPreSessionClipboard() async throws {
        let rig = SessionTestRig()
        defer { rig.cleanup() }

        rig.putTextOnClipboard("pre-round-1-clipboard")

        // Round 1: blank sheet with a small top-left stroke
        await rig.controller.startSession(from: .blankSheet)
        let round1Rendered = try SessionTestRig.drawStroke(
            onto: rig.markup.beginCalls[0].basePNG,
            topLeftRect: CGRect(x: 300, y: 250, width: 60, height: 40)
        )
        let modelV1 = Data("vector-model-round-1".utf8)
        rig.markup.simulateRemoteCompleted(image: round1Rendered, archivedModel: modelV1)

        guard case let .completed(artwork1, true, _) = rig.controller.phase else {
            Issue.record("Expected cropped .completed after round 1")
            return
        }
        #expect(artwork1.croppedImage.width < 400)

        // Click 补两笔 (resumeSketch)
        await rig.controller.handleStageAction(.resumeSketch)

        guard case let .drawing(origin, activeDevice, _) = rig.controller.phase else {
            Issue.record("Expected .drawing after resumeSketch, got \(rig.controller.phase)")
            return
        }
        #expect(origin == .blankSheet)
        #expect(activeDevice?.id == "ipad-1")
        #expect(rig.stage.visibility == .live)
        #expect(rig.markup.beginCalls.count == 2)

        // Round 2 dispatch with archivedModel != nil MUST carry un-annotated originalBase (NOT flattened resumeBase) + archivedModel
        let round1Begin = rig.markup.beginCalls[0]
        let round2Begin = rig.markup.beginCalls[1]
        #expect(round2Begin.basePNG == round1Begin.basePNG)
        #expect(round2Begin.basePNG != artwork1.resumeBase.dispatchPNG)
        #expect(round2Begin.archivedModel == modelV1)
        #expect(round2Begin.preferredDeviceID == "ipad-1")

        let round2BaseDecoded = try ImageStudio.decodePNG(round2Begin.basePNG)
        #expect(round2BaseDecoded.width == 2000)
        #expect(round2BaseDecoded.height == 1500)

        // Simulate MarkupUI re-rendering vector model V1 (stroke 1) plus a new stroke 2 far to the bottom-right
        let round2WithStroke1 = try SessionTestRig.drawStroke(
            onto: round2Begin.basePNG,
            topLeftRect: CGRect(x: 300, y: 250, width: 60, height: 40)
        )
        let round2WithStroke1PNG = try ImageStudio.encodePNG(round2WithStroke1)
        let round2Rendered = try SessionTestRig.drawStroke(
            onto: round2WithStroke1PNG,
            topLeftRect: CGRect(x: 1400, y: 1000, width: 80, height: 60),
            red: 0.9,
            green: 0.1,
            blue: 0.1
        )
        let modelV2 = Data("vector-model-round-2".utf8)
        rig.markup.simulateRemoteCompleted(image: round2Rendered, archivedModel: modelV2)

        guard case let .completed(artwork2, true, _) = rig.controller.phase else {
            Issue.record("Expected cropped .completed after round 2")
            return
        }
        // Cropped width now spans both strokes (much wider than round 1)
        #expect(artwork2.croppedImage.width > artwork1.croppedImage.width + 800)
        #expect(artwork2.croppedImage.height > artwork1.croppedImage.height + 500)

        // Discard AFTER round 2 MUST STILL restore the original pre-round-1 clipboard!
        await rig.controller.handleStageAction(.discard)
        guard case .idle = rig.controller.phase else {
            Issue.record("Expected .idle after discard")
            return
        }
        #expect(rig.stage.visibility == .hidden)
        #expect(rig.pasteboard.string(forType: .string) == "pre-round-1-clipboard")
    }

    @Test("Resume sketch uses originalBase when archivedModel is present and falls back to flattened resumeBase when nil")
    func resumeSketchDispatchesOriginalBaseWithModelAndResumeBaseWithoutModel() async throws {
        // Path A: archivedModel != nil -> originalBase.dispatchPNG + archivedModel (zero double-baked ink)
        let rigWithModel = SessionTestRig()
        defer { rigWithModel.cleanup() }

        await rigWithModel.controller.startSession(from: .blankSheet)
        let originalPNG = rigWithModel.markup.beginCalls[0].basePNG
        let strokedA = try SessionTestRig.drawStroke(
            onto: originalPNG,
            topLeftRect: CGRect(x: 200, y: 200, width: 80, height: 60)
        )
        let vectorData = Data("editable-vector-annotations".utf8)
        rigWithModel.markup.simulateRemoteCompleted(image: strokedA, archivedModel: vectorData)

        guard case let .completed(artworkA, _, _) = rigWithModel.controller.phase else {
            Issue.record("Expected .completed in Path A")
            return
        }

        await rigWithModel.controller.handleStageAction(.resumeSketch)
        #expect(rigWithModel.markup.beginCalls.count == 2)
        #expect(rigWithModel.markup.beginCalls[1].basePNG == originalPNG)
        #expect(rigWithModel.markup.beginCalls[1].basePNG != artworkA.resumeBase.dispatchPNG)
        #expect(rigWithModel.markup.beginCalls[1].archivedModel == vectorData)

        // Path B: archivedModel == nil -> falls back to flattened artwork.resumeBase.dispatchPNG + nil
        let rigWithoutModel = SessionTestRig()
        defer { rigWithoutModel.cleanup() }

        await rigWithoutModel.controller.startSession(from: .blankSheet)
        let originalPNGB = rigWithoutModel.markup.beginCalls[0].basePNG
        let strokedB = try SessionTestRig.drawStroke(
            onto: originalPNGB,
            topLeftRect: CGRect(x: 200, y: 200, width: 80, height: 60)
        )
        rigWithoutModel.markup.simulateRemoteCompleted(image: strokedB, archivedModel: nil)

        guard case let .completed(artworkB, _, _) = rigWithoutModel.controller.phase else {
            Issue.record("Expected .completed in Path B")
            return
        }

        await rigWithoutModel.controller.handleStageAction(.resumeSketch)
        #expect(rigWithoutModel.markup.beginCalls.count == 2)
        #expect(rigWithoutModel.markup.beginCalls[1].basePNG == artworkB.resumeBase.dispatchPNG)
        #expect(rigWithoutModel.markup.beginCalls[1].basePNG != originalPNGB)
        #expect(rigWithoutModel.markup.beginCalls[1].archivedModel == nil)
    }
}
