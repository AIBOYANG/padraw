import CoreGraphics
import Foundation
import ImageIO
import PadrawModels
import UniformTypeIdentifiers

public nonisolated struct PreparedBaseImage: Sendable {
    public let dispatchPNG: Data
    public let dispatchImage: CGImage
    public let origin: SketchOrigin
    public let sheetTone: SheetTone?

    public init(
        dispatchPNG: Data,
        dispatchImage: CGImage,
        origin: SketchOrigin,
        sheetTone: SheetTone?
    ) {
        self.dispatchPNG = dispatchPNG
        self.dispatchImage = dispatchImage
        self.origin = origin
        self.sheetTone = sheetTone
    }
}

public nonisolated struct FinishedArtwork: Sendable {
    public let croppedImage: CGImage
    public let croppedPNG: Data
    public let fullImage: CGImage
    public let fullPNG: Data
    public let resumeBase: PreparedBaseImage
    public let canToggleCrop: Bool
    public let hasTransparency: Bool

    public init(
        croppedImage: CGImage,
        croppedPNG: Data,
        fullImage: CGImage,
        fullPNG: Data,
        resumeBase: PreparedBaseImage,
        canToggleCrop: Bool,
        hasTransparency: Bool = false
    ) {
        self.croppedImage = croppedImage
        self.croppedPNG = croppedPNG
        self.fullImage = fullImage
        self.fullPNG = fullPNG
        self.resumeBase = resumeBase
        self.canToggleCrop = canToggleCrop
        self.hasTransparency = hasTransparency
    }

    public func activeImage(cropped: Bool) -> CGImage {
        cropped ? croppedImage : fullImage
    }

    public func activePNG(cropped: Bool) -> Data {
        cropped ? croppedPNG : fullPNG
    }
}

public nonisolated enum ImageStudioError: Error, LocalizedError, Sendable, Equatable {
    case invalidCanvasSize(width: Int, height: Int)
    case invalidOriginForExternalImage(SketchOrigin)
    case missingSheetTone
    case renderedImageTooSmall(width: Int, height: Int)
    case pngEncodingFailed
    case pngDecodingFailed
    case bitmapContextCreationFailed
    case imageCroppingFailed

    public var errorDescription: String? {
        switch self {
        case let .invalidCanvasSize(width, height):
            "画布尺寸无效（\(width)×\(height)）"
        case .invalidOriginForExternalImage:
            "外部图片初始化来源无效"
        case .missingSheetTone:
            "缺少空白画纸底色配置"
        case let .renderedImageTooSmall(width, height):
            "绘制结果尺寸过小（\(width)×\(height)），无法处理"
        case .pngEncodingFailed:
            "无法导出 PNG 图像数据"
        case .pngDecodingFailed:
            "无法解析图像 PNG 数据"
        case .bitmapContextCreationFailed:
            "创建图像渲染上下文失败"
        case .imageCroppingFailed:
            "自动裁切图像失败"
        }
    }
}

public nonisolated enum ImageStudio {
    public static let defaultBlankSheetSize = CGSize(width: 2000, height: 1500)

    public static func prepareBlankSheet(
        tone: SheetTone,
        pixelSize: CGSize = defaultBlankSheetSize
    ) throws -> PreparedBaseImage {
        let image = try BlankSheetRenderer.renderBlankSheet(tone: tone, pixelSize: pixelSize)
        let png = try encodePNG(image)
        return PreparedBaseImage(
            dispatchPNG: png,
            dispatchImage: image,
            origin: .blankSheet,
            sheetTone: tone
        )
    }

    public static func prepareExternalImage(
        _ image: CGImage,
        origin: SketchOrigin
    ) throws -> PreparedBaseImage {
        guard origin != .blankSheet else {
            throw ImageStudioError.invalidOriginForExternalImage(origin)
        }
        let png = try encodePNG(image)
        return PreparedBaseImage(
            dispatchPNG: png,
            dispatchImage: image,
            origin: origin,
            sheetTone: nil
        )
    }

    public static func finalize(
        rendered: CGImage,
        from base: PreparedBaseImage
    ) throws -> FinishedArtwork {
        switch base.origin {
        case .blankSheet:
            return try finalizeBlankSheet(rendered: rendered, from: base)
        case .regionCapture, .clipboardImage:
            return try finalizeExternalImage(rendered: rendered, origin: base.origin)
        }
    }

    private static func finalizeBlankSheet(
        rendered: CGImage,
        from base: PreparedBaseImage
    ) throws -> FinishedArtwork {
        guard let tone = base.sheetTone else {
            throw ImageStudioError.missingSheetTone
        }

        let fullImage = try AutoCropScanner.stripGuideBorder(from: rendered)
        let fullPNG = try encodePNG(fullImage)

        let cropResult = try AutoCropScanner.autoCrop(fullImage, tone: tone)
        let croppedPNG = cropResult.wasCropped ? try encodePNG(cropResult.croppedImage) : fullPNG

        let framedResumeImage = try BlankSheetRenderer.frameWithGuideBorder(fullImage, tone: tone)
        let framedResumePNG = try encodePNG(framedResumeImage)
        let resumeBase = PreparedBaseImage(
            dispatchPNG: framedResumePNG,
            dispatchImage: framedResumeImage,
            origin: .blankSheet,
            sheetTone: tone
        )

        return FinishedArtwork(
            croppedImage: cropResult.croppedImage,
            croppedPNG: croppedPNG,
            fullImage: fullImage,
            fullPNG: fullPNG,
            resumeBase: resumeBase,
            canToggleCrop: cropResult.wasCropped,
            hasTransparency: false
        )
    }

    private static func finalizeExternalImage(
        rendered: CGImage,
        origin: SketchOrigin
    ) throws -> FinishedArtwork {
        let png = try encodePNG(rendered)
        let resumeBase = PreparedBaseImage(
            dispatchPNG: png,
            dispatchImage: rendered,
            origin: origin,
            sheetTone: nil
        )
        return FinishedArtwork(
            croppedImage: rendered,
            croppedPNG: png,
            fullImage: rendered,
            fullPNG: png,
            resumeBase: resumeBase,
            canToggleCrop: false,
            hasTransparency: TransparencyScanner.hasMeaningfulTransparency(rendered)
        )
    }

    public static func hasMeaningfulTransparency(_ image: CGImage) -> Bool {
        TransparencyScanner.hasMeaningfulTransparency(image)
    }

    public static func encodePNG(_ image: CGImage) throws -> Data {
        guard let mutableData = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(
                  mutableData,
                  UTType.png.identifier as CFString,
                  1,
                  nil
              )
        else {
            throw ImageStudioError.pngEncodingFailed
        }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageStudioError.pngEncodingFailed
        }
        return mutableData as Data
    }

    public static func decodePNG(_ data: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw ImageStudioError.pngDecodingFailed
        }
        return image
    }
}
