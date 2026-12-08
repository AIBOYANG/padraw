import CoreGraphics
import Foundation
import ImageStudio
import PadrawModels
import Testing

@Suite("ImageStudio behavioral tests")
struct ImageStudioTests {
    // MARK: - Slice 1: Blank Sheet Generation & Guide Border

    @Test("Default blank sheet is 2000x1500 landscape with valid PNG and origin metadata")
    func defaultBlankSheetHasLandscapeDimensionsAndMetadata() throws {
        let prepared = try ImageStudio.prepareBlankSheet(tone: .warmGray)

        #expect(prepared.origin == .blankSheet)
        #expect(prepared.sheetTone == .warmGray)
        #expect(prepared.dispatchImage.width == 2000)
        #expect(prepared.dispatchImage.height == 1500)
        #expect(!prepared.dispatchPNG.isEmpty)

        let decoded = try ImageStudio.decodePNG(prepared.dispatchPNG)
        #expect(decoded.width == 2000)
        #expect(decoded.height == 1500)
    }

    @Test("All three sheet tones render distinct interiors and visible guide borders")
    func allThreeTonesHaveDistinctInteriorsAndVisibleGuideBorders() throws {
        let size = CGSize(width: 400, height: 300)
        let warm = try ImageStudio.prepareBlankSheet(tone: .warmGray, pixelSize: size)
        let white = try ImageStudio.prepareBlankSheet(tone: .pureWhite, pixelSize: size)
        let black = try ImageStudio.prepareBlankSheet(tone: .pureBlack, pixelSize: size)

        let warmCenter = try TestPixelBuffer(image: warm.dispatchImage).pixel(x: 200, y: 150)
        let whiteCenter = try TestPixelBuffer(image: white.dispatchImage).pixel(x: 200, y: 150)
        let blackCenter = try TestPixelBuffer(image: black.dispatchImage).pixel(x: 200, y: 150)

        // Pure white is (255, 255, 255), pure black is (0, 0, 0)
        #expect(whiteCenter == RGBAPixel(r: 255, g: 255, b: 255, a: 255))
        #expect(blackCenter == RGBAPixel(r: 0, g: 0, b: 0, a: 255))

        // Warm gray is light, subtly warm (R >= G >= B), and clearly distinct from pure white
        #expect(warmCenter.r >= warmCenter.g && warmCenter.g >= warmCenter.b)
        #expect(warmCenter.r >= 230 && warmCenter.r < 252)
        #expect(warmCenter.b < 248)
        #expect(warmCenter != whiteCenter)

        // Every tone has visible guide border pixels near all four edges (within outer 16px strip margin)
        for (tone, sheet) in [(SheetTone.warmGray, warm), (.pureWhite, white), (.pureBlack, black)] {
            let buffer = try TestPixelBuffer(image: sheet.dispatchImage)
            let center = buffer.pixel(x: 200, y: 150)

            let hasTopBorder = (0..<16).contains { y in
                buffer.pixel(x: 200, y: y).maxRGBDiff(from: center) >= 30
            }
            let hasBottomBorder = (284..<300).contains { y in
                buffer.pixel(x: 200, y: y).maxRGBDiff(from: center) >= 30
            }
            let hasLeftBorder = (0..<16).contains { x in
                buffer.pixel(x: x, y: 150).maxRGBDiff(from: center) >= 30
            }
            let hasRightBorder = (384..<400).contains { x in
                buffer.pixel(x: x, y: 150).maxRGBDiff(from: center) >= 30
            }

            #expect(hasTopBorder, "Missing visible top guide border for \(tone)")
            #expect(hasBottomBorder, "Missing visible bottom guide border for \(tone)")
            #expect(hasLeftBorder, "Missing visible left guide border for \(tone)")
            #expect(hasRightBorder, "Missing visible right guide border for \(tone)")
        }
    }

    @Test("Rejects non-positive, non-finite, or too-small blank sheet sizes")
    func rejectsInvalidBlankSheetSizes() {
        #expect(throws: ImageStudioError.self) {
            _ = try ImageStudio.prepareBlankSheet(tone: .warmGray, pixelSize: CGSize(width: 0, height: 100))
        }
        #expect(throws: ImageStudioError.self) {
            _ = try ImageStudio.prepareBlankSheet(tone: .pureWhite, pixelSize: CGSize(width: 30, height: 30))
        }
        #expect(throws: ImageStudioError.self) {
            _ = try ImageStudio.prepareBlankSheet(tone: .pureBlack, pixelSize: CGSize(width: CGFloat.nan, height: 200))
        }
        #expect(throws: ImageStudioError.self) {
            _ = try ImageStudio.prepareBlankSheet(tone: .pureBlack, pixelSize: CGSize(width: CGFloat.infinity, height: 200))
        }
    }

    // MARK: - Slice 2: Border Strip Round-Trip & Unmarked Blank Sheet Fallback

    @Test("Finalizing an unmarked blank sheet strips the guide border cleanly with zero residue for all tones")
    func finalizeUnmarkedBlankSheetStripsBorderWithZeroResidue() throws {
        let size = CGSize(width: 320, height: 240)

        for tone in SheetTone.allCases {
            let base = try ImageStudio.prepareBlankSheet(tone: tone, pixelSize: size)
            let expectedBackground = try TestPixelBuffer(image: base.dispatchImage).pixel(x: 160, y: 120)

            let artwork = try ImageStudio.finalize(rendered: base.dispatchImage, from: base)

            // Border stripped: strictly smaller than dispatched sheet, still non-zero
            #expect(artwork.fullImage.width < base.dispatchImage.width)
            #expect(artwork.fullImage.height < base.dispatchImage.height)
            #expect(artwork.fullImage.width > 0 && artwork.fullImage.height > 0)

            // Unmarked fallback: cropped matches full and cannot toggle crop
            #expect(artwork.croppedImage.width == artwork.fullImage.width)
            #expect(artwork.croppedImage.height == artwork.fullImage.height)
            #expect(artwork.canToggleCrop == false)

            // Every pixel in fullImage matches the clean sheet background (zero border residue)
            let fullBuffer = try TestPixelBuffer(image: artwork.fullImage)
            for y in 0..<fullBuffer.height {
                for x in 0..<fullBuffer.width {
                    let pixel = fullBuffer.pixel(x: x, y: y)
                    #expect(
                        pixel == expectedBackground,
                        "Border residue at (\(x), \(y)) for \(tone): got \(pixel), expected \(expectedBackground)"
                    )
                }
            }

            // Encoded PNGs round-trip cleanly
            let decodedFull = try ImageStudio.decodePNG(artwork.fullPNG)
            let decodedCropped = try ImageStudio.decodePNG(artwork.croppedPNG)
            #expect(decodedFull.width == artwork.fullImage.width)
            #expect(decodedFull.height == artwork.fullImage.height)
            #expect(decodedCropped.width == artwork.croppedImage.width)
            #expect(decodedCropped.height == artwork.croppedImage.height)
        }
    }

    // MARK: - Slice 3: Auto-Crop Bounds, Padding & Orientation Accuracy

    @Test("Auto-crops blank sheet around strokes with breathing padding for all three tones")
    func autoCropsStrokesWithPaddingAcrossAllTones() throws {
        let size = CGSize(width: 600, height: 400)
        let strokeRectTopLeft = CGRect(x: 120, y: 90, width: 50, height: 30)

        let toneInks: [(SheetTone, RGBAPixel)] = [
            (.warmGray, RGBAPixel(r: 20, g: 20, b: 20, a: 255)),
            (.pureWhite, RGBAPixel(r: 220, g: 40, b: 40, a: 255)),
            (.pureBlack, RGBAPixel(r: 240, g: 220, b: 60, a: 255)),
        ]

        for (tone, ink) in toneInks {
            let base = try ImageStudio.prepareBlankSheet(tone: tone, pixelSize: size)
            let rendered = try drawFilledRectTopLeft(strokeRectTopLeft, color: ink, onto: base.dispatchImage)
            let artwork = try ImageStudio.finalize(rendered: rendered, from: base)

            #expect(artwork.canToggleCrop == true, "Expected canToggleCrop == true for \(tone)")
            #expect(artwork.croppedImage.width < artwork.fullImage.width)
            #expect(artwork.croppedImage.height < artwork.fullImage.height)

            // Cropped image must include comfortable breathing padding beyond the 50x30 stroke
            #expect(artwork.croppedImage.width > 50)
            #expect(artwork.croppedImage.height > 30)
            #expect(artwork.croppedImage.width <= 50 + 128)
            #expect(artwork.croppedImage.height <= 30 + 128)

            // All 4 corners of croppedImage should be clean background (breathing padding exists on all sides)
            let croppedBuffer = try TestPixelBuffer(image: artwork.croppedImage)
            let expectedBg = try TestPixelBuffer(image: base.dispatchImage).pixel(x: 300, y: 200)
            #expect(croppedBuffer.pixel(x: 0, y: 0) == expectedBg)
            #expect(croppedBuffer.pixel(x: croppedBuffer.width - 1, y: 0) == expectedBg)
            #expect(croppedBuffer.pixel(x: 0, y: croppedBuffer.height - 1) == expectedBg)
            #expect(croppedBuffer.pixel(x: croppedBuffer.width - 1, y: croppedBuffer.height - 1) == expectedBg)

            // Exact count of ink pixels is preserved inside croppedImage (zero clipping, zero Y-flip miss)
            let inkCount = croppedBuffer.countPixels { $0.maxRGBDiff(from: ink) <= 2 }
            #expect(inkCount == 50 * 30, "Expected all 1500 ink pixels preserved for \(tone), got \(inkCount)")
        }
    }

    @Test("Auto-crop preserves exact pixel content for bottom-right asymmetric strokes (no Y-flip bug)")
    func autoCropHandlesBottomRightAsymmetricStroke() throws {
        let base = try ImageStudio.prepareBlankSheet(tone: .warmGray, pixelSize: CGSize(width: 500, height: 400))
        let ink = RGBAPixel(r: 10, g: 100, b: 220, a: 255)
        // Place stroke near bottom-right (well inside 24px border strip)
        let strokeRect = CGRect(x: 390, y: 310, width: 40, height: 25)
        let rendered = try drawFilledRectTopLeft(strokeRect, color: ink, onto: base.dispatchImage)

        let artwork = try ImageStudio.finalize(rendered: rendered, from: base)

        #expect(artwork.canToggleCrop == true)
        let croppedBuffer = try TestPixelBuffer(image: artwork.croppedImage)
        let inkCount = croppedBuffer.countPixels { $0.maxRGBDiff(from: ink) <= 2 }
        #expect(inkCount == 40 * 25)
    }

    @Test("Auto-crop clamps padding safely at canvas edges and sets canToggleCrop false when strokes span full sheet")
    func autoCropClampsAtEdgesAndDisablesToggleWhenFullSpan() throws {
        let base = try ImageStudio.prepareBlankSheet(tone: .pureWhite, pixelSize: CGSize(width: 400, height: 300))
        let ink = RGBAPixel(r: 0, g: 0, b: 0, a: 255)

        // Draw near top-left edge AND near bottom-right edge (inside the 24px border strip)
        var rendered = try drawFilledRectTopLeft(CGRect(x: 26, y: 26, width: 20, height: 20), color: ink, onto: base.dispatchImage)
        rendered = try drawFilledRectTopLeft(CGRect(x: 354, y: 254, width: 20, height: 20), color: ink, onto: rendered)

        let artwork = try ImageStudio.finalize(rendered: rendered, from: base)

        #expect(artwork.croppedImage.width == artwork.fullImage.width)
        #expect(artwork.croppedImage.height == artwork.fullImage.height)
        #expect(artwork.canToggleCrop == false)
    }

    @Test("Auto-crop ignores subtle color rounding jitter on blank sheets")
    func autoCropIgnoresSubtleColorJitter() throws {
        let base = try ImageStudio.prepareBlankSheet(tone: .warmGray, pixelSize: CGSize(width: 320, height: 240))
        let centerBg = try TestPixelBuffer(image: base.dispatchImage).pixel(x: 160, y: 120)
        // Jitter by 2 RGB units — within compression/ColorSync tolerance
        let jittered = RGBAPixel(
            r: UInt8(Int(centerBg.r) - 2),
            g: UInt8(Int(centerBg.g) - 1),
            b: UInt8(Int(centerBg.b) + 2),
            a: 255
        )
        let rendered = try drawFilledRectTopLeft(CGRect(x: 100, y: 100, width: 40, height: 40), color: jittered, onto: base.dispatchImage)

        let artwork = try ImageStudio.finalize(rendered: rendered, from: base)

        #expect(artwork.canToggleCrop == false)
        #expect(artwork.croppedImage.width == artwork.fullImage.width)
        #expect(artwork.croppedImage.height == artwork.fullImage.height)
    }

    // MARK: - Slice 4: Resume Sketch (补两笔) Full-Dimension Preservation

    @Test("Blank sheet resumeBase preserves full original dimensions, fresh guide border, and strokes across resume rounds")
    func blankSheetResumeBasePreservesFullCanvasAndStrokesAcrossRounds() throws {
        let originalSize = CGSize(width: 600, height: 400)
        let base1 = try ImageStudio.prepareBlankSheet(tone: .warmGray, pixelSize: originalSize)

        let stroke1Ink = RGBAPixel(r: 20, g: 30, b: 180, a: 255)
        let stroke1Rect = CGRect(x: 100, y: 80, width: 40, height: 30)
        let rendered1 = try drawFilledRectTopLeft(stroke1Rect, color: stroke1Ink, onto: base1.dispatchImage)

        let artwork1 = try ImageStudio.finalize(rendered: rendered1, from: base1)
        #expect(artwork1.canToggleCrop == true)

        // resumeBase must preserve exact original 600x400 size (never shrunk to cropped size)
        let resume = artwork1.resumeBase
        #expect(resume.origin == .blankSheet)
        #expect(resume.sheetTone == .warmGray)
        #expect(resume.dispatchImage.width == 600)
        #expect(resume.dispatchImage.height == 400)

        let decodedResume = try ImageStudio.decodePNG(resume.dispatchPNG)
        #expect(decodedResume.width == 600)
        #expect(decodedResume.height == 400)

        // resumeBase must have fresh visible guide border on all 4 sides AND preserve stroke 1 at its exact coordinates
        let resumeBuffer = try TestPixelBuffer(image: resume.dispatchImage)
        let bg = resumeBuffer.pixel(x: 300, y: 200)
        #expect((0..<16).contains { resumeBuffer.pixel(x: 300, y: $0).maxRGBDiff(from: bg) >= 30 })
        #expect((384..<400).contains { resumeBuffer.pixel(x: 300, y: $0).maxRGBDiff(from: bg) >= 30 })
        #expect((0..<16).contains { resumeBuffer.pixel(x: $0, y: 200).maxRGBDiff(from: bg) >= 30 })
        #expect((584..<600).contains { resumeBuffer.pixel(x: $0, y: 200).maxRGBDiff(from: bg) >= 30 })
        #expect(resumeBuffer.pixel(x: 115, y: 95).maxRGBDiff(from: stroke1Ink) <= 2)

        // Round 2 ("补两笔"): draw a second stroke in bottom-right and finalize again
        let stroke2Ink = RGBAPixel(r: 200, g: 40, b: 40, a: 255)
        let stroke2Rect = CGRect(x: 420, y: 290, width: 35, height: 25)
        let rendered2 = try drawFilledRectTopLeft(stroke2Rect, color: stroke2Ink, onto: resume.dispatchImage)

        let artwork2 = try ImageStudio.finalize(rendered: rendered2, from: resume)
        #expect(artwork2.fullImage.width == artwork1.fullImage.width)
        #expect(artwork2.fullImage.height == artwork1.fullImage.height)
        #expect(artwork2.resumeBase.dispatchImage.width == 600)
        #expect(artwork2.resumeBase.dispatchImage.height == 400)
        #expect(artwork2.canToggleCrop == true)

        let cropped2Buffer = try TestPixelBuffer(image: artwork2.croppedImage)
        #expect(cropped2Buffer.countPixels { $0.maxRGBDiff(from: stroke1Ink) <= 2 } == 40 * 30)
        #expect(cropped2Buffer.countPixels { $0.maxRGBDiff(from: stroke2Ink) <= 2 } == 35 * 25)
    }

    // MARK: - Slice 5: External Images (Region Capture & Clipboard Image)

    @Test("External images preserve exact dimensions and edge pixels with zero border stripping or auto-crop")
    func externalImagesPreserveDimensionsAndSkipAutoCrop() throws {
        let externalOrigins: [SketchOrigin] = [.regionCapture, .clipboardImage]

        for origin in externalOrigins {
            // Mostly pure-white image with a small centered mark AND distinct corner pixels
            let cornerColor = RGBAPixel(r: 255, g: 0, b: 128, a: 255)
            let baseWhite = try makeSolidImage(width: 240, height: 180, color: RGBAPixel(r: 255, g: 255, b: 255, a: 255))
            var source = try drawFilledRectTopLeft(CGRect(x: 0, y: 0, width: 4, height: 4), color: cornerColor, onto: baseWhite)
            source = try drawFilledRectTopLeft(CGRect(x: 236, y: 176, width: 4, height: 4), color: cornerColor, onto: source)

            let prepared = try ImageStudio.prepareExternalImage(source, origin: origin)
            #expect(prepared.origin == origin)
            #expect(prepared.sheetTone == nil)
            #expect(prepared.dispatchImage.width == 240)
            #expect(prepared.dispatchImage.height == 180)
            #expect(try TestPixelBuffer(image: prepared.dispatchImage).pixel(x: 0, y: 0) == cornerColor)

            // Simulate user adding a small annotation in the center
            let annotationInk = RGBAPixel(r: 220, g: 20, b: 20, a: 255)
            let annotated = try drawFilledRectTopLeft(
                CGRect(x: 110, y: 80, width: 20, height: 20),
                color: annotationInk,
                onto: prepared.dispatchImage
            )

            let artwork = try ImageStudio.finalize(rendered: annotated, from: prepared)

            #expect(artwork.canToggleCrop == false)
            #expect(artwork.fullImage.width == 240)
            #expect(artwork.fullImage.height == 180)
            #expect(artwork.croppedImage.width == 240)
            #expect(artwork.croppedImage.height == 180)
            #expect(artwork.resumeBase.origin == origin)
            #expect(artwork.resumeBase.sheetTone == nil)
            #expect(artwork.resumeBase.dispatchImage.width == 240)
            #expect(artwork.resumeBase.dispatchImage.height == 180)

            let croppedBuffer = try TestPixelBuffer(image: artwork.croppedImage)
            #expect(croppedBuffer.pixel(x: 0, y: 0) == cornerColor)
            #expect(croppedBuffer.pixel(x: 239, y: 179) == cornerColor)
            #expect(croppedBuffer.pixel(x: 115, y: 85) == annotationInk)
        }
    }

    @Test("Small external images (smaller than blank-sheet border margin) finalize without error")
    func smallExternalImageFinalizesWithoutBorderStripping() throws {
        let tiny = try makeSolidImage(width: 20, height: 16, color: RGBAPixel(r: 40, g: 160, b: 200, a: 255))
        let prepared = try ImageStudio.prepareExternalImage(tiny, origin: .clipboardImage)
        let artwork = try ImageStudio.finalize(rendered: tiny, from: prepared)

        #expect(artwork.croppedImage.width == 20)
        #expect(artwork.croppedImage.height == 16)
        #expect(artwork.fullImage.width == 20)
        #expect(artwork.fullImage.height == 16)
        #expect(artwork.canToggleCrop == false)
    }

    @Test("prepareExternalImage rejects blankSheet origin")
    func prepareExternalImageRejectsBlankSheetOrigin() throws {
        let sample = try makeSolidImage(width: 100, height: 100, color: RGBAPixel(r: 128, g: 128, b: 128, a: 255))
        #expect(throws: ImageStudioError.invalidOriginForExternalImage(.blankSheet)) {
            _ = try ImageStudio.prepareExternalImage(sample, origin: .blankSheet)
        }
    }

    // MARK: - Slice 6: Error Paths, Subtle Tone Contrast & Off-MainActor Concurrency

    @Test("Pure white ink on warmGray blank sheet is detected and auto-cropped")
    func pureWhiteInkOnWarmGrayIsDetectedByAutoCrop() throws {
        let base = try ImageStudio.prepareBlankSheet(tone: .warmGray, pixelSize: CGSize(width: 400, height: 300))
        let pureWhiteInk = RGBAPixel(r: 255, g: 255, b: 255, a: 255)
        let rendered = try drawFilledRectTopLeft(CGRect(x: 150, y: 120, width: 30, height: 20), color: pureWhiteInk, onto: base.dispatchImage)

        let artwork = try ImageStudio.finalize(rendered: rendered, from: base)

        #expect(artwork.canToggleCrop == true)
        #expect(artwork.croppedImage.width < artwork.fullImage.width)
        #expect(artwork.croppedImage.height < artwork.fullImage.height)
    }

    @Test("Throws explicit errors on invalid PNG data, missing sheetTone, and undersized blank-sheet renders")
    func errorPathsThrowExpectedImageStudioErrors() throws {
        #expect(throws: ImageStudioError.pngDecodingFailed) {
            _ = try ImageStudio.decodePNG(Data("not a png".utf8))
        }

        let tiny = try makeSolidImage(width: 30, height: 30, color: RGBAPixel(r: 255, g: 255, b: 255, a: 255))
        let validBase = try ImageStudio.prepareBlankSheet(tone: .pureWhite, pixelSize: CGSize(width: 200, height: 150))
        #expect(throws: ImageStudioError.renderedImageTooSmall(width: 30, height: 30)) {
            _ = try ImageStudio.finalize(rendered: tiny, from: validBase)
        }

        let missingToneBase = PreparedBaseImage(
            dispatchPNG: validBase.dispatchPNG,
            dispatchImage: validBase.dispatchImage,
            origin: .blankSheet,
            sheetTone: nil
        )
        #expect(throws: ImageStudioError.missingSheetTone) {
            _ = try ImageStudio.finalize(rendered: validBase.dispatchImage, from: missingToneBase)
        }
    }

    @Test("Stroke placed just inside visible guide border survives border stripping and auto-crop")
    func strokeJustInsideVisibleGuideBorderSurvivesStripAndAutoCrop() throws {
        let base = try ImageStudio.prepareBlankSheet(tone: .warmGray, pixelSize: CGSize(width: 400, height: 300))
        let ink = RGBAPixel(r: 20, g: 120, b: 220, a: 255)
        // 18px from top-left edge is strictly inside the visible guide border (inner edge ~14.5px)
        let nearEdgeStroke = CGRect(x: 18, y: 18, width: 12, height: 12)
        let rendered = try drawFilledRectTopLeft(nearEdgeStroke, color: ink, onto: base.dispatchImage)

        let artwork = try ImageStudio.finalize(rendered: rendered, from: base)

        #expect(artwork.canToggleCrop == true)
        #expect(artwork.activeImage(cropped: true).width == artwork.croppedImage.width)
        #expect(artwork.activeImage(cropped: false).width == artwork.fullImage.width)
        #expect(artwork.activePNG(cropped: true) == artwork.croppedPNG)
        #expect(artwork.activePNG(cropped: false) == artwork.fullPNG)

        let fullBuffer = try TestPixelBuffer(image: artwork.fullImage)
        let croppedBuffer = try TestPixelBuffer(image: artwork.croppedImage)
        #expect(fullBuffer.countPixels { $0.maxRGBDiff(from: ink) <= 2 } == 12 * 12)
        #expect(croppedBuffer.countPixels { $0.maxRGBDiff(from: ink) <= 2 } == 12 * 12)
    }

    @Test("ImageStudio runs cleanly off the MainActor as nonisolated Sendable API")
    func imageStudioRunsOffMainActor() async throws {
        let artwork = try await Task.detached(priority: .userInitiated) {
            let base = try ImageStudio.prepareBlankSheet(tone: .pureBlack, pixelSize: CGSize(width: 300, height: 200))
            return try ImageStudio.finalize(rendered: base.dispatchImage, from: base)
        }.value

        #expect(artwork.canToggleCrop == false)
        #expect(artwork.resumeBase.dispatchImage.width == 300)
        #expect(artwork.resumeBase.dispatchImage.height == 200)
    }
}

// MARK: - Test Pixel Inspection & Drawing Helpers

private struct RGBAPixel: Equatable {
    let r: UInt8
    let g: UInt8
    let b: UInt8
    let a: UInt8

    func maxRGBDiff(from other: RGBAPixel) -> Int {
        max(
            abs(Int(r) - Int(other.r)),
            max(abs(Int(g) - Int(other.g)), abs(Int(b) - Int(other.b)))
        )
    }
}

private struct TestPixelBuffer {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(image: CGImage) throws {
        self.width = image.width
        self.height = image.height
        let bytesPerRow = width * 4
        var data = [UInt8](repeating: 0, count: bytesPerRow * height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: &data,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              )
        else {
            throw TestHelperError.contextCreationFailed
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.bytes = data
    }

    func pixel(x: Int, y: Int) -> RGBAPixel {
        let offset = (y * width + x) * 4
        return RGBAPixel(
            r: bytes[offset],
            g: bytes[offset + 1],
            b: bytes[offset + 2],
            a: bytes[offset + 3]
        )
    }

    func countPixels(where predicate: (RGBAPixel) -> Bool) -> Int {
        var count = 0
        for y in 0..<height {
            for x in 0..<width {
                if predicate(pixel(x: x, y: y)) {
                    count += 1
                }
            }
        }
        return count
    }
}

private func drawFilledRectTopLeft(
    _ topLeftRect: CGRect,
    color: RGBAPixel,
    onto baseImage: CGImage
) throws -> CGImage {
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
        throw TestHelperError.contextCreationFailed
    }

    context.draw(baseImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    // Convert top-left pixel rect into CGContext's bottom-left coordinates
    let cgRect = CGRect(
        x: topLeftRect.origin.x,
        y: CGFloat(height) - topLeftRect.origin.y - topLeftRect.height,
        width: topLeftRect.width,
        height: topLeftRect.height
    )
    context.setFillColor(
        CGColor(
            srgbRed: CGFloat(color.r) / 255.0,
            green: CGFloat(color.g) / 255.0,
            blue: CGFloat(color.b) / 255.0,
            alpha: CGFloat(color.a) / 255.0
        )
    )
    context.fill(cgRect)

    guard let result = context.makeImage() else {
        throw TestHelperError.contextCreationFailed
    }
    return result
}

private func makeSolidImage(width: Int, height: Int, color: RGBAPixel) throws -> CGImage {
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
        throw TestHelperError.contextCreationFailed
    }
    context.setFillColor(
        CGColor(
            srgbRed: CGFloat(color.r) / 255.0,
            green: CGFloat(color.g) / 255.0,
            blue: CGFloat(color.b) / 255.0,
            alpha: CGFloat(color.a) / 255.0
        )
    )
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    guard let image = context.makeImage() else {
        throw TestHelperError.contextCreationFailed
    }
    return image
}

private enum TestHelperError: Error {
    case contextCreationFailed
}
