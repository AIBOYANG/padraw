import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
public final class ClipboardVault {
    public static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    public static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    public nonisolated struct Snapshot: Sendable, Equatable {
        public nonisolated struct Representation: Sendable, Equatable {
            public let typeRawValue: String
            public let data: Data

            public init(typeRawValue: String, data: Data) {
                self.typeRawValue = typeRawValue
                self.data = data
            }
        }

        public nonisolated struct Item: Sendable, Equatable {
            public let representations: [Representation]

            public init(representations: [Representation]) {
                self.representations = representations
            }
        }

        public let items: [Item]

        public init(items: [Item] = []) {
            self.items = items
        }
    }

    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    public func hasImage() -> Bool {
        if pasteboard.availableType(from: [.png, .tiff]) != nil {
            return true
        }
        return pasteboard.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    public func readImage() -> CGImage? {
        if let pngData = pasteboard.data(forType: .png),
           let image = decodeCGImage(from: pngData) {
            return image
        }
        if let tiffData = pasteboard.data(forType: .tiff),
           let image = decodeCGImage(from: tiffData) {
            return image
        }
        if let nsImage = NSImage(pasteboard: pasteboard) {
            var proposedRect = CGRect(origin: .zero, size: nsImage.size)
            return nsImage.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil)
        }
        return nil
    }

    public func takeSnapshot() -> Snapshot {
        let items = (pasteboard.pasteboardItems ?? []).map { pasteboardItem in
            let representations: [Snapshot.Representation] = pasteboardItem.types.compactMap { type in
                guard let data = pasteboardItem.data(forType: type) else {
                    return nil
                }
                return Snapshot.Representation(typeRawValue: type.rawValue, data: data)
            }
            return Snapshot.Item(representations: representations)
        }
        return Snapshot(items: items)
    }

    public func writeFinishedPNG(_ png: Data) {
        pasteboard.clearContents()

        let item = NSPasteboardItem()
        item.setData(png, forType: .png)

        if let tiffData = encodeTIFF(fromPNG: png) {
            item.setData(tiffData, forType: .tiff)
        }

        pasteboard.writeObjects([item])
    }

    public func writeTransientData(_ data: Data, type: NSPasteboard.PasteboardType) {
        pasteboard.clearContents()

        let item = NSPasteboardItem()
        item.setData(data, forType: type)
        item.setData(Data(), forType: Self.transientType)
        item.setData(Data(), forType: Self.concealedType)

        pasteboard.writeObjects([item])
    }

    public func restore(_ snapshot: Snapshot) {
        pasteboard.clearContents()

        let restoredItems: [NSPasteboardItem] = snapshot.items.compactMap { savedItem in
            guard !savedItem.representations.isEmpty else {
                return nil
            }
            let item = NSPasteboardItem()
            for representation in savedItem.representations {
                item.setData(
                    representation.data,
                    forType: NSPasteboard.PasteboardType(representation.typeRawValue)
                )
            }
            return item
        }

        guard !restoredItems.isEmpty else {
            return
        }
        pasteboard.writeObjects(restoredItems)
    }

    private func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private func encodeTIFF(fromPNG pngData: Data) -> Data? {
        guard let cgImage = decodeCGImage(from: pngData) else {
            return nil
        }
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.tiff.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return mutableData as Data
    }
}
