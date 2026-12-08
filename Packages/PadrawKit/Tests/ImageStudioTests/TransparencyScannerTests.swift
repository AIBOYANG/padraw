import CoreGraphics
import Foundation
@testable import ImageStudio
import PadrawModels
import Testing

@Suite("TransparencyScanner & FinishedArtwork transparency metadata")
struct TransparencyScannerTests {
    private static func makeCGImage(
        width: Int = 24,
        height: Int = 24,
        bitmapInfo: CGBitmapInfo,
        bitsPerComponent: Int = 8,
        fillAlpha: CGFloat = 1.0,
        clearCornerPixel: Bool = false
    ) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: bitsPerComponent,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: bitmapInfo.rawValue
            )
        )
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 0.25, green: 0.55, blue: 0.85, alpha: fillAlpha)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if clearCornerPixel {
            context.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return try #require(context.makeImage())
    }

    @Test("Detects meaningful transparency accurately across opaque RGB, opaque RGBA, BGRA, semi-transparent, and 16-bit/float images")
    func transparencyDetectionDistinguishesOpaqueFromTransparent() throws {
        let opaqueRGB = try Self.makeCGImage(
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            fillAlpha: 1.0
        )
        #expect(ImageStudio.hasMeaningfulTransparency(opaqueRGB) == false)

        let opaqueRGBA = try Self.makeCGImage(
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            fillAlpha: 1.0
        )
        #expect(ImageStudio.hasMeaningfulTransparency(opaqueRGBA) == false)

        let cornerTransparentRGBA = try Self.makeCGImage(
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            fillAlpha: 1.0,
            clearCornerPixel: true
        )
        #expect(ImageStudio.hasMeaningfulTransparency(cornerTransparentRGBA) == true)

        let semiTransparentRGBA = try Self.makeCGImage(
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            fillAlpha: 0.6
        )
        #expect(ImageStudio.hasMeaningfulTransparency(semiTransparentRGBA) == true)

        let bgraInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
            .union(.byteOrder32Little)
        let opaqueBGRA = try Self.makeCGImage(bitmapInfo: bgraInfo, fillAlpha: 1.0)
        #expect(ImageStudio.hasMeaningfulTransparency(opaqueBGRA) == false)

        let transparentBGRA = try Self.makeCGImage(
            bitmapInfo: bgraInfo,
            fillAlpha: 1.0,
            clearCornerPixel: true
        )
        #expect(ImageStudio.hasMeaningfulTransparency(transparentBGRA) == true)

        let opaque16 = try Self.makeCGImage(
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                .union(.byteOrder16Little),
            bitsPerComponent: 16,
            fillAlpha: 1.0
        )
        #expect(ImageStudio.hasMeaningfulTransparency(opaque16) == false)

        let transparent16 = try Self.makeCGImage(
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                .union(.byteOrder16Little),
            bitsPerComponent: 16,
            fillAlpha: 0.5
        )
        #expect(ImageStudio.hasMeaningfulTransparency(transparent16) == true)

        let large16SinglePixel = try Self.makeCGImage(
            width: 1024,
            height: 1024,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                .union(.byteOrder16Little),
            bitsPerComponent: 16,
            fillAlpha: 1.0,
            clearCornerPixel: true
        )
        #expect(ImageStudio.hasMeaningfulTransparency(large16SinglePixel) == true)

        let largeFloatSinglePixel = try Self.makeCGImage(
            width: 1024,
            height: 1024,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                .union(.floatComponents),
            bitsPerComponent: 32,
            fillAlpha: 1.0,
            clearCornerPixel: true
        )
        #expect(ImageStudio.hasMeaningfulTransparency(largeFloatSinglePixel) == true)
    }

    @Test("ImageStudio.finalize marks blank sheets opaque and scans external images once at finalization")
    func finishedArtworkPropagatesTransparencyFlag() throws {
        let blankBase = try ImageStudio.prepareBlankSheet(tone: .pureWhite, pixelSize: CGSize(width: 120, height: 80))
        let blankArtwork = try ImageStudio.finalize(rendered: blankBase.dispatchImage, from: blankBase)
        #expect(blankArtwork.hasTransparency == false)

        let opaqueImage = try Self.makeCGImage(
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            fillAlpha: 1.0
        )
        let opaqueBase = try ImageStudio.prepareExternalImage(opaqueImage, origin: .clipboardImage)
        let opaqueArtwork = try ImageStudio.finalize(rendered: opaqueImage, from: opaqueBase)
        #expect(opaqueArtwork.hasTransparency == false)

        let transparentImage = try Self.makeCGImage(
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            fillAlpha: 1.0,
            clearCornerPixel: true
        )
        let transparentBase = try ImageStudio.prepareExternalImage(transparentImage, origin: .clipboardImage)
        let transparentArtwork = try ImageStudio.finalize(rendered: transparentImage, from: transparentBase)
        #expect(transparentArtwork.hasTransparency == true)
    }
}
