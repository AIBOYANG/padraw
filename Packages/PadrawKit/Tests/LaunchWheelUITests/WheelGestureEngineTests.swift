import CoreGraphics
@testable import LaunchWheelUI
import PadrawModels
import Testing

struct WheelGestureEngineTests {
    private let center = CGPoint(x: 500, y: 500)

    private func point(angleDegrees: Double, radius: CGFloat) -> CGPoint {
        let radians = angleDegrees * .pi / 180.0
        return CGPoint(
            x: center.x + CGFloat(cos(radians)) * radius,
            y: center.y + CGFloat(sin(radians)) * radius
        )
    }

    @Test("Dead zone around center maps to no sector")
    func deadZoneReturnsNilSector() {
        let engine = WheelGestureEngine(center: center, hasClipboardImage: true)

        #expect(engine.sector(at: center) == nil)
        #expect(engine.sector(at: point(angleDegrees: 90, radius: 21.9)) == nil)
        #expect(engine.sector(at: point(angleDegrees: 90, radius: 22)) == nil)
        #expect(engine.enabledSector(at: center) == nil)
    }

    @Test("Fixed three sectors cover all 360 degrees with exact boundaries")
    func sectorAnglesAndBoundaries() {
        let engine = WheelGestureEngine(center: center, hasClipboardImage: true)

        // Top: [30°, 150°), centered at 90° -> .blankSheet
        #expect(engine.sector(at: point(angleDegrees: 30, radius: 60)) == .blankSheet)
        #expect(engine.sector(at: point(angleDegrees: 90, radius: 60)) == .blankSheet)
        #expect(engine.sector(at: point(angleDegrees: 149.9, radius: 60)) == .blankSheet)

        // Bottom-left: [150°, 270°), centered at 210° -> .clipboardImage
        #expect(engine.sector(at: point(angleDegrees: 150, radius: 60)) == .clipboardImage)
        #expect(engine.sector(at: point(angleDegrees: 210, radius: 60)) == .clipboardImage)
        #expect(engine.sector(at: point(angleDegrees: 269.9, radius: 60)) == .clipboardImage)

        // Bottom-right: [270°, 360°) U [0°, 30°), centered at -30°/330° -> .regionCapture
        #expect(engine.sector(at: point(angleDegrees: 270, radius: 60)) == .regionCapture)
        #expect(engine.sector(at: point(angleDegrees: 330, radius: 60)) == .regionCapture)
        #expect(engine.sector(at: point(angleDegrees: 0, radius: 60)) == .regionCapture)
        #expect(engine.sector(at: point(angleDegrees: 29.9, radius: 60)) == .regionCapture)
    }

    @Test("Disabled clipboard sector stays geometrically mapped but never enabled")
    func disabledClipboardSectorGuard() {
        let engine = WheelGestureEngine(center: center, hasClipboardImage: false)
        let clipboardPoint = point(angleDegrees: 210, radius: 70)

        #expect(engine.sector(at: clipboardPoint) == .clipboardImage)
        #expect(engine.enabledSector(at: clipboardPoint) == nil)
        #expect(engine.enabledSector(at: point(angleDegrees: 90, radius: 70)) == .blankSheet)
        #expect(engine.enabledSector(at: point(angleDegrees: 330, radius: 70)) == .regionCapture)
    }

    @Test("Pointer movement updates hovered sector and ignores dead zone or disabled clipboard")
    func pointerMovedUpdatesHover() {
        var engine = WheelGestureEngine(center: center, hasClipboardImage: false)
        #expect(engine.state == .holdingHotkey)
        #expect(engine.hoveredSector == nil)

        engine.pointerMoved(to: point(angleDegrees: 90, radius: 80))
        #expect(engine.hoveredSector == .blankSheet)

        // Flick past outer radius while holding hotkey stays highlighted
        engine.pointerMoved(to: point(angleDegrees: 330, radius: 220))
        #expect(engine.hoveredSector == .regionCapture)

        // Disabled clipboard sector is never highlighted as selectable
        engine.pointerMoved(to: point(angleDegrees: 210, radius: 80))
        #expect(engine.hoveredSector == nil)

        // Returning to dead zone clears hover
        engine.pointerMoved(to: point(angleDegrees: 90, radius: 60))
        engine.pointerMoved(to: point(angleDegrees: 90, radius: 10))
        #expect(engine.hoveredSector == nil)
    }

    @Test("Hold-and-release commits each enabled sector, including flicks beyond outer radius")
    func holdAndReleaseCommitsEnabledSectors() {
        let cases: [(Double, CGFloat, SketchOrigin)] = [
            (90, 75, .blankSheet),
            (330, 180, .regionCapture),
            (210, 85, .clipboardImage),
        ]

        for (angle, radius, expected) in cases {
            var engine = WheelGestureEngine(center: center, hasClipboardImage: true)
            let target = point(angleDegrees: angle, radius: radius)
            engine.pointerMoved(to: target)

            let decision = engine.hotkeyReleased(at: target)
            #expect(decision == .commit(expected))
            #expect(engine.state == .finished(expected))
        }
    }

    @Test("Releasing hotkey inside dead zone transitions to sticky mode")
    func tapInsideDeadZoneBecomesSticky() {
        var engine = WheelGestureEngine(center: center, hasClipboardImage: true)
        engine.pointerMoved(to: point(angleDegrees: 90, radius: 80))

        let decision = engine.hotkeyReleased(at: point(angleDegrees: 90, radius: 12))
        #expect(decision == .staySticky)
        #expect(engine.state == .stickyWaitingForClick)
        #expect(engine.hoveredSector == nil)
    }

    @Test("Releasing hotkey over disabled clipboard dismisses without committing")
    func holdAndReleaseOverDisabledClipboardDismisses() {
        var engine = WheelGestureEngine(center: center, hasClipboardImage: false)
        let disabledPoint = point(angleDegrees: 210, radius: 80)
        engine.pointerMoved(to: disabledPoint)

        let decision = engine.hotkeyReleased(at: disabledPoint)
        #expect(decision == .dismiss)
        #expect(engine.state == .finished(nil))
        #expect(engine.hoveredSector == nil)
    }

    @Test("Tap-to-stick then hover and click commits each enabled sector")
    func stickyHoverAndClickCommitsEnabledSectors() {
        let cases: [(Double, CGFloat, SketchOrigin)] = [
            (90, 60, .blankSheet),
            (330, 98, .regionCapture),
            (210, 90, .clipboardImage),
        ]

        for (angle, radius, expected) in cases {
            var engine = WheelGestureEngine(center: center, hasClipboardImage: true)
            #expect(engine.hotkeyReleased(at: center) == .staySticky)
            #expect(engine.state == .stickyWaitingForClick)

            let target = point(angleDegrees: angle, radius: radius)
            engine.pointerMoved(to: target)
            #expect(engine.hoveredSector == expected)

            let decision = engine.clicked(at: target)
            #expect(decision == .commit(expected))
            #expect(engine.state == .finished(expected))
        }
    }

    @Test("Clicking disabled clipboard in sticky mode stays sticky without committing")
    func stickyClickOverDisabledClipboardStaysSticky() {
        var engine = WheelGestureEngine(center: center, hasClipboardImage: false)
        #expect(engine.hotkeyReleased(at: center) == .staySticky)

        let disabledPoint = point(angleDegrees: 210, radius: 80)
        engine.pointerMoved(to: disabledPoint)
        #expect(engine.hoveredSector == nil)

        #expect(engine.clicked(at: disabledPoint) == .staySticky)
        #expect(engine.state == .stickyWaitingForClick)

        let blankPoint = point(angleDegrees: 90, radius: 80)
        engine.pointerMoved(to: blankPoint)
        #expect(engine.clicked(at: blankPoint) == .commit(.blankSheet))
    }

    @Test("Clicking outside outer radius or inside dead zone dismisses")
    func outsideClickAndCenterClickDismiss() {
        var outsideEngine = WheelGestureEngine(center: center, hasClipboardImage: true)
        #expect(outsideEngine.hotkeyReleased(at: center) == .staySticky)

        let outsidePoint = point(angleDegrees: 90, radius: 125)
        outsideEngine.pointerMoved(to: outsidePoint)
        #expect(outsideEngine.hoveredSector == nil)
        #expect(outsideEngine.clicked(at: outsidePoint) == .dismiss)
        #expect(outsideEngine.state == .finished(nil))

        var centerEngine = WheelGestureEngine(center: center, hasClipboardImage: true)
        #expect(centerEngine.hotkeyReleased(at: center) == .staySticky)
        #expect(centerEngine.clicked(at: point(angleDegrees: 0, radius: 20)) == .dismiss)
        #expect(centerEngine.state == .finished(nil))
    }

    @Test("Escape dismisses from holding or sticky state and finished state is terminal")
    func escapeDismissesAndFinishedIsTerminal() {
        var holdingEngine = WheelGestureEngine(center: center, hasClipboardImage: true)
        holdingEngine.pointerMoved(to: point(angleDegrees: 90, radius: 70))
        #expect(holdingEngine.escapePressed() == .dismiss)
        #expect(holdingEngine.state == .finished(nil))
        #expect(holdingEngine.hoveredSector == nil)

        // Further inputs after finish do not resurrect or alter the finished result
        holdingEngine.pointerMoved(to: point(angleDegrees: 90, radius: 70))
        #expect(holdingEngine.hoveredSector == nil)
        #expect(holdingEngine.clicked(at: point(angleDegrees: 90, radius: 70)) == .dismiss)

        var stickyEngine = WheelGestureEngine(center: center, hasClipboardImage: true)
        #expect(stickyEngine.hotkeyReleased(at: center) == .staySticky)
        #expect(stickyEngine.escapePressed() == .dismiss)
        #expect(stickyEngine.state == .finished(nil))
    }

    @Test("Screen-edge clamped wheel enters sticky mode when hotkey releases without pointer movement")
    func edgeClampedReleaseWithoutPointerMovementEntersStickyMode() {
        // Cursor is at top-right corner of screen; clamped panel center is shifted 120pt inward
        let initialCursor = CGPoint(x: 1435, y: 895)
        let clampedCenter = CGPoint(x: 1310, y: 770)

        var engine = WheelGestureEngine(
            center: clampedCenter,
            initialCursorPoint: initialCursor,
            hasClipboardImage: true
        )

        // Opening without moving pointer must NOT highlight a sector or accidentally commit on release
        engine.pointerMoved(to: initialCursor)
        #expect(engine.hoveredSector == nil)
        #expect(engine.hotkeyReleased(at: initialCursor) == .staySticky)
        #expect(engine.state == .stickyWaitingForClick)

        // Small jitter within deadZoneRadius from initialCursor also enters sticky mode
        var jitterEngine = WheelGestureEngine(
            center: clampedCenter,
            initialCursorPoint: initialCursor,
            hasClipboardImage: true
        )
        let slightlyMoved = CGPoint(x: initialCursor.x - 10, y: initialCursor.y - 10)
        jitterEngine.pointerMoved(to: slightlyMoved)
        #expect(jitterEngine.hoveredSector == nil)
        #expect(jitterEngine.hotkeyReleased(at: slightlyMoved) == .staySticky)
        #expect(jitterEngine.state == .stickyWaitingForClick)

        // Moving > deadZoneRadius from initialCursor into the top sector commits normally
        var dragEngine = WheelGestureEngine(
            center: clampedCenter,
            initialCursorPoint: initialCursor,
            hasClipboardImage: true
        )
        let topSectorPoint = CGPoint(x: clampedCenter.x, y: clampedCenter.y + 80)
        dragEngine.pointerMoved(to: topSectorPoint)
        #expect(dragEngine.hoveredSector == .blankSheet)
        #expect(dragEngine.hotkeyReleased(at: topSectorPoint) == .commit(.blankSheet))
        #expect(dragEngine.state == .finished(.blankSheet))
    }

    @Test("displaySnapshot derives sticky dead-zone hover, disabled clipboard state, and SwiftUI pointer angle in one place")
    func displaySnapshotComputesPresentationGeometry() throws {
        var engine = WheelGestureEngine(center: center, hasClipboardImage: false)

        // Within pointerDirectionDeadBand -> nil angle, not sticky, not hovering dead zone
        let nearCenter = point(angleDegrees: 90, radius: 4)
        engine.pointerMoved(to: nearCenter)
        let nearSnapshot = engine.displaySnapshot(at: nearCenter)
        #expect(nearSnapshot.hoveredSector == nil)
        #expect(nearSnapshot.isSticky == false)
        #expect(nearSnapshot.isHoveringDeadZone == false)
        #expect(nearSnapshot.hoveredDisabledClipboard == false)
        #expect(nearSnapshot.pointerAngleRadians == nil)

        // Holding over disabled clipboard sector beyond deadZone -> hoveredDisabledClipboard true, hoveredSector nil
        let disabledPoint = point(angleDegrees: 210, radius: 70)
        engine.pointerMoved(to: disabledPoint)
        let disabledSnapshot = engine.displaySnapshot(at: disabledPoint)
        #expect(disabledSnapshot.hoveredSector == nil)
        #expect(disabledSnapshot.hoveredDisabledClipboard == true)
        #expect(disabledSnapshot.pointerAngleRadians != nil)

        // Enter sticky mode and move back into dead zone
        #expect(engine.hotkeyReleased(at: center) == .staySticky)
        let stickyDeadZonePoint = point(angleDegrees: 0, radius: 10)
        engine.pointerMoved(to: stickyDeadZonePoint)
        let deadZoneSnapshot = engine.displaySnapshot(at: stickyDeadZonePoint)
        #expect(deadZoneSnapshot.isSticky == true)
        #expect(deadZoneSnapshot.isHoveringDeadZone == true)
        #expect(deadZoneSnapshot.hoveredSector == nil)
        #expect(abs((deadZoneSnapshot.pointerAngleRadians ?? 99) - 0) < 0.001)

        // Top sector (AppKit +Y) maps to SwiftUI -pi/2
        let topPoint = point(angleDegrees: 90, radius: 60)
        engine.pointerMoved(to: topPoint)
        let topSnapshot = engine.displaySnapshot(at: topPoint)
        #expect(topSnapshot.hoveredSector == .blankSheet)
        #expect(topSnapshot.isHoveringDeadZone == false)
        let topAngle = try #require(topSnapshot.pointerAngleRadians)
        #expect(abs(topAngle - (-.pi / 2)) < 0.001)

        // Outside outerRadius + stickyPointerOuterMargin in sticky mode clears both hover and pointer angle
        let farOutside = point(angleDegrees: 210, radius: engine.outerRadius + WheelGestureEngine.stickyPointerOuterMargin + 5)
        engine.pointerMoved(to: farOutside)
        let outsideSnapshot = engine.displaySnapshot(at: farOutside)
        #expect(outsideSnapshot.hoveredSector == nil)
        #expect(outsideSnapshot.hoveredDisabledClipboard == false)
        #expect(outsideSnapshot.pointerAngleRadians == nil)
    }

    @Test("LaunchWheelTiming keeps exit sleep durations at or above view fade durations")
    func launchWheelTimingExitSleepCoversFadeDuration() {
        #expect(LaunchWheelTiming.exitSleepDuration(for: .regionCapture, reduceMotion: false) == .milliseconds(80))
        #expect(LaunchWheelTiming.exitSleepDuration(for: .regionCapture, reduceMotion: true) == .milliseconds(80))
        #expect(LaunchWheelTiming.exitSleepDuration(for: .blankSheet, reduceMotion: false) == .milliseconds(110))
        #expect(LaunchWheelTiming.exitSleepDuration(for: .blankSheet, reduceMotion: true) == .milliseconds(100))
        #expect(LaunchWheelTiming.exitSleepDuration(for: nil, reduceMotion: false) == .milliseconds(110))
        #expect(LaunchWheelTiming.exitSleepDuration(for: nil, reduceMotion: true) == .milliseconds(100))
        #expect(LaunchWheelTiming.phaseAnimation(for: .entering, reduceMotion: false) == nil)
        #expect(LaunchWheelTiming.phaseAnimation(for: .committing(.regionCapture), reduceMotion: false) != nil)
    }
}
