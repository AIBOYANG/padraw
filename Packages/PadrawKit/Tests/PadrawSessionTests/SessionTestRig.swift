import AppKit
import ContinuityBridge
import CoreGraphics
import Foundation
import ImageStudio
import LaunchWheelUI
import os
import PadrawModels
import PadrawSession
import PadrawTestSupport
import StageUI
import SystemIO

@MainActor
final class SessionTestRig {
    let pasteboard: NSPasteboard
    let clipboard: ClipboardVault
    let archiveFolder: URL
    let archive: ArchiveStore
    let defaultsSuiteName: String
    let defaults: UserDefaults
    let settings: SettingsStore
    let markup: SimulatedMarkupAdapter
    let capturer: SimulatedScreenCaptureAdapter
    let hotkey: SimulatedHotkeyAdapter
    let wheel: SimulatedLaunchWheelPresenter
    let stage: SimulatedStagePresenter
    let controller: SketchSessionController

    private let dateLock: OSAllocatedUnfairLock<Date>

    var currentDate: Date {
        get { dateLock.withLock { $0 } }
        set { dateLock.withLock { $0 = newValue } }
    }

    init(
        devices: [TargetDevice] = [
            TargetDevice(id: "iphone-1", name: "iPhone", isIPad: false),
            TargetDevice(id: "ipad-1", name: "iPad Pro", isIPad: true),
        ],
        connectionMode: MarkupConnectionMode? = nil,
        autoSaveEnabled: Bool = false,
        defaultTone: SheetTone = .warmGray,
        defaultDeviceID: String? = nil,
        initialDate: Date = Date(timeIntervalSince1970: 1_750_000_000)
    ) {
        self.pasteboard = NSPasteboard.withUniqueName()
        self.clipboard = ClipboardVault(pasteboard: pasteboard)
        self.archiveFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("padraw-session-tests-\(UUID().uuidString)", isDirectory: true)
        self.archive = ArchiveStore(timeZone: TimeZone(secondsFromGMT: 0)!)
        self.defaultsSuiteName = "com.yangyuxuan.padraw.tests.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: defaultsSuiteName)!
        self.settings = SettingsStore(defaults: defaults)
        self.settings.settings = PadrawSettings(
            hotkey: .defaultHotkey,
            defaultTone: defaultTone,
            autoSaveEnabled: autoSaveEnabled,
            archiveFolderPath: archiveFolder.path,
            defaultDeviceID: defaultDeviceID
        )

        self.markup = SimulatedMarkupAdapter(devices: devices, connectionMode: connectionMode)
        self.capturer = SimulatedScreenCaptureAdapter()
        self.hotkey = SimulatedHotkeyAdapter()
        self.wheel = SimulatedLaunchWheelPresenter()
        self.stage = SimulatedStagePresenter()
        let lock = OSAllocatedUnfairLock(initialState: initialDate)
        self.dateLock = lock

        self.controller = SketchSessionController(
            markup: markup,
            capturer: capturer,
            hotkey: hotkey,
            clipboard: clipboard,
            archive: archive,
            settings: settings,
            wheel: wheel,
            stage: stage,
            now: { lock.withLock { $0 } }
        )
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: archiveFolder)
        defaults.removePersistentDomain(forName: defaultsSuiteName)
    }

    func archivedFiles() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: archiveFolder.path) else {
            return []
        }
        return try FileManager.default.contentsOfDirectory(
            at: archiveFolder,
            includingPropertiesForKeys: nil
        )
    }

    func putTextOnClipboard(_ text: String, customRTF: Data? = nil) {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let customRTF {
            item.setData(customRTF, forType: .rtf)
        }
        pasteboard.writeObjects([item])
    }

    func putImageOnClipboard(_ image: CGImage) throws {
        let png = try ImageStudio.encodePNG(image)
        clipboard.writeFinishedPNG(png)
    }

    static func makeSolidImage(
        width: Int,
        height: Int,
        red: CGFloat,
        green: CGFloat,
        blue: CGFloat
    ) throws -> CGImage {
        TestImageFixtures.makeSolidImage(
            width: width,
            height: height,
            red: red,
            green: green,
            blue: blue
        )
    }

    static func drawStroke(
        onto basePNG: Data,
        topLeftRect: CGRect,
        red: CGFloat = 0.08,
        green: CGFloat = 0.08,
        blue: CGFloat = 0.85
    ) throws -> CGImage {
        let baseImage = try ImageStudio.decodePNG(basePNG)
        let width = baseImage.width
        let height = baseImage.height
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: width * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              )
        else {
            throw TestImageError.contextFailed
        }
        context.draw(baseImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let cgRect = CGRect(
            x: topLeftRect.origin.x,
            y: CGFloat(height) - topLeftRect.origin.y - topLeftRect.height,
            width: topLeftRect.width,
            height: topLeftRect.height
        )
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill(cgRect)
        guard let image = context.makeImage() else {
            throw TestImageError.contextFailed
        }
        return image
    }

    static func waitUntil(
        timeoutIterations: Int = 100,
        condition: () -> Bool
    ) async {
        for _ in 0..<timeoutIterations {
            if condition() { return }
            await Task.yield()
        }
    }
}

private enum TestImageError: Error {
    case contextFailed
}
