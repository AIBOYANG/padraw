import CoreGraphics
import PadrawModels

nonisolated struct AutoCropResult: Sendable {
    let croppedImage: CGImage
    let wasCropped: Bool
}

nonisolated enum AutoCropScanner {
    static let colorTolerance: Int = 8
    static let cropPadding: Int = 32

    static func stripGuideBorder(from rendered: CGImage) throws -> CGImage {
        let margin = BlankSheetRenderer.borderStripMargin
        let strippedWidth = rendered.width - margin * 2
        let strippedHeight = rendered.height - margin * 2

        guard strippedWidth > 0, strippedHeight > 0 else {
            throw ImageStudioError.renderedImageTooSmall(
                width: rendered.width,
                height: rendered.height
            )
        }

        let innerRect = CGRect(
            x: margin,
            y: margin,
            width: strippedWidth,
            height: strippedHeight
        )
        guard let stripped = rendered.cropping(to: innerRect) else {
            throw ImageStudioError.imageCroppingFailed
        }
        return stripped
    }

    static func autoCrop(_ fullImage: CGImage, tone: SheetTone) throws -> AutoCropResult {
        let width = fullImage.width
        let height = fullImage.height
        guard width > 0, height > 0 else {
            return AutoCropResult(croppedImage: fullImage, wasCropped: false)
        }

        let pixels = try renderSRGBPixels(of: fullImage)
        let background = BlankSheetRenderer.backgroundColor(for: tone)

        guard let contentBounds = findNonBackgroundBounds(
            in: pixels,
            width: width,
            height: height,
            background: background,
            tolerance: colorTolerance
        ) else {
            return AutoCropResult(croppedImage: fullImage, wasCropped: false)
        }

        let cropMinX = max(0, contentBounds.minX - cropPadding)
        let cropMinY = max(0, contentBounds.minY - cropPadding)
        let cropMaxX = min(width - 1, contentBounds.maxX + cropPadding)
        let cropMaxY = min(height - 1, contentBounds.maxY + cropPadding)

        let cropWidth = cropMaxX - cropMinX + 1
        let cropHeight = cropMaxY - cropMinY + 1

        if cropWidth == width && cropHeight == height {
            return AutoCropResult(croppedImage: fullImage, wasCropped: false)
        }

        let cropRect = CGRect(x: cropMinX, y: cropMinY, width: cropWidth, height: cropHeight)
        guard let cropped = fullImage.cropping(to: cropRect) else {
            throw ImageStudioError.imageCroppingFailed
        }
        return AutoCropResult(croppedImage: cropped, wasCropped: true)
    }

    private struct PixelBounds {
        let minX: Int
        let maxX: Int
        let minY: Int
        let maxY: Int
    }

    private static func renderSRGBPixels(of image: CGImage) throws -> [UInt8] {
        let width = image.width
        let height = image.height
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: &buffer,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              )
        else {
            throw ImageStudioError.bitmapContextCreationFailed
        }

        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    private static func findNonBackgroundBounds(
        in pixels: [UInt8],
        width: Int,
        height: Int,
        background: RGBColor,
        tolerance: Int
    ) -> PixelBounds? {
        let bgR = Int(background.red)
        let bgG = Int(background.green)
        let bgB = Int(background.blue)

        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        pixels.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            let stride = width * 4

            for y in 0..<height {
                let rowOffset = y * stride
                for x in 0..<width {
                    let i = rowOffset + x * 4
                    let dr = abs(Int(base[i]) - bgR)
                    let dg = abs(Int(base[i + 1]) - bgG)
                    let db = abs(Int(base[i + 2]) - bgB)

                    if dr > tolerance || dg > tolerance || db > tolerance {
                        if x < minX { minX = x }
                        if x > maxX { maxX = x }
                        if y < minY { minY = y }
                        if y > maxY { maxY = y }
                    }
                }
            }
        }

        guard maxX >= minX, maxY >= minY else {
            return nil
        }
        return PixelBounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }
}
