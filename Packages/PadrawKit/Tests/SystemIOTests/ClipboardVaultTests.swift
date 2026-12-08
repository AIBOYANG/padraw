import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SystemIO
import Testing
import UniformTypeIdentifiers

@Suite("ClipboardVault")
struct ClipboardVaultTests {
    @Test("Reports no image on empty and text-only pasteboards")
    func reportsNoImageForEmptyAndTextOnly() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let vault = ClipboardVault(pasteboard: pasteboard)
        #expect(vault.hasImage() == false)
        #expect(vault.readImage() == nil)

        pasteboard.clearContents()
        pasteboard.setString("plain text note", forType: .string)

        #expect(vault.hasImage() == false)
        #expect(vault.readImage() == nil)
    }

    @Test("Detects and reads PNG image from pasteboard")
    func detectsAndReadsPNGImage() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let png = try makeTestPNGData(width: 24, height: 16)
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)

        let vault = ClipboardVault(pasteboard: pasteboard)
        #expect(vault.hasImage() == true)

        let image = try #require(vault.readImage())
        #expect(image.width == 24)
        #expect(image.height == 16)
    }

    @Test("Detects and reads TIFF image from pasteboard")
    func detectsAndReadsTIFFImage() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let tiff = try makeTestTIFFData(width: 18, height: 12)
        pasteboard.clearContents()
        pasteboard.setData(tiff, forType: .tiff)

        let vault = ClipboardVault(pasteboard: pasteboard)
        #expect(vault.hasImage() == true)

        let image = try #require(vault.readImage())
        #expect(image.width == 18)
        #expect(image.height == 12)
    }

    @Test("Writes finished PNG with both PNG and TIFF representations")
    func writesFinishedPNGWithDualRepresentations() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        pasteboard.clearContents()
        pasteboard.setString("old text", forType: .string)

        let vault = ClipboardVault(pasteboard: pasteboard)
        let png = try makeTestPNGData(width: 32, height: 20)
        vault.writeFinishedPNG(png)

        #expect(pasteboard.string(forType: .string) == nil)
        #expect(pasteboard.data(forType: .png) == png)
        #expect(pasteboard.data(forType: .tiff) != nil)
        #expect(vault.hasImage() == true)

        let image = try #require(vault.readImage())
        #expect(image.width == 32)
        #expect(image.height == 20)
    }

    @Test("Snapshots and losslessly restores multi-item and multi-type pasteboard contents")
    func snapshotsAndRestoresMultiItemMultiTypeContents() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let customType = NSPasteboard.PasteboardType("com.padraw.test.custom")
        let htmlBytes = Data("<b>hello</b>".utf8)
        let customBytes = Data([0xDE, 0xAD, 0xBE, 0xEF])

        let firstItem = NSPasteboardItem()
        firstItem.setString("first item text", forType: .string)
        firstItem.setData(htmlBytes, forType: .html)

        let secondItem = NSPasteboardItem()
        secondItem.setString("second item text", forType: .string)
        secondItem.setData(customBytes, forType: customType)

        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([firstItem, secondItem]))

        let vault = ClipboardVault(pasteboard: pasteboard)
        let snapshot = vault.takeSnapshot()

        let finishedPNG = try makeTestPNGData(width: 10, height: 10)
        vault.writeFinishedPNG(finishedPNG)
        #expect(pasteboard.pasteboardItems?.count == 1)
        #expect(pasteboard.string(forType: .string) == nil)

        vault.restore(snapshot)

        let restoredItems = try #require(pasteboard.pasteboardItems)
        #expect(restoredItems.count == 2)
        #expect(restoredItems[0].string(forType: .string) == "first item text")
        #expect(restoredItems[0].data(forType: .html) == htmlBytes)
        #expect(restoredItems[1].string(forType: .string) == "second item text")
        #expect(restoredItems[1].data(forType: customType) == customBytes)
        #expect(pasteboard.data(forType: .png) == nil)
    }

    @Test("Restoring an empty snapshot clears the pasteboard cleanly")
    func restoresEmptySnapshotCleanly() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let vault = ClipboardVault(pasteboard: pasteboard)
        let emptySnapshot = vault.takeSnapshot()

        let png = try makeTestPNGData(width: 8, height: 8)
        vault.writeFinishedPNG(png)
        #expect(vault.hasImage() == true)

        vault.restore(emptySnapshot)

        #expect(vault.hasImage() == false)
        #expect((pasteboard.pasteboardItems ?? []).isEmpty)
    }

    @Test("hasImage inspects pasteboard types without realizing lazy NSPasteboardItemDataProvider data")
    func hasImageDoesNotMaterializePromisedData() throws {
        final class CountingProvider: NSObject, NSPasteboardItemDataProvider {
            let pngData: Data
            var provideCallCount = 0

            init(pngData: Data) {
                self.pngData = pngData
            }

            func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
                provideCallCount += 1
                item.setData(pngData, forType: type)
            }
        }

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let png = try makeTestPNGData(width: 12, height: 12)
        let provider = CountingProvider(pngData: png)
        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.png])
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([item]))

        let vault = ClipboardVault(pasteboard: pasteboard)
        #expect(vault.hasImage() == true)
        #expect(provider.provideCallCount == 0)

        let image = try #require(vault.readImage())
        #expect(image.width == 12)
        #expect(provider.provideCallCount == 1)
    }

    @Test("Writes transient data with transient and concealed pasteboard markers")
    func writesTransientDataWithMarkers() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let vault = ClipboardVault(pasteboard: pasteboard)
        let payload = Data("internal-relay".utf8)
        vault.writeTransientData(payload, type: .string)

        let item = try #require(pasteboard.pasteboardItems?.first)
        #expect(item.data(forType: .string) == payload)
        #expect(item.types.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")))
        #expect(item.types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")))
    }
}

private func makeTestCGImage(width: Int, height: Int) throws -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = try #require(
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1.0)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
}

private func makeTestPNGData(width: Int, height: Int) throws -> Data {
    let image = try makeTestCGImage(width: width, height: height)
    let data = NSMutableData()
    let destination = try #require(
        CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    )
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

private func makeTestTIFFData(width: Int, height: Int) throws -> Data {
    let image = try makeTestCGImage(width: width, height: height)
    let data = NSMutableData()
    let destination = try #require(
        CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 1, nil)
    )
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}
