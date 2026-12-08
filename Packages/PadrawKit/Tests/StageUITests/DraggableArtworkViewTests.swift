import AppKit
import CoreGraphics
import Foundation
@testable import StageUI
import SwiftUI
import Testing

@Suite("DraggableArtworkView and StageCompletedTopBar feedback")
@MainActor
struct DraggableArtworkViewTests {
    private static func makeOpaqueCGImage(width: Int = 32, height: Int = 32) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(red: 0.25, green: 0.55, blue: 0.85, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    @Test("DraggableArtworkNSView updates equal-length PNG payload without triggering a crossfade update")
    func equalLengthPNGPayloadUpdatesDragDataWithoutRedundantTransition() throws {
        let image = try Self.makeOpaqueCGImage()
        let view = DraggableArtworkNSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        let firstPNG = Data("PNG-PAYLOAD-AAAA".utf8)
        let secondPNG = Data("PNG-PAYLOAD-BBBB".utf8)
        #expect(firstPNG.count == secondPNG.count)

        view.update(image: image, pngData: firstPNG, hasTransparency: false, reduceMotion: true)
        #expect(view.artworkUpdateCount == 1)
        #expect(view.imageHasTransparency == false)
        #expect(view.makeDragPasteboardItem(for: image).data(forType: .png) == firstPNG)

        view.update(image: image, pngData: secondPNG, hasTransparency: false, reduceMotion: true)
        #expect(view.artworkUpdateCount == 1)
        #expect(view.makeDragPasteboardItem(for: image).data(forType: .png) == secondPNG)

        let nextImage = try Self.makeOpaqueCGImage(width: 48, height: 48)
        view.update(image: nextImage, pngData: secondPNG, hasTransparency: true, reduceMotion: true)
        #expect(view.artworkUpdateCount == 2)
        #expect(view.imageHasTransparency == true)
    }

    @Test("Drag thumbnail renders Retina-scaled padded rounded card image")
    func dragThumbnailRendersPaddedRetinaImage() throws {
        let source = try Self.makeOpaqueCGImage(width: 200, height: 120)
        let contentSize = NSSize(width: 160, height: 96)
        let result = DraggableArtworkNSView.makeDragThumbnail(
            from: source,
            contentSize: contentSize,
            scale: 2.0,
            hasTransparency: false
        )

        #expect(result.paddedSize.width > contentSize.width)
        #expect(result.paddedSize.height > contentSize.height)
        #expect(result.image.size == result.paddedSize)
    }

    @Test("Under Reduce Motion, toggling auto-crop snaps crop button X position with zero intermediate slide frames")
    func reduceMotionCropToggleHasZeroIntermediateButtonXFrames() async throws {
        _ = NSApplication.shared

        final class CropToggleDriver: ObservableObject {
            @Published var isCropped = true
        }

        struct DrivenTopBar: View {
            let viewModel: StageViewModel
            @ObservedObject var driver: CropToggleDriver
            let reduceMotion: Bool

            var body: some View {
                StageCompletedTopBar(
                    viewModel: viewModel,
                    canToggleCrop: true,
                    isCropped: driver.isCropped,
                    showsDragHint: true,
                    onAction: { _ in },
                    reduceMotionOverride: reduceMotion
                )
                .padding(.horizontal, 12)
                .frame(width: 560, height: 36)
            }
        }

        func findCropButtonLayer(in rootView: NSView) -> CALayer? {
            guard let keyProxy = rootView.subviews.first(where: {
                NSStringFromClass(type(of: $0)).contains("KeyViewProxy")
            }),
                  let sublayers = rootView.layer?.sublayers else {
                return nil
            }
            return sublayers.first(where: { layer in
                abs(layer.frame.origin.x - keyProxy.frame.origin.x) < 1.0
                    && abs(layer.frame.width - keyProxy.frame.width) < 1.0
                    && layer !== keyProxy.layer
            })
        }

        let viewModel = StageViewModel()
        viewModel.completionID = 1
        let driver = CropToggleDriver()

        let hosting = NSHostingView(
            rootView: DrivenTopBar(
                viewModel: viewModel,
                driver: driver,
                reduceMotion: true
            )
        )
        let window = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 560, height: 36),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        hosting.layoutSubtreeIfNeeded()
        window.display()
        try await Task.sleep(for: .milliseconds(40))

        let trackedLayer = try #require(findCropButtonLayer(in: hosting))
        let initialX = trackedLayer.frame.origin.x

        driver.isCropped = false

        var sampledXs: [CGFloat] = []
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(6))
            let x = trackedLayer.presentation()?.frame.origin.x ?? trackedLayer.frame.origin.x
            sampledXs.append(x)
        }

        let finalX = try #require(sampledXs.last)
        #expect(finalX - initialX > 40)
        let reducedIntermediates = sampledXs.filter { x in
            x > initialX + 1.0 && x < finalX - 1.0
        }
        #expect(
            reducedIntermediates.isEmpty,
            "Unexpected intermediate crop button X frames under Reduce Motion: \(reducedIntermediates)"
        )
    }
}
