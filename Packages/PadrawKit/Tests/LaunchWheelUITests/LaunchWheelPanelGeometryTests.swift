import CoreGraphics
@testable import LaunchWheelUI
import PadrawModels
import Testing

struct LaunchWheelPanelGeometryTests {
    @Test("Shadow-safe canvas expands to 248x248 while preserving compact polar radii")
    func shadowSafeMetricsPreservePolarGeometry() {
        #expect(LaunchWheelView.canvasSize == CGSize(width: 248, height: 248))
        #expect(LaunchWheelView.outerRadius == 98)
        #expect(LaunchWheelView.deadZoneRadius == 22)
        #expect(LaunchWheelView.visibleEdgeRadius == 124)
        #expect(WheelGestureEngine.defaultOuterRadius == 98)
        #expect(WheelGestureEngine.defaultDeadZoneRadius == 22)
    }

    @Test("clampedFrame keeps full shadow-safe 248x248 canvas inside screen edges")
    func clampedFrameUsesVisibleEdgeRadius() {
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = LaunchWheelView.canvasSize // 248x248 (half = 124)

        // Interior cursor: centered directly on cursor
        let centerFrame = LaunchWheelPanel.clampedFrame(
            around: CGPoint(x: 720, y: 450),
            size: size,
            visibleFrame: visibleFrame
        )
        #expect(centerFrame == CGRect(x: 596, y: 326, width: 248, height: 248))

        // Bottom-left corner: full shadow-safe radius (98 + 26 = 124) clamped inside visibleFrame -> origin (0, 0)
        let bottomLeft = LaunchWheelPanel.clampedFrame(
            around: CGPoint(x: 4, y: 8),
            size: size,
            visibleFrame: visibleFrame
        )
        #expect(bottomLeft.midX == 124)
        #expect(bottomLeft.midY == 124)
        #expect(bottomLeft.origin == CGPoint(x: 0, y: 0))
        #expect(bottomLeft.size == size)

        // Top-right corner: full shadow-safe radius clamped to (1440, 900) -> center = (1316, 776)
        let topRight = LaunchWheelPanel.clampedFrame(
            around: CGPoint(x: 1438, y: 896),
            size: size,
            visibleFrame: visibleFrame
        )
        #expect(topRight.midX == 1316)
        #expect(topRight.midY == 776)
        #expect(topRight.origin == CGPoint(x: 1192, y: 652))

        // Nil screen bounds: unclamped around cursor
        let unclamped = LaunchWheelPanel.clampedFrame(
            around: CGPoint(x: 10, y: 20),
            size: size,
            visibleFrame: nil
        )
        #expect(unclamped.midX == 10)
        #expect(unclamped.midY == 20)

        // Screen narrower than visible diameter: safely centers inside bounds
        let narrowBounds = CGRect(x: 100, y: 50, width: 200, height: 200)
        let narrowFrame = LaunchWheelPanel.clampedFrame(
            around: CGPoint(x: 105, y: 60),
            size: size,
            visibleFrame: narrowBounds
        )
        #expect(narrowFrame.midX == narrowBounds.midX)
        #expect(narrowFrame.midY == narrowBounds.midY)
    }

    @Test("All three sector labels lie on the same concentric ring radius and petals stay within outerRadius")
    func balancedSectorRingAndPetalBounds() {
        let radii = SectorSpec.all.map { hypot($0.labelOffset.width, $0.labelOffset.height) }
        for radius in radii {
            #expect(abs(radius - LaunchWheelMetrics.labelRingRadius) < 0.01)
        }

        let canvasRect = CGRect(origin: .zero, size: LaunchWheelMetrics.canvasSize)
        for spec in SectorSpec.all {
            let petal = RoundedAnnularPetal(
                innerRadius: LaunchWheelMetrics.deadZoneRadius + 7,
                outerRadius: LaunchWheelMetrics.outerRadius,
                startDegrees: spec.startDegrees + 4,
                endDegrees: spec.endDegrees - 4,
                innerCornerRadius: 10,
                outerCornerRadius: 16
            )
            let bounds = petal.path(in: canvasRect).boundingRect
            #expect(!bounds.isEmpty)
            #expect(bounds.minX >= canvasRect.midX - LaunchWheelMetrics.outerRadius - 0.5)
            #expect(bounds.maxX <= canvasRect.midX + LaunchWheelMetrics.outerRadius + 0.5)
            #expect(bounds.minY >= canvasRect.midY - LaunchWheelMetrics.outerRadius - 0.5)
            #expect(bounds.maxY <= canvasRect.midY + LaunchWheelMetrics.outerRadius + 0.5)
        }
    }
}
