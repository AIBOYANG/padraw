import CoreGraphics
import PadrawModels

nonisolated struct RGBColor: Sendable, Equatable {
    let red: UInt8
    let green: UInt8
    let blue: UInt8

    var cgColor: CGColor {
        CGColor(
            srgbRed: CGFloat(red) / 255.0,
            green: CGFloat(green) / 255.0,
            blue: CGFloat(blue) / 255.0,
            alpha: 1.0
        )
    }
}

nonisolated enum BlankSheetRenderer {
    static let borderStripMargin: Int = 16
    static let borderLineWidth: CGFloat = 3
    private static let borderInnerSafetyMargin: CGFloat = 1.5
    static let borderInset: CGFloat = CGFloat(borderStripMargin) - borderLineWidth / 2 - borderInnerSafetyMargin

    static func backgroundColor(for tone: SheetTone) -> RGBColor {
        let rgb = tone.backgroundRGB
        return RGBColor(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    static func guideBorderColor(for tone: SheetTone) -> RGBColor {
        switch tone {
        case .warmGray:
            RGBColor(red: 170, green: 168, blue: 162)
        case .pureWhite:
            RGBColor(red: 180, green: 180, blue: 180)
        case .pureBlack:
            RGBColor(red: 92, green: 92, blue: 92)
        }
    }

    static func renderBlankSheet(tone: SheetTone, pixelSize: CGSize) throws -> CGImage {
        let minimumDimension = borderStripMargin * 2 + 1

        guard pixelSize.width.isFinite,
              pixelSize.height.isFinite,
              pixelSize.width > 0,
              pixelSize.height > 0,
              pixelSize.width <= 32_768,
              pixelSize.height <= 32_768
        else {
            throw ImageStudioError.invalidCanvasSize(width: 0, height: 0)
        }

        let width = Int(pixelSize.width.rounded())
        let height = Int(pixelSize.height.rounded())
        guard width >= minimumDimension, height >= minimumDimension else {
            throw ImageStudioError.invalidCanvasSize(width: width, height: height)
        }

        let context = try makeSRGBContext(width: width, height: height)
        let fullRect = CGRect(x: 0, y: 0, width: width, height: height)

        context.setFillColor(backgroundColor(for: tone).cgColor)
        context.fill(fullRect)

        drawGuideBorder(in: context, width: width, height: height, tone: tone)

        guard let image = context.makeImage() else {
            throw ImageStudioError.bitmapContextCreationFailed
        }
        return image
    }

    static func frameWithGuideBorder(_ fullImage: CGImage, tone: SheetTone) throws -> CGImage {
        let width = fullImage.width + borderStripMargin * 2
        let height = fullImage.height + borderStripMargin * 2
        let context = try makeSRGBContext(width: width, height: height)

        context.setFillColor(backgroundColor(for: tone).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let innerRect = CGRect(
            x: borderStripMargin,
            y: borderStripMargin,
            width: fullImage.width,
            height: fullImage.height
        )
        context.draw(fullImage, in: innerRect)

        drawGuideBorder(in: context, width: width, height: height, tone: tone)

        guard let image = context.makeImage() else {
            throw ImageStudioError.bitmapContextCreationFailed
        }
        return image
    }

    static func drawGuideBorder(in context: CGContext, width: Int, height: Int, tone: SheetTone) {
        let borderRect = CGRect(
            x: borderInset,
            y: borderInset,
            width: CGFloat(width) - borderInset * 2,
            height: CGFloat(height) - borderInset * 2
        )

        context.saveGState()
        context.setStrokeColor(guideBorderColor(for: tone).cgColor)
        context.setLineWidth(borderLineWidth)
        context.setShouldAntialias(false)
        context.stroke(borderRect)
        context.restoreGState()
    }

    static func makeSRGBContext(width: Int, height: Int) throws -> CGContext {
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
            throw ImageStudioError.bitmapContextCreationFailed
        }
        return context
    }
}
