import AppKit
import CoreGraphics
import Foundation
import PadrawDesign
import PadrawDiagnostics
import QuartzCore
import SwiftUI

@MainActor
struct DraggableArtworkView: NSViewRepresentable {
    let image: CGImage
    let pngData: Data
    let hasTransparency: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> DraggableArtworkNSView {
        let view = DraggableArtworkNSView()
        view.update(image: image, pngData: pngData, hasTransparency: hasTransparency, reduceMotion: reduceMotion)
        return view
    }

    func updateNSView(_ nsView: DraggableArtworkNSView, context: Context) {
        nsView.update(image: image, pngData: pngData, hasTransparency: hasTransparency, reduceMotion: reduceMotion)
    }
}

@MainActor
final class DraggableArtworkNSView: NSView, NSDraggingSource {
    private static let dragThreshold: CGFloat = 4
    private static let maxDragThumbnailSide: CGFloat = 160
    private static let dragShadowPadding: CGFloat = 12
    private static let artworkCornerRadius: CGFloat = 6
    private static let dragThumbnailCornerRadius: CGFloat = 8
    private static let draggingDimAlpha: CGFloat = 0.55

    private var image: CGImage?
    private var pngData = Data()
    private(set) var imageHasTransparency = false
    private(set) var artworkUpdateCount = 0
    private var reduceMotion = false
    private var dragOrigin: NSPoint?
    private var mouseDownEvent: NSEvent?
    private var isPointerPressed = false
    private var isDraggingArtwork = false
    private var didStartDrag = false
    private var currentDragFileURL: URL?
    private var previousDragFileURL: URL?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        if let previousDragFileURL {
            try? FileManager.default.removeItem(at: previousDragFileURL)
        }
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var effectiveBackingScaleFactor: CGFloat {
        let raw = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        return max(1.0, raw)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncBackingScale()
        needsDisplay = true
    }

    func update(
        image: CGImage,
        pngData: Data,
        hasTransparency: Bool = false,
        reduceMotion: Bool = PadrawMotion.systemReduceMotion
    ) {
        self.reduceMotion = reduceMotion
        syncBackingScale()

        let previousImage = self.image
        let isSameArtwork: Bool = if let previousImage {
            previousImage === image
                || (previousImage.width == image.width
                    && previousImage.height == image.height
                    && self.pngData == pngData
                    && self.imageHasTransparency == hasTransparency)
        } else {
            false
        }

        if isSameArtwork {
            self.image = image
            self.pngData = pngData
            return
        }

        let isArtworkChanged = previousImage != nil
        self.image = image
        self.pngData = pngData
        self.imageHasTransparency = hasTransparency
        self.artworkUpdateCount += 1

        if isArtworkChanged {
            addCrossfadeTransition(token: .control)
        }
        needsDisplay = true
    }

    override func resetCursorRects() {
        let dragRect = bounds.insetBy(dx: 8, dy: 8)
        if dragRect.width > 0, dragRect.height > 0 {
            addCursorRect(dragRect, cursor: isPointerPressed || isDraggingArtwork ? .closedHand : .openHand)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext, let image else { return }

        let targetRect = Self.aspectFitRect(
            for: CGSize(width: image.width, height: image.height),
            in: bounds.insetBy(dx: 8, dy: 8)
        )
        guard targetRect.width > 1, targetRect.height > 1 else { return }

        let clipPath = CGPath(
            roundedRect: targetRect,
            cornerWidth: Self.artworkCornerRadius,
            cornerHeight: Self.artworkCornerRadius,
            transform: nil
        )
        let alpha: CGFloat = isDraggingArtwork ? Self.draggingDimAlpha : 1.0

        context.saveGState()
        context.setAlpha(alpha)
        context.addPath(clipPath)
        context.clip()
        if imageHasTransparency {
            drawCheckerboard(in: targetRect, context: context)
        } else {
            context.setFillColor(NSColor(white: 0.11, alpha: 1).cgColor)
            context.fill(targetRect)
        }
        context.interpolationQuality = .high
        context.draw(image, in: targetRect)
        context.restoreGState()

        context.saveGState()
        context.addPath(clipPath)
        context.setStrokeColor(NSColor.white.withAlphaComponent(isDraggingArtwork ? 0.10 : 0.16).cgColor)
        context.setLineWidth(1)
        context.strokePath()
        context.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        guard bounds.insetBy(dx: 8, dy: 8).contains(localPoint) else {
            resetDragState()
            return
        }
        dragOrigin = localPoint
        mouseDownEvent = event
        didStartDrag = false
        isPointerPressed = true
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let dragOrigin, let image, !pngData.isEmpty else { return }
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - dragOrigin.x, current.y - dragOrigin.y) >= Self.dragThreshold else {
            return
        }
        didStartDrag = true
        setDraggingArtwork(true)
        NSCursor.closedHand.set()
        startDragSession(image: image, at: current, event: mouseDownEvent ?? event)
    }

    override func mouseUp(with event: NSEvent) {
        resetDragState()
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        resetDragState()
    }

    static func makeDragThumbnail(
        from image: CGImage,
        contentSize: NSSize,
        scale: CGFloat,
        hasTransparency: Bool
    ) -> (image: NSImage, paddedSize: NSSize) {
        let padding = dragShadowPadding
        let paddedSize = NSSize(
            width: contentSize.width + padding * 2,
            height: contentSize.height + padding * 2
        )
        let pixelScale = max(1.0, scale)
        let pixelWidth = max(1, Int((paddedSize.width * pixelScale).rounded()))
        let pixelHeight = max(1, Int((paddedSize.height * pixelScale).rounded()))

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (NSImage(cgImage: image, size: contentSize), contentSize)
        }

        context.scaleBy(x: pixelScale, y: pixelScale)
        let contentRect = CGRect(origin: CGPoint(x: padding, y: padding), size: contentSize)
        let roundedPath = CGPath(
            roundedRect: contentRect,
            cornerWidth: dragThumbnailCornerRadius,
            cornerHeight: dragThumbnailCornerRadius,
            transform: nil
        )

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -4),
            blur: 9,
            color: NSColor.black.withAlphaComponent(0.42).cgColor
        )
        context.addPath(roundedPath)
        context.setFillColor(
            hasTransparency
                ? NSColor(white: 0.14, alpha: 0.88).cgColor
                : NSColor(white: 0.08, alpha: 1.0).cgColor
        )
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(roundedPath)
        context.clip()
        context.interpolationQuality = .high
        context.draw(image, in: contentRect)
        context.restoreGState()

        context.saveGState()
        context.addPath(roundedPath)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
        context.setLineWidth(1)
        context.strokePath()
        context.restoreGState()

        guard let cgThumbnail = context.makeImage() else {
            return (NSImage(cgImage: image, size: contentSize), contentSize)
        }
        return (NSImage(cgImage: cgThumbnail, size: paddedSize), paddedSize)
    }

    private func resetDragState() {
        let wasPressedOrDragging = isPointerPressed || isDraggingArtwork
        dragOrigin = nil
        mouseDownEvent = nil
        didStartDrag = false
        isPointerPressed = false
        setDraggingArtwork(false)

        if wasPressedOrDragging {
            restoreIdleCursor()
        }
    }

    private func setDraggingArtwork(_ dragging: Bool) {
        guard isDraggingArtwork != dragging else { return }
        isDraggingArtwork = dragging
        addCrossfadeTransition(token: .micro)
        needsDisplay = true
    }

    private func restoreIdleCursor() {
        window?.invalidateCursorRects(for: self)
        guard let window else {
            NSCursor.arrow.set()
            return
        }
        let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let localPoint = convert(windowPoint, from: nil)
        if bounds.insetBy(dx: 8, dy: 8).contains(localPoint) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    func makeDragPasteboardItem(for image: CGImage) -> NSPasteboardItem {
        let pasteboardItem = NSPasteboardItem()
        if let fileURL = writeTemporaryPNG() {
            pasteboardItem.setString(fileURL.absoluteString, forType: .fileURL)
        }
        pasteboardItem.setData(pngData, forType: .png)

        let fullSize = NSSize(width: image.width, height: image.height)
        if let tiffData = NSImage(cgImage: image, size: fullSize).tiffRepresentation {
            pasteboardItem.setData(tiffData, forType: .tiff)
        }
        return pasteboardItem
    }

    private func startDragSession(image: CGImage, at point: NSPoint, event: NSEvent) {
        let pasteboardItem = makeDragPasteboardItem(for: image)
        let fullSize = NSSize(width: image.width, height: image.height)

        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        let thumbSize = Self.thumbnailSize(for: fullSize, maxSide: Self.maxDragThumbnailSide)
        let thumbnail = Self.makeDragThumbnail(
            from: image,
            contentSize: thumbSize,
            scale: effectiveBackingScaleFactor,
            hasTransparency: imageHasTransparency
        )
        let draggingFrame = NSRect(
            x: point.x - thumbnail.paddedSize.width / 2,
            y: point.y - thumbnail.paddedSize.height / 2,
            width: thumbnail.paddedSize.width,
            height: thumbnail.paddedSize.height
        )
        draggingItem.setDraggingFrame(draggingFrame, contents: thumbnail.image)
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    private func syncBackingScale() {
        layer?.contentsScale = effectiveBackingScaleFactor
    }

    private func addCrossfadeTransition(token: PadrawMotionToken) {
        guard let layer else { return }
        let duration = PadrawMotion.appKitDuration(for: token, reduceMotion: reduceMotion)
        guard duration > 0 else { return }
        let transition = CATransition()
        transition.type = .fade
        transition.duration = duration
        transition.timingFunction = PadrawMotion.appKitTimingFunction(for: token, reduceMotion: reduceMotion)
        layer.add(transition, forKey: "padraw.artworkCrossfade")
    }

    private func writeTemporaryPNG() -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Padraw-Drag-\(UUID().uuidString).png")
        do {
            try pngData.write(to: url, options: .atomic)
            if let olderURL = previousDragFileURL {
                try? FileManager.default.removeItem(at: olderURL)
            }
            previousDragFileURL = currentDragFileURL
            currentDragFileURL = url
            return url
        } catch {
            PadrawLog.stage.error("Failed to write temporary drag PNG: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func drawCheckerboard(in rect: NSRect, context: CGContext) {
        let tile: CGFloat = 10
        context.setFillColor(NSColor(white: 0.18, alpha: 1).cgColor)
        context.fill(rect)
        context.setFillColor(NSColor(white: 0.24, alpha: 1).cgColor)

        var row = 0
        var y = rect.minY
        while y < rect.maxY {
            var x = rect.minX + CGFloat(row % 2) * tile
            while x < rect.maxX {
                context.fill(CGRect(x: x, y: y, width: tile, height: tile))
                x += tile * 2
            }
            y += tile
            row += 1
        }
    }

    private static func aspectFitRect(for imageSize: CGSize, in bounds: NSRect) -> NSRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let width = floor(imageSize.width * scale)
        let height = floor(imageSize.height * scale)
        return NSRect(x: floor(bounds.midX - width / 2), y: floor(bounds.midY - height / 2), width: width, height: height)
    }

    private static func thumbnailSize(for imageSize: NSSize, maxSide: CGFloat) -> NSSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return NSSize(width: maxSide, height: maxSide) }
        let scale = min(maxSide / imageSize.width, maxSide / imageSize.height, 1)
        return NSSize(width: max(32, floor(imageSize.width * scale)), height: max(32, floor(imageSize.height * scale)))
    }
}
