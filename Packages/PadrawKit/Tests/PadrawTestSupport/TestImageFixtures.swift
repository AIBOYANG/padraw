import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public nonisolated enum TestImageFixtures {
    public static func makeSolidImage(
        width: Int = 8,
        height: Int = 8,
        red: CGFloat = 0.2,
        green: CGFloat = 0.4,
        blue: CGFloat = 0.8,
        alpha: CGFloat = 1.0
    ) -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    public static func encodePNG(_ image: CGImage) -> Data {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        )!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
        return data as Data
    }

    public static func makeSolidPNGData(
        width: Int = 8,
        height: Int = 8,
        red: CGFloat = 0.2,
        green: CGFloat = 0.4,
        blue: CGFloat = 0.8,
        alpha: CGFloat = 1.0
    ) -> Data {
        encodePNG(makeSolidImage(width: width, height: height, red: red, green: green, blue: blue, alpha: alpha))
    }
}
