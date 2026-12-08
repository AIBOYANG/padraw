import AppKit
import Darwin

@MainActor
final class StageResizeHandleView: NSView {
    let edge: StageResizeEdge
    var onMouseDown: ((NSEvent) -> Void)?
    var onHoverChange: ((Bool) -> Void)?

    private var cursorTrackingArea: NSTrackingArea?

    init(edge: StageResizeEdge) {
        self.edge = edge
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let cursorTrackingArea {
            removeTrackingArea(cursorTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        cursorTrackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard !isHidden else { return }
        let cursor = edge.cursor
        for rect in cursorRectsInBounds() where !rect.isEmpty {
            addCursorRect(rect, cursor: cursor)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        guard !isHidden else {
            super.cursorUpdate(with: event)
            return
        }
        let localPoint = convert(event.locationInWindow, from: nil)
        if cursorRectsInBounds().contains(where: { $0.contains(localPoint) }) {
            edge.cursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isHidden else { return }
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?(event)
    }

    private func cursorRectsInBounds() -> [CGRect] {
        guard bounds.width > 0, bounds.height > 0 else { return [] }
        let t = min(StageWindowGeometry.edgeThickness, bounds.width, bounds.height)
        let sq = min(StageWindowGeometry.cornerSquare, bounds.width, bounds.height)
        let w = bounds.width
        let h = bounds.height

        switch edge {
        case .left, .right, .top, .bottom:
            return [bounds]
        case .bottomLeft:
            return [
                CGRect(x: 0, y: 0, width: t, height: h),
                CGRect(x: 0, y: 0, width: w, height: t),
                CGRect(x: 0, y: 0, width: sq, height: sq),
            ]
        case .bottomRight:
            return [
                CGRect(x: w - t, y: 0, width: t, height: h),
                CGRect(x: 0, y: 0, width: w, height: t),
                CGRect(x: w - sq, y: 0, width: sq, height: sq),
            ]
        case .topLeft:
            return [
                CGRect(x: 0, y: 0, width: t, height: h),
                CGRect(x: 0, y: h - t, width: w, height: t),
                CGRect(x: 0, y: h - sq, width: sq, height: sq),
            ]
        case .topRight:
            return [
                CGRect(x: w - t, y: 0, width: t, height: h),
                CGRect(x: 0, y: h - t, width: w, height: t),
                CGRect(x: w - sq, y: h - sq, width: sq, height: sq),
            ]
        }
    }
}

enum BackgroundCursorBridge {
    private typealias MainConnectionIDFn = @convention(c) () -> UInt32
    private typealias SetConnectionPropertyFn = @convention(c) (UInt32, UInt32, CFString, CFTypeRef) -> Int32

    @MainActor private static var hasAttempted = false

    @MainActor
    static func enableIfAvailable() {
        guard !hasAttempted else { return }
        hasAttempted = true
        guard let handle = dlopen(nil, RTLD_NOW) else { return }
        defer { dlclose(handle) }
        guard let mainSym = dlsym(handle, "CGSMainConnectionID"),
              let setSym = dlsym(handle, "CGSSetConnectionProperty") else {
            return
        }
        let mainConnectionID = unsafeBitCast(mainSym, to: MainConnectionIDFn.self)
        let setConnectionProperty = unsafeBitCast(setSym, to: SetConnectionPropertyFn.self)
        let cid = mainConnectionID()
        _ = setConnectionProperty(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}

extension StageResizeEdge {
    var cursor: NSCursor {
        let position: NSCursor.FrameResizePosition = switch self {
        case .left: .left
        case .right: .right
        case .top: .top
        case .bottom: .bottom
        case .topLeft: .topLeft
        case .topRight: .topRight
        case .bottomLeft: .bottomLeft
        case .bottomRight: .bottomRight
        }
        return NSCursor.frameResize(position: position, directions: .all)
    }
}
