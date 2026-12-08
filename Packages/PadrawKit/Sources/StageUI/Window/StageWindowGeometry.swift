import AppKit
import CoreGraphics

public nonisolated enum StageResizeEdge: Hashable, Sendable, CaseIterable {
    case left
    case right
    case top
    case bottom
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    public var isCorner: Bool {
        switch self {
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            return true
        case .left, .right, .top, .bottom:
            return false
        }
    }

    public var resizesLeft: Bool {
        switch self {
        case .left, .topLeft, .bottomLeft:
            return true
        case .right, .top, .bottom, .topRight, .bottomRight:
            return false
        }
    }

    public var resizesRight: Bool {
        switch self {
        case .right, .topRight, .bottomRight:
            return true
        case .left, .top, .bottom, .topLeft, .bottomLeft:
            return false
        }
    }

    public var resizesTop: Bool {
        switch self {
        case .top, .topLeft, .topRight:
            return true
        case .left, .right, .bottom, .bottomLeft, .bottomRight:
            return false
        }
    }

    public var resizesBottom: Bool {
        switch self {
        case .bottom, .bottomLeft, .bottomRight:
            return true
        case .left, .right, .top, .topLeft, .topRight:
            return false
        }
    }
}

public nonisolated enum StageWindowGeometry {
    public static let defaultStageSize = NSSize(width: 480, height: 396)
    public static let minimumStageSize = NSSize(width: 340, height: 240)
    public static let maximumStageSize = NSSize(width: 1440, height: 1080)
    public static let defaultErrorSize = NSSize(width: 380, height: 120)
    public static let minimumErrorSize = NSSize(width: 320, height: 96)

    public static let edgeThickness: CGFloat = 6
    public static let cornerArmLength: CGFloat = 16
    public static let cornerSquare: CGFloat = 10
    public static let screenMargin: CGFloat = 20

    public static func effectiveMaximumStageSize(
        in visibleFrame: CGRect,
        minSize: CGSize = minimumStageSize,
        maxSize: CGSize = maximumStageSize
    ) -> CGSize {
        let usableWidth = max(0, floor(visibleFrame.width - screenMargin * 2))
        let usableHeight = max(0, floor(visibleFrame.height - screenMargin * 2))
        let width = min(floor(maxSize.width), usableWidth > 0 ? usableWidth : floor(visibleFrame.width))
        let height = min(floor(maxSize.height), usableHeight > 0 ? usableHeight : floor(visibleFrame.height))
        return CGSize(
            width: max(min(ceil(minSize.width), floor(visibleFrame.width)), width),
            height: max(min(ceil(minSize.height), floor(visibleFrame.height)), height)
        )
    }

    public static func clampedCommittedSize(
        _ size: CGSize,
        minSize: CGSize = minimumStageSize,
        maxSize: CGSize = maximumStageSize
    ) -> CGSize {
        let maxW = floor(maxSize.width)
        let maxH = floor(maxSize.height)
        let minW = min(ceil(minSize.width), maxW)
        let minH = min(ceil(minSize.height), maxH)
        return CGSize(
            width: min(max(size.width.rounded(), minW), maxW),
            height: min(max(size.height.rounded(), minH), maxH)
        )
    }

    /// Hit-tests a point in AppKit bottom-left view bounds coordinates against the 8 resize zones.
    /// Corners take priority over straight edges; interior content/button area (`x >= 12 && y >= 9`
    /// inset from all four sides) always returns `nil`.
    public static func hitTestResizeEdge(point: CGPoint, in bounds: CGRect) -> StageResizeEdge? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        guard point.x >= bounds.minX, point.x <= bounds.maxX,
              point.y >= bounds.minY, point.y <= bounds.maxY else {
            return nil
        }

        let leftDist = point.x - bounds.minX
        let rightDist = bounds.maxX - point.x
        let bottomDist = point.y - bounds.minY
        let topDist = bounds.maxY - point.y

        if matchesCorner(horizontalDistance: leftDist, verticalDistance: bottomDist) {
            return .bottomLeft
        }
        if matchesCorner(horizontalDistance: rightDist, verticalDistance: bottomDist) {
            return .bottomRight
        }
        if matchesCorner(horizontalDistance: leftDist, verticalDistance: topDist) {
            return .topLeft
        }
        if matchesCorner(horizontalDistance: rightDist, verticalDistance: topDist) {
            return .topRight
        }

        if leftDist < edgeThickness {
            return .left
        }
        if rightDist < edgeThickness {
            return .right
        }
        if bottomDist < edgeThickness {
            return .bottom
        }
        if topDist < edgeThickness {
            return .top
        }

        return nil
    }

    public static func primaryVisibleFrame(
        for frame: CGRect,
        in screenVisibleFrames: [CGRect]
    ) -> CGRect? {
        guard !screenVisibleFrames.isEmpty else { return nil }
        var bestFrame: CGRect?
        var bestArea: CGFloat = 0
        for candidate in screenVisibleFrames {
            let intersection = frame.intersection(candidate)
            guard !intersection.isNull, !intersection.isEmpty else { continue }
            let area = intersection.width * intersection.height
            if area > bestArea {
                bestArea = area
                bestFrame = candidate
            }
        }
        if let bestFrame {
            return bestFrame
        }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if let containing = screenVisibleFrames.first(where: { $0.contains(center) }) {
            return containing
        }
        return screenVisibleFrames.first
    }

    public static func resizedFrame(
        from initialFrame: CGRect,
        edge: StageResizeEdge,
        pointerDelta: CGSize,
        minSize: CGSize = minimumStageSize,
        maxSize: CGSize = maximumStageSize,
        visibleFrame: CGRect
    ) -> CGRect {
        var minX = initialFrame.minX.rounded()
        var maxX = initialFrame.maxX.rounded()
        var minY = initialFrame.minY.rounded()
        var maxY = initialFrame.maxY.rounded()

        let initialW = maxX - minX
        let initialH = maxY - minY

        let visMinX = ceil(visibleFrame.minX)
        let visMaxX = floor(visibleFrame.maxX)
        let visMinY = ceil(visibleFrame.minY)
        let visMaxY = floor(visibleFrame.maxY)

        let minW = ceil(minSize.width)
        let maxW = max(floor(maxSize.width), initialW)
        let minH = ceil(minSize.height)
        let maxH = max(floor(maxSize.height), initialH)

        if edge.resizesLeft {
            let anchorRight = maxX
            let effectiveVisMinX = min(visMinX, minX)
            let maxAvailableWidth = max(minW, anchorRight - effectiveVisMinX)
            let upperW = max(minW, min(maxW, maxAvailableWidth))
            let proposedW = ((anchorRight - initialFrame.minX) - pointerDelta.width).rounded()
            let clampedW = min(max(proposedW, minW), upperW)
            minX = anchorRight - clampedW
        } else if edge.resizesRight {
            let anchorLeft = minX
            let effectiveVisMaxX = max(visMaxX, maxX)
            let maxAvailableWidth = max(minW, effectiveVisMaxX - anchorLeft)
            let upperW = max(minW, min(maxW, maxAvailableWidth))
            let proposedW = ((initialFrame.maxX - anchorLeft) + pointerDelta.width).rounded()
            let clampedW = min(max(proposedW, minW), upperW)
            maxX = anchorLeft + clampedW
        }

        if edge.resizesBottom {
            let anchorTop = maxY
            let effectiveVisMinY = min(visMinY, minY)
            let maxAvailableHeight = max(minH, anchorTop - effectiveVisMinY)
            let upperH = max(minH, min(maxH, maxAvailableHeight))
            let proposedH = ((anchorTop - initialFrame.minY) - pointerDelta.height).rounded()
            let clampedH = min(max(proposedH, minH), upperH)
            minY = anchorTop - clampedH
        } else if edge.resizesTop {
            let anchorBottom = minY
            let effectiveVisMaxY = max(visMaxY, maxY)
            let maxAvailableHeight = max(minH, effectiveVisMaxY - anchorBottom)
            let upperH = max(minH, min(maxH, maxAvailableHeight))
            let proposedH = ((initialFrame.maxY - anchorBottom) + pointerDelta.height).rounded()
            let clampedH = min(max(proposedH, minH), upperH)
            maxY = anchorBottom + clampedH
        }

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    public static func anchoredTopRightFrame(
        preferredSize: CGSize,
        minSize: CGSize = minimumStageSize,
        maxSize: CGSize = maximumStageSize,
        visibleFrame: CGRect
    ) -> CGRect {
        let visMinX = ceil(visibleFrame.minX)
        let visMaxX = floor(visibleFrame.maxX)
        let visMinY = ceil(visibleFrame.minY)
        let visMaxY = floor(visibleFrame.maxY)
        let fullWidth = max(0, visMaxX - visMinX)
        let fullHeight = max(0, visMaxY - visMinY)

        let insetWidth = max(0, fullWidth - screenMargin * 2)
        let insetHeight = max(0, fullHeight - screenMargin * 2)

        let maxAllowedW = min(floor(maxSize.width), insetWidth > 0 ? insetWidth : fullWidth)
        let maxAllowedH = min(floor(maxSize.height), insetHeight > 0 ? insetHeight : fullHeight)
        let minAllowedW = min(ceil(minSize.width), maxAllowedW)
        let minAllowedH = min(ceil(minSize.height), maxAllowedH)

        let width = min(max(preferredSize.width.rounded(), minAllowedW), maxAllowedW)
        let height = min(max(preferredSize.height.rounded(), minAllowedH), maxAllowedH)

        let proposedX = (visMaxX - screenMargin - width).rounded()
        let proposedY = (visMaxY - screenMargin - height).rounded()

        let originX = min(max(proposedX, visMinX), max(visMinX, visMaxX - width))
        let originY = min(max(proposedY, visMinY), max(visMinY, visMaxY - height))

        return CGRect(x: originX, y: originY, width: width, height: height)
    }

    public static func resetFrame(
        from currentFrame: CGRect,
        defaultSize: CGSize = defaultStageSize,
        visibleFrame: CGRect
    ) -> CGRect {
        topRightAnchoredFrame(
            from: currentFrame,
            targetSize: defaultSize,
            visibleFrame: visibleFrame
        )
    }

    public static func clampedErrorFrame(
        from currentFrame: CGRect,
        errorSize: CGSize = defaultErrorSize,
        visibleFrame: CGRect
    ) -> CGRect {
        topRightAnchoredFrame(
            from: currentFrame,
            targetSize: errorSize,
            visibleFrame: visibleFrame
        )
    }

    private static func matchesCorner(
        horizontalDistance: CGFloat,
        verticalDistance: CGFloat
    ) -> Bool {
        (horizontalDistance < cornerSquare && verticalDistance < cornerSquare)
            || (horizontalDistance < edgeThickness && verticalDistance < cornerArmLength)
            || (verticalDistance < edgeThickness && horizontalDistance < cornerArmLength)
    }

    private static func topRightAnchoredFrame(
        from currentFrame: CGRect,
        targetSize: CGSize,
        visibleFrame: CGRect
    ) -> CGRect {
        let visMinX = ceil(visibleFrame.minX)
        let visMaxX = floor(visibleFrame.maxX)
        let visMinY = ceil(visibleFrame.minY)
        let visMaxY = floor(visibleFrame.maxY)

        let maxWidth = max(0, visMaxX - visMinX)
        let maxHeight = max(0, visMaxY - visMinY)

        let width = min(targetSize.width.rounded(), maxWidth)
        let height = min(targetSize.height.rounded(), maxHeight)

        let proposedX = (currentFrame.maxX - width).rounded()
        let proposedY = (currentFrame.maxY - height).rounded()

        let originX = min(max(proposedX, visMinX), max(visMinX, visMaxX - width))
        let originY = min(max(proposedY, visMinY), max(visMinY, visMaxY - height))

        return CGRect(x: originX, y: originY, width: width, height: height)
    }
}
