import CoreGraphics
import Foundation

nonisolated enum TransparencyScanner {
    private static let transparencyThreshold: UInt8 = 252
    private static let fallbackStripHeight = 64

    static func hasMeaningfulTransparency(_ image: CGImage) -> Bool {
        guard image.width > 0, image.height > 0 else { return false }

        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        case .premultipliedFirst, .premultipliedLast, .first, .last, .alphaOnly:
            break
        @unknown default:
            break
        }

        if let fastResult = scanStandard8BitAlphaChannel(image) {
            return fastResult
        }
        return scanViaFullResolutionAlphaStrips(image)
    }

    private static func scanStandard8BitAlphaChannel(_ image: CGImage) -> Bool? {
        let bitmapInfo = image.bitmapInfo
        guard !bitmapInfo.contains(.floatComponents),
              image.bitsPerComponent == 8,
              image.bitsPerPixel == 32,
              let cfData = image.dataProvider?.data else {
            return nil
        }

        let byteOrder = bitmapInfo.intersection(.byteOrderMask)
        let alphaOffset: Int
        switch (image.alphaInfo, byteOrder) {
        case (.premultipliedLast, .byteOrderDefault),
             (.premultipliedLast, .byteOrder32Big),
             (.last, .byteOrderDefault),
             (.last, .byteOrder32Big),
             (.premultipliedFirst, .byteOrder32Little),
             (.first, .byteOrder32Little):
            alphaOffset = 3
        case (.premultipliedFirst, .byteOrderDefault),
             (.premultipliedFirst, .byteOrder32Big),
             (.first, .byteOrderDefault),
             (.first, .byteOrder32Big),
             (.premultipliedLast, .byteOrder32Little),
             (.last, .byteOrder32Little):
            alphaOffset = 0
        default:
            return nil
        }

        let width = image.width
        let height = image.height
        let bytesPerRow = image.bytesPerRow
        let totalLength = CFDataGetLength(cfData)
        guard bytesPerRow >= width * 4,
              totalLength >= (height - 1) * bytesPerRow + width * 4,
              let basePointer = CFDataGetBytePtr(cfData) else {
            return nil
        }

        return scanPackedRGBA32Buffer(
            basePointer: basePointer,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            alphaOffset: alphaOffset
        )
    }

    private static func scanPackedRGBA32Buffer(
        basePointer: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        alphaOffset: Int
    ) -> Bool {
        let alphaWordMask: UInt64 = alphaOffset == 3 ? 0xFF00_0000_FF00_0000 : 0x0000_00FF_0000_00FF
        let pairCount = width / 2
        let hasTrailingPixel = (width & 1) != 0

        for row in 0..<height {
            let rowPtr = basePointer.advanced(by: row * bytesPerRow)
            var pixelIndex = 0
            if pairCount > 0 {
                let rawRow = UnsafeRawPointer(rowPtr)
                for pair in 0..<pairCount {
                    let word = rawRow.loadUnaligned(fromByteOffset: pair * 8, as: UInt64.self)
                    if (word & alphaWordMask) != alphaWordMask {
                        let baseByte = pair * 8 + alphaOffset
                        if rowPtr[baseByte] < transparencyThreshold || rowPtr[baseByte + 4] < transparencyThreshold {
                            return true
                        }
                    }
                }
                pixelIndex = pairCount * 2
            }
            if hasTrailingPixel {
                if rowPtr[pixelIndex * 4 + alphaOffset] < transparencyThreshold {
                    return true
                }
            }
        }
        return false
    }

    private static func scanViaFullResolutionAlphaStrips(_ image: CGImage) -> Bool {
        let width = image.width
        let height = image.height
        let stripMaxHeight = min(height, fallbackStripHeight)
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * stripMaxHeight)
        let rgbSpace = CGColorSpaceCreateDeviceRGB()

        var y = 0
        while y < height {
            let stripHeight = min(stripMaxHeight, height - y)
            let cropRect = CGRect(x: 0, y: y, width: width, height: stripHeight)
            guard let stripImage = image.cropping(to: cropRect) else {
                return false
            }

            let rendered = buffer.withUnsafeMutableBytes { rawBuffer -> Bool in
                guard let baseAddress = rawBuffer.baseAddress,
                      let context = CGContext(
                          data: baseAddress,
                          width: width,
                          height: stripHeight,
                          bitsPerComponent: 8,
                          bytesPerRow: bytesPerRow,
                          space: rgbSpace,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      ) else {
                    return false
                }
                context.interpolationQuality = .none
                context.clear(CGRect(x: 0, y: 0, width: width, height: stripHeight))
                context.draw(stripImage, in: CGRect(x: 0, y: 0, width: width, height: stripHeight))
                return true
            }

            guard rendered else { return false }
            let hasTransparentPixel = buffer.withUnsafeBufferPointer { ptr -> Bool in
                guard let basePointer = ptr.baseAddress else { return false }
                return scanPackedRGBA32Buffer(
                    basePointer: basePointer,
                    width: width,
                    height: stripHeight,
                    bytesPerRow: bytesPerRow,
                    alphaOffset: 3
                )
            }
            if hasTransparentPixel {
                return true
            }
            y += stripHeight
        }
        return false
    }
}
