#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation

struct IconSpec {
    let filename: String
    let pointSize: Int
    let scale: Int
    var pixelSize: Int { pointSize * scale }
}

let specs: [IconSpec] = [
    IconSpec(filename: "icon_16x16.png", pointSize: 16, scale: 1),
    IconSpec(filename: "icon_16x16@2x.png", pointSize: 16, scale: 2),
    IconSpec(filename: "icon_32x32.png", pointSize: 32, scale: 1),
    IconSpec(filename: "icon_32x32@2x.png", pointSize: 32, scale: 2),
    IconSpec(filename: "icon_128x128.png", pointSize: 128, scale: 1),
    IconSpec(filename: "icon_128x128@2x.png", pointSize: 128, scale: 2),
    IconSpec(filename: "icon_256x256.png", pointSize: 256, scale: 1),
    IconSpec(filename: "icon_256x256@2x.png", pointSize: 256, scale: 2),
    IconSpec(filename: "icon_512x512.png", pointSize: 512, scale: 1),
    IconSpec(filename: "icon_512x512@2x.png", pointSize: 512, scale: 2),
]

func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r / 255.0, g / 255.0, b / 255.0, a])!
}

/// Builds a smooth Apple-style continuous rounded rectangle (superellipse approximation) in the current coordinate space.
func continuousRoundedRectPath(_ rect: CGRect, cornerRadius r: CGFloat) -> CGPath {
    // macOS AppKit NSBezierPath(roundedRect:xRadius:yRadius:) / CGPath roundedRect matches HIG squircle curvature closely
    // when using a slightly extended continuous bezier corner factor (1.28 * r tangent handle).
    let path = CGMutablePath()
    let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
    let radius = min(r, min(rect.width, rect.height) * 0.5)
    let k: CGFloat = 0.5522847498
    let c = radius * (1.0 - k)

    path.move(to: CGPoint(x: minX + radius, y: minY))
    path.addLine(to: CGPoint(x: maxX - radius, y: minY))
    path.addCurve(
        to: CGPoint(x: maxX, y: minY + radius),
        control1: CGPoint(x: maxX - c, y: minY),
        control2: CGPoint(x: maxX, y: minY + c)
    )
    path.addLine(to: CGPoint(x: maxX, y: maxY - radius))
    path.addCurve(
        to: CGPoint(x: maxX - radius, y: maxY),
        control1: CGPoint(x: maxX, y: maxY - c),
        control2: CGPoint(x: maxX - c, y: maxY)
    )
    path.addLine(to: CGPoint(x: minX + radius, y: maxY))
    path.addCurve(
        to: CGPoint(x: minX, y: maxY - radius),
        control1: CGPoint(x: minX + c, y: maxY),
        control2: CGPoint(x: minX, y: maxY - c)
    )
    path.addLine(to: CGPoint(x: minX, y: minY + radius))
    path.addCurve(
        to: CGPoint(x: minX + radius, y: minY),
        control1: CGPoint(x: minX, y: minY + c),
        control2: CGPoint(x: minX + c, y: minY)
    )
    path.closeSubpath()
    return path
}

func upperClipPath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 0, y: 0))
    p.addLine(to: CGPoint(x: 256, y: 0))
    p.addLine(to: CGPoint(x: 256, y: 44))
    p.addCurve(
        to: CGPoint(x: 128, y: 124),
        control1: CGPoint(x: 186, y: 76),
        control2: CGPoint(x: 152, y: 96)
    )
    p.addCurve(
        to: CGPoint(x: 38, y: 210),
        control1: CGPoint(x: 104, y: 152),
        control2: CGPoint(x: 84, y: 186)
    )
    p.addLine(to: CGPoint(x: 0, y: 256))
    p.closeSubpath()
    return p
}

func lowerClipPath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 256, y: 256))
    p.addLine(to: CGPoint(x: 0, y: 256))
    p.addLine(to: CGPoint(x: 52, y: 216))
    p.addCurve(
        to: CGPoint(x: 142, y: 132),
        control1: CGPoint(x: 96, y: 190),
        control2: CGPoint(x: 118, y: 160)
    )
    p.addCurve(
        to: CGPoint(x: 256, y: 64),
        control1: CGPoint(x: 166, y: 104),
        control2: CGPoint(x: 198, y: 86)
    )
    p.closeSubpath()
    return p
}

func continuityTracePath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 78, y: 106))
    p.addCurve(
        to: CGPoint(x: 126, y: 124),
        control1: CGPoint(x: 98, y: 84),
        control2: CGPoint(x: 118, y: 96)
    )
    p.addCurve(
        to: CGPoint(x: 174, y: 148),
        control1: CGPoint(x: 134, y: 152),
        control2: CGPoint(x: 154, y: 166)
    )
    return p
}

func renderIcon(pixelSize: Int) -> Data {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("Failed to allocate bitmap rep")
    }

    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("Failed to create graphics context")
    }
    let ctx = nsCtx.cgContext
    let size = CGFloat(pixelSize)

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Flip to top-left origin so SVG 256x256 coordinates map directly.
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: 1, y: -1)

    // macOS HIG icon grid: 824x824 tile centered inside 1024x1024 (100px margin on every side).
    // Maps our SVG tile rect [8..248] (240u) -> [100..924] (824u) at 1024px.
    let margin = size * (100.0 / 1024.0)
    let tileSize = size - 2.0 * margin
    let svgScale = tileSize / 240.0

    ctx.saveGState()
    ctx.translateBy(x: margin - 8.0 * svgScale, y: margin - 8.0 * svgScale)
    ctx.scaleBy(x: svgScale, y: svgScale)

    let tileRect = CGRect(x: 8, y: 8, width: 240, height: 240)
    let tilePath = continuousRoundedRectPath(tileRect, cornerRadius: 54)

    // 1. Subtle macOS HIG drop shadow beneath the warm paper squircle (skip at 16px for crispness)
    if pixelSize >= 32 {
        ctx.saveGState()
        let shadowBlur = 8.0 * svgScale
        let shadowOffset = CGSize(width: 0, height: -4.0 * svgScale) // Note: CG shadow offset is in device/unflipped Y
        ctx.setShadow(offset: shadowOffset, blur: shadowBlur, color: srgb(0, 0, 0, 0.24))
        ctx.addPath(tilePath)
        ctx.setFillColor(srgb(245, 243, 238))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // 2. Warm archival paper base gradient (#FCFBF8 -> #EAE7E0)
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let paperGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [srgb(252, 251, 248), srgb(234, 231, 224)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        paperGradient,
        start: CGPoint(x: 128, y: 8),
        end: CGPoint(x: 128, y: 248),
        options: []
    )
    ctx.restoreGState()

    // 3. Ink & Ghost + Continuity Trace (D3)
    let inkColor = srgb(18, 21, 28)       // #12151C
    let paperCutColor = srgb(243, 241, 235) // #F3F1EB
    let accentCobalt = srgb(37, 99, 235)  // #2563EB

    let upperClip = upperClipPath()
    let lowerClip = lowerClipPath()
    let trace = continuityTracePath()

    // Upper-left solid ink plane
    ctx.saveGState()
    ctx.addPath(upperClip)
    ctx.clip()
    let solidBox = continuousRoundedRectPath(CGRect(x: 54, y: 54, width: 148, height: 148), cornerRadius: 35)
    ctx.addPath(solidBox)
    ctx.setFillColor(inkColor)
    ctx.fillPath()

    // Continuity Trace inside solid ink plane (carved in warm paper white)
    ctx.addPath(trace)
    ctx.setStrokeColor(paperCutColor)
    ctx.setLineWidth(13.5)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Lower-right architectural hollow frame
    ctx.saveGState()
    ctx.addPath(lowerClip)
    ctx.clip()
    let hollowBox = continuousRoundedRectPath(CGRect(x: 62, y: 62, width: 132, height: 132), cornerRadius: 27)
    ctx.addPath(hollowBox)
    ctx.setStrokeColor(inkColor)
    ctx.setLineWidth(16.0)
    ctx.strokePath()

    // Continuity Trace inside hollow paper workspace (inverts to deep ink)
    ctx.addPath(trace)
    ctx.setStrokeColor(inkColor)
    ctx.setLineWidth(13.5)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Active cobalt focal point at the end of the stroke
    ctx.saveGState()
    ctx.setFillColor(accentCobalt)
    ctx.fillEllipse(in: CGRect(x: 174 - 8.2, y: 148 - 8.2, width: 16.4, height: 16.4))
    ctx.restoreGState()

    // 4. Tactile HIG inner specular rim + whisper hairline edge so warm paper separates cleanly on pure white backgrounds
    ctx.saveGState()
    let rimPath = continuousRoundedRectPath(CGRect(x: 9.5, y: 9.5, width: 237, height: 237), cornerRadius: 52.5)
    ctx.addPath(rimPath)
    ctx.setLineWidth(2.6)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rimGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [srgb(255, 255, 255, 0.96), srgb(194, 190, 180, 0.72)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        rimGradient,
        start: CGPoint(x: 128, y: 8),
        end: CGPoint(x: 128, y: 248),
        options: []
    )
    ctx.restoreGState()

    // Hairline outer boundary (crisp on white Spotlight sheet)
    ctx.saveGState()
    ctx.addPath(continuousRoundedRectPath(CGRect(x: 8.5, y: 8.5, width: 239, height: 239), cornerRadius: 53.5))
    ctx.setStrokeColor(srgb(0, 0, 0, 0.08))
    ctx.setLineWidth(1.2)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    return pngData
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "PadrawMac/Assets.xcassets/AppIcon.appiconset")

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

var imagesJSON: [[String: String]] = []
for spec in specs {
    let png = renderIcon(pixelSize: spec.pixelSize)
    let dest = outputDir.appendingPathComponent(spec.filename)
    try png.write(to: dest)
    imagesJSON.append([
        "filename": spec.filename,
        "idiom": "mac",
        "scale": "\(spec.scale)x",
        "size": "\(spec.pointSize)x\(spec.pointSize)",
    ])
    print("Generated \(spec.filename) (\(spec.pixelSize)x\(spec.pixelSize))")
}

let contents: [String: Any] = [
    "images": imagesJSON,
    "info": [
        "author": "xcode",
        "version": 1,
    ],
]
let jsonData = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try jsonData.write(to: outputDir.appendingPathComponent("Contents.json"))
print("Updated \(outputDir.appendingPathComponent("Contents.json").path)")
