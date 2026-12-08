import CoreGraphics
import StageUI
import Testing

@Suite("StageWindowGeometry pure geometry rules")
struct StageWindowGeometryTests {
    private let defaultBounds = CGRect(origin: .zero, size: StageWindowGeometry.defaultStageSize)
    private let primaryScreen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let negativeSecondaryScreen = CGRect(x: -1440, y: -200, width: 1440, height: 900)

    // MARK: - Hit Testing

    @Test("Detects all four corners with priority over straight edges")
    func hitTestCornersAndArms() {
        let w = defaultBounds.width
        let h = defaultBounds.height

        // Bottom-left: corner square + L-arms
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 0, y: 0), in: defaultBounds) == .bottomLeft)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 9, y: 9), in: defaultBounds) == .bottomLeft)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 3, y: 15), in: defaultBounds) == .bottomLeft)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 15, y: 3), in: defaultBounds) == .bottomLeft)

        // Bottom-right
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w, y: 0), in: defaultBounds) == .bottomRight)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 9, y: 9), in: defaultBounds) == .bottomRight)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 3, y: 15), in: defaultBounds) == .bottomRight)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 15, y: 3), in: defaultBounds) == .bottomRight)

        // Top-left
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 0, y: h), in: defaultBounds) == .topLeft)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 9, y: h - 9), in: defaultBounds) == .topLeft)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 3, y: h - 15), in: defaultBounds) == .topLeft)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 15, y: h - 3), in: defaultBounds) == .topLeft)

        // Top-right
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w, y: h), in: defaultBounds) == .topRight)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 9, y: h - 9), in: defaultBounds) == .topRight)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 3, y: h - 15), in: defaultBounds) == .topRight)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 15, y: h - 3), in: defaultBounds) == .topRight)
    }

    @Test("Detects all four straight edges outside corner arms")
    func hitTestStraightEdges() {
        let w = defaultBounds.width
        let h = defaultBounds.height

        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 0, y: h / 2), in: defaultBounds) == .left)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 5.5, y: 16), in: defaultBounds) == .left)

        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w, y: h / 2), in: defaultBounds) == .right)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 5.5, y: 16), in: defaultBounds) == .right)

        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w / 2, y: 0), in: defaultBounds) == .bottom)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 16, y: 5.5), in: defaultBounds) == .bottom)

        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w / 2, y: h), in: defaultBounds) == .top)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 16, y: h - 5.5), in: defaultBounds) == .top)
    }

    @Test("Never overlaps button inset (12, 9), artwork drag inset (8pt), or exterior points")
    func hitTestExcludesButtonsContentAndExterior() {
        let w = defaultBounds.width
        let h = defaultBounds.height

        // Button inset corners (12pt horizontal, 9pt vertical)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 12, y: 9), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 12, y: 9), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 12, y: h - 9), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 12, y: h - 9), in: defaultBounds) == nil)

        // Artwork 8pt side inset away from corners
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 8, y: h / 2), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w - 8, y: h / 2), in: defaultBounds) == nil)

        // Center and outside bounds
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w / 2, y: h / 2), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: -1, y: 10), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: w + 1, y: 10), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 10, y: -1), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: CGPoint(x: 10, y: h + 1), in: defaultBounds) == nil)
        #expect(StageWindowGeometry.hitTestResizeEdge(point: .zero, in: .zero) == nil)
    }

    // MARK: - 8-Direction Resize & Anchor Locking

    @Test("Locks opposite edge(s) across all 8 resize directions when growing and shrinking")
    func resizedFrameLocksOppositeAnchorsAllDirections() {
        let initial = CGRect(x: 700, y: 300, width: 480, height: 396)

        // Left
        let leftGrow = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .left,
            pointerDelta: CGSize(width: -120, height: 50),
            visibleFrame: primaryScreen
        )
        #expect(leftGrow == CGRect(x: 580, y: 300, width: 600, height: 396))
        #expect(leftGrow.maxX == initial.maxX)

        // Right
        let rightGrow = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .right,
            pointerDelta: CGSize(width: 100, height: -40),
            visibleFrame: primaryScreen
        )
        #expect(rightGrow == CGRect(x: 700, y: 300, width: 580, height: 396))
        #expect(rightGrow.minX == initial.minX)

        // Top
        let topGrow = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .top,
            pointerDelta: CGSize(width: 60, height: 80),
            visibleFrame: primaryScreen
        )
        #expect(topGrow == CGRect(x: 700, y: 300, width: 480, height: 476))
        #expect(topGrow.minY == initial.minY)

        // Bottom
        let bottomGrow = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .bottom,
            pointerDelta: CGSize(width: -40, height: -90),
            visibleFrame: primaryScreen
        )
        #expect(bottomGrow == CGRect(x: 700, y: 210, width: 480, height: 486))
        #expect(bottomGrow.maxY == initial.maxY)

        // Top-Left
        let topLeft = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .topLeft,
            pointerDelta: CGSize(width: -80, height: 60),
            visibleFrame: primaryScreen
        )
        #expect(topLeft == CGRect(x: 620, y: 300, width: 560, height: 456))
        #expect(topLeft.maxX == initial.maxX)
        #expect(topLeft.minY == initial.minY)

        // Top-Right
        let topRight = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .topRight,
            pointerDelta: CGSize(width: 80, height: 60),
            visibleFrame: primaryScreen
        )
        #expect(topRight == CGRect(x: 700, y: 300, width: 560, height: 456))
        #expect(topRight.minX == initial.minX)
        #expect(topRight.minY == initial.minY)

        // Bottom-Left
        let bottomLeft = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .bottomLeft,
            pointerDelta: CGSize(width: -100, height: -80),
            visibleFrame: primaryScreen
        )
        #expect(bottomLeft == CGRect(x: 600, y: 220, width: 580, height: 476))
        #expect(bottomLeft.maxX == initial.maxX)
        #expect(bottomLeft.maxY == initial.maxY)

        // Bottom-Right
        let bottomRight = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .bottomRight,
            pointerDelta: CGSize(width: 100, height: -80),
            visibleFrame: primaryScreen
        )
        #expect(bottomRight == CGRect(x: 700, y: 220, width: 580, height: 476))
        #expect(bottomRight.minX == initial.minX)
        #expect(bottomRight.maxY == initial.maxY)
    }

    @Test("Clamps to minSize without ever drifting the opposite anchor edge")
    func minSizeClampingNeverDriftsAnchor() {
        let initial = CGRect(x: 900, y: 500, width: 480, height: 396)

        let blClamped = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .bottomLeft,
            pointerDelta: CGSize(width: 1000, height: 1000),
            visibleFrame: primaryScreen
        )
        #expect(blClamped.size == StageWindowGeometry.minimumStageSize)
        #expect(blClamped.maxX == initial.maxX)
        #expect(blClamped.maxY == initial.maxY)

        let trClamped = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .topRight,
            pointerDelta: CGSize(width: -1000, height: -1000),
            visibleFrame: primaryScreen
        )
        #expect(trClamped.size == StageWindowGeometry.minimumStageSize)
        #expect(trClamped.minX == initial.minX)
        #expect(trClamped.minY == initial.minY)
    }

    @Test("Clamps to maxSize and rounds fractional deltas to integral points")
    func maxSizeClampingAndIntegralRounding() {
        let giantScreen = CGRect(x: 0, y: 0, width: 3200, height: 2200)
        let initial = CGRect(x: 1500, y: 1000, width: 480, height: 396)

        let maxClamped = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .bottomLeft,
            pointerDelta: CGSize(width: -2000, height: -2000),
            visibleFrame: giantScreen
        )
        #expect(maxClamped.size == StageWindowGeometry.maximumStageSize)
        #expect(maxClamped.maxX == initial.maxX)
        #expect(maxClamped.maxY == initial.maxY)

        let fractional = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .bottomLeft,
            pointerDelta: CGSize(width: -12.4, height: -7.6),
            visibleFrame: giantScreen
        )
        #expect(fractional.origin.x == fractional.origin.x.rounded())
        #expect(fractional.origin.y == fractional.origin.y.rounded())
        #expect(fractional.size.width == fractional.size.width.rounded())
        #expect(fractional.size.height == fractional.size.height.rounded())
        #expect(fractional.maxX == initial.maxX)
        #expect(fractional.maxY == initial.maxY)
    }

    // MARK: - Negative-Origin Secondary Monitor Clamping

    @Test("Supports negative-origin secondary monitor bounds during resize and placement")
    func negativeOriginSecondaryMonitorClamping() {
        let initial = StageWindowGeometry.anchoredTopRightFrame(
            preferredSize: StageWindowGeometry.defaultStageSize,
            visibleFrame: negativeSecondaryScreen
        )
        #expect(initial == CGRect(x: -500, y: 284, width: 480, height: 396))
        #expect(initial.maxX == negativeSecondaryScreen.maxX - StageWindowGeometry.screenMargin)
        #expect(initial.maxY == negativeSecondaryScreen.maxY - StageWindowGeometry.screenMargin)

        let leftClamped = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .left,
            pointerDelta: CGSize(width: -2000, height: 0),
            visibleFrame: negativeSecondaryScreen
        )
        #expect(leftClamped.minX == negativeSecondaryScreen.minX)
        #expect(leftClamped.maxX == initial.maxX)

        let rightClamped = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .right,
            pointerDelta: CGSize(width: 200, height: 0),
            visibleFrame: negativeSecondaryScreen
        )
        #expect(rightClamped.maxX == negativeSecondaryScreen.maxX)
        #expect(rightClamped.minX == initial.minX)

        let bottomClamped = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .bottom,
            pointerDelta: CGSize(width: 0, height: -1000),
            visibleFrame: negativeSecondaryScreen
        )
        #expect(bottomClamped.minY == negativeSecondaryScreen.minY)
        #expect(bottomClamped.maxY == initial.maxY)

        let topClamped = StageWindowGeometry.resizedFrame(
            from: initial,
            edge: .top,
            pointerDelta: CGSize(width: 0, height: 500),
            visibleFrame: negativeSecondaryScreen
        )
        #expect(topClamped.maxY == negativeSecondaryScreen.maxY)
        #expect(topClamped.minY == initial.minY)
    }

    @Test("Straddling a screen boundary never jumps or shrinks below minimumStageSize")
    func straddlingScreenEdgePreservesMinimumWidthWithoutJumping() {
        let mainScreen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let straddling = CGRect(x: -180, y: 200, width: 480, height: 396)

        let nudgedLeft = StageWindowGeometry.resizedFrame(
            from: straddling,
            edge: .left,
            pointerDelta: CGSize(width: -1, height: 0),
            visibleFrame: mainScreen
        )
        #expect(nudgedLeft.minX == -180)
        #expect(nudgedLeft.width == 480)
        #expect(nudgedLeft.width >= StageWindowGeometry.minimumStageSize.width)

        let shrunkRight = StageWindowGeometry.resizedFrame(
            from: straddling,
            edge: .left,
            pointerDelta: CGSize(width: 250, height: 0),
            visibleFrame: mainScreen
        )
        #expect(shrunkRight.width == StageWindowGeometry.minimumStageSize.width)
        #expect(shrunkRight.maxX == straddling.maxX)
    }

    @Test("Cross-screen reset selects concrete display with largest overlap instead of union dead space")
    func crossScreenResetStaysOnConcreteDisplay() {
        let tallScreen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let shortScreen = CGRect(x: 2560, y: 0, width: 1440, height: 900)
        let straddling = CGRect(x: 2400, y: 800, width: 800, height: 600)

        let chosen = StageWindowGeometry.primaryVisibleFrame(
            for: straddling,
            in: [tallScreen, shortScreen]
        )
        #expect(chosen == tallScreen)

        let reset = StageWindowGeometry.resetFrame(
            from: straddling,
            visibleFrame: chosen!
        )
        #expect(tallScreen.contains(reset))
    }

    @Test("Outward drag on a smaller screen never snaps an already-larger stage smaller")
    func outwardDragOnSmallerScreenDoesNotShrinkStage() {
        let smallScreen = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let maxAllowed = StageWindowGeometry.effectiveMaximumStageSize(in: smallScreen)
        #expect(maxAllowed.width == 1240)

        let oversized = CGRect(x: 10, y: 100, width: 1260, height: 500)
        let outwardNudge = StageWindowGeometry.resizedFrame(
            from: oversized,
            edge: .right,
            pointerDelta: CGSize(width: 1, height: 0),
            maxSize: maxAllowed,
            visibleFrame: smallScreen
        )
        #expect(outwardNudge.width == 1260)
        #expect(outwardNudge.minX == oversized.minX)

        let inwardDrag = StageWindowGeometry.resizedFrame(
            from: oversized,
            edge: .right,
            pointerDelta: CGSize(width: -40, height: 0),
            maxSize: maxAllowed,
            visibleFrame: smallScreen
        )
        #expect(inwardDrag.width == 1220)
        #expect(inwardDrag.minX == oversized.minX)
    }

    @Test("Committed stage size clamps oversized cross-screen width to primary display max")
    func committedSizeClampsOversizedWidthToPrimaryDisplayMax() {
        let smallScreen = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let maxAllowed = StageWindowGeometry.effectiveMaximumStageSize(in: smallScreen)
        #expect(maxAllowed == CGSize(width: 1240, height: 760))

        let committed = StageWindowGeometry.clampedCommittedSize(
            CGSize(width: 1440, height: 520),
            maxSize: maxAllowed
        )
        #expect(committed == CGSize(width: 1240, height: 520))

        let minimumClamped = StageWindowGeometry.clampedCommittedSize(
            CGSize(width: 200, height: 100),
            maxSize: maxAllowed
        )
        #expect(minimumClamped == CGSize(width: 340, height: 240))
    }

    @Test("Cross-screen drag caps maximum size to concrete primary display instead of multi-monitor union")
    func crossScreenDragCapsSizeToConcreteDisplay() {
        let leftScreen = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let rightScreen = CGRect(x: 1280, y: 0, width: 1280, height: 800)
        let straddling = CGRect(x: 300, y: 100, width: 1000, height: 500)

        let concreteDisplay = StageWindowGeometry.primaryVisibleFrame(
            for: straddling,
            in: [leftScreen, rightScreen]
        )!
        #expect(concreteDisplay == leftScreen)

        let concreteMax = StageWindowGeometry.effectiveMaximumStageSize(in: concreteDisplay)
        #expect(concreteMax.width == 1240)

        let unionFrame = leftScreen.union(rightScreen)
        let stretched = StageWindowGeometry.resizedFrame(
            from: straddling,
            edge: .right,
            pointerDelta: CGSize(width: 600, height: 0),
            maxSize: concreteMax,
            visibleFrame: unionFrame
        )
        #expect(stretched.width == 1240)
        #expect(stretched.minX == straddling.minX)
    }

    // MARK: - Initial Placement, Reset & Error Clamping

    @Test("Clamps oversized or undersized preferred stage sizes on small displays")
    func anchoredTopRightClampsForSmallDisplay() {
        let smallScreen = CGRect(x: 0, y: 0, width: 800, height: 600)

        let oversized = StageWindowGeometry.anchoredTopRightFrame(
            preferredSize: CGSize(width: 1200, height: 900),
            visibleFrame: smallScreen
        )
        #expect(oversized == CGRect(x: 20, y: 20, width: 760, height: 560))

        let undersized = StageWindowGeometry.anchoredTopRightFrame(
            preferredSize: CGSize(width: 100, height: 100),
            visibleFrame: smallScreen
        )
        #expect(undersized.size == StageWindowGeometry.minimumStageSize)
        #expect(undersized.maxX == smallScreen.maxX - StageWindowGeometry.screenMargin)
        #expect(undersized.maxY == smallScreen.maxY - StageWindowGeometry.screenMargin)
    }

    @Test("Resets to default size anchored at current top-right and clamped to visibleFrame")
    func resetFrameAnchorsTopRightAndClamps() {
        let enlarged = CGRect(x: 1100, y: 400, width: 800, height: 600)
        let reset = StageWindowGeometry.resetFrame(
            from: enlarged,
            visibleFrame: primaryScreen
        )
        #expect(reset == CGRect(x: 1420, y: 604, width: 480, height: 396))
        #expect(reset.maxX == enlarged.maxX)
        #expect(reset.maxY == enlarged.maxY)

        // When shrunk and dragged near bottom-left edge, expanding to default clamps into visibleFrame
        let nearBottomLeft = CGRect(x: 20, y: 40, width: 340, height: 240)
        let clampedReset = StageWindowGeometry.resetFrame(
            from: nearBottomLeft,
            visibleFrame: primaryScreen
        )
        #expect(clampedReset.size == StageWindowGeometry.defaultStageSize)
        #expect(clampedReset.minX >= primaryScreen.minX)
        #expect(clampedReset.minY >= primaryScreen.minY)
        #expect(clampedReset.maxX <= primaryScreen.maxX)
        #expect(clampedReset.maxY <= primaryScreen.maxY)
    }

    @Test("Clamps error frame anchored at current top-right")
    func clampedErrorFrameAnchorsTopRight() {
        let stageFrame = CGRect(x: 1100, y: 400, width: 800, height: 600)
        let errorFrame = StageWindowGeometry.clampedErrorFrame(
            from: stageFrame,
            visibleFrame: primaryScreen
        )
        #expect(errorFrame == CGRect(x: 1520, y: 880, width: 380, height: 120))
        #expect(errorFrame.maxX == stageFrame.maxX)
        #expect(errorFrame.maxY == stageFrame.maxY)

        let compactNearLeft = CGRect(x: -1440, y: 200, width: 340, height: 240)
        let clampedOnSecondary = StageWindowGeometry.clampedErrorFrame(
            from: compactNearLeft,
            visibleFrame: negativeSecondaryScreen
        )
        #expect(clampedOnSecondary.size == StageWindowGeometry.defaultErrorSize)
        #expect(clampedOnSecondary.minX == negativeSecondaryScreen.minX)
        #expect(clampedOnSecondary.maxY == compactNearLeft.maxY)
    }
}
