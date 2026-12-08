import AppKit
import SwiftUI

nonisolated struct CenteredCircle: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let origin = CGPoint(x: rect.midX - radius, y: rect.midY - radius)
        return Path(ellipseIn: CGRect(origin: origin, size: CGSize(width: radius * 2, height: radius * 2)))
    }
}

private nonisolated struct InvertedShapeMask<S: Shape>: Shape {
    let shape: S

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        path.addPath(shape.path(in: rect))
        return path
    }
}

struct ExternalShapeShadow<S: Shape>: View {
    let shape: S
    let ambientColor: Color
    let ambientRadius: CGFloat
    let ambientYOffset: CGFloat
    let contactColor: Color
    let contactRadius: CGFloat
    let contactYOffset: CGFloat
    var canvasSize: CGSize = LaunchWheelMetrics.canvasSize

    var body: some View {
        shape
            .fill(Color.black)
            .shadow(color: ambientColor, radius: ambientRadius, y: ambientYOffset)
            .shadow(color: contactColor, radius: contactRadius, y: contactYOffset)
            .mask {
                InvertedShapeMask(shape: shape)
                    .fill(style: FillStyle(eoFill: true))
            }
            .frame(width: canvasSize.width, height: canvasSize.height)
            .allowsHitTesting(false)
    }
}

nonisolated struct SectorWedge: Shape {
    let inner: CGFloat
    let outer: CGFloat
    let start: Angle
    let end: Angle

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

nonisolated struct SectorOuterArc: Shape {
    let radius: CGFloat
    let start: Angle
    let end: Angle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: radius,
            startAngle: start,
            endAngle: end,
            clockwise: false
        )
        return path
    }
}

nonisolated struct RoundedAnnularPetal: Shape {
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    let startDegrees: Double
    let endDegrees: Double
    let innerCornerRadius: CGFloat
    let outerCornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let startRad = startDegrees * .pi / 180.0
        let endRad = endDegrees * .pi / 180.0
        let spanRad = endRad - startRad

        let maxRadialCorner = max(0, (outerRadius - innerRadius) * 0.45)
        let rOut = min(outerCornerRadius, maxRadialCorner)
        let rIn = min(innerCornerRadius, maxRadialCorner)

        let dOut = outerRadius - rOut
        let dIn = innerRadius + rIn
        let deltaOut = min(asin(min(1.0, Double(rOut / max(dOut, 1)))), spanRad * 0.42)
        let deltaIn = min(asin(min(1.0, Double(rIn / max(dIn, 1)))), spanRad * 0.42)

        func polar(_ r: CGFloat, _ angle: Double) -> CGPoint {
            CGPoint(
                x: center.x + CGFloat(cos(angle)) * r,
                y: center.y + CGFloat(sin(angle)) * r
            )
        }

        let startOuterCenter = polar(dOut, startRad + deltaOut)
        let endOuterCenter = polar(dOut, endRad - deltaOut)
        let endInnerCenter = polar(dIn, endRad - deltaIn)
        let startInnerCenter = polar(dIn, startRad + deltaIn)

        var path = Path()

        path.addArc(
            center: startOuterCenter,
            radius: rOut,
            startAngle: .radians(startRad - .pi / 2),
            endAngle: .radians(startRad + deltaOut),
            clockwise: false
        )

        path.addArc(
            center: center,
            radius: outerRadius,
            startAngle: .radians(startRad + deltaOut),
            endAngle: .radians(endRad - deltaOut),
            clockwise: false
        )

        path.addArc(
            center: endOuterCenter,
            radius: rOut,
            startAngle: .radians(endRad - deltaOut),
            endAngle: .radians(endRad + .pi / 2),
            clockwise: false
        )

        path.addArc(
            center: endInnerCenter,
            radius: rIn,
            startAngle: .radians(endRad + .pi / 2),
            endAngle: .radians(endRad - deltaIn + .pi),
            clockwise: false
        )

        path.addArc(
            center: center,
            radius: innerRadius,
            startAngle: .radians(endRad - deltaIn),
            endAngle: .radians(startRad + deltaIn),
            clockwise: true
        )

        path.addArc(
            center: startInnerCenter,
            radius: rIn,
            startAngle: .radians(startRad + deltaIn + .pi),
            endAngle: .radians(startRad + 1.5 * .pi),
            clockwise: false
        )

        path.closeSubpath()
        return path
    }
}

nonisolated struct HorizontalMicroShake: GeometryEffect {
    var progress: CGFloat
    var amplitude: CGFloat = 3.5

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard progress > 0, progress < 1 else {
            return ProjectionTransform(.identity)
        }
        let dampened = sin(progress * .pi * 4.0) * (1.0 - progress)
        return ProjectionTransform(CGAffineTransform(translationX: amplitude * dampened, y: 0))
    }
}

nonisolated enum GlassBackdropMaskKind: Equatable, Sendable {
    case circle
    case petal(
        innerRadius: CGFloat,
        outerRadius: CGFloat,
        startDegrees: Double,
        endDegrees: Double,
        innerCornerRadius: CGFloat,
        outerCornerRadius: CGFloat
    )

    func makePath(in rect: CGRect) -> CGPath {
        switch self {
        case .circle:
            return CGPath(ellipseIn: rect, transform: nil)
        case let .petal(inner, outer, start, end, innerCorner, outerCorner):
            return RoundedAnnularPetal(
                innerRadius: inner,
                outerRadius: outer,
                startDegrees: start,
                endDegrees: end,
                innerCornerRadius: innerCorner,
                outerCornerRadius: outerCorner
            ).path(in: rect).cgPath
        }
    }
}

struct NativeGlassShapeBackdrop: NSViewRepresentable {
    let mask: GlassBackdropMaskKind
    var material: NSVisualEffectView.Material = .hudWindow

    final class Coordinator {
        var lastMask: GlassBackdropMaskKind?
        var lastSize: CGSize = .zero
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> MaskedVisualEffectView {
        let view = MaskedVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.maskKind = mask
        return view
    }

    func updateNSView(_ nsView: MaskedVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if context.coordinator.lastMask != mask || context.coordinator.lastSize != nsView.bounds.size {
            nsView.maskKind = mask
            nsView.refreshMaskIfNeeded()
            context.coordinator.lastMask = mask
            context.coordinator.lastSize = nsView.bounds.size
        }
    }
}

final class MaskedVisualEffectView: NSVisualEffectView {
    var maskKind: GlassBackdropMaskKind = .circle
    private var renderedMaskKind: GlassBackdropMaskKind?
    private var renderedMaskSize: CGSize = .zero

    override func layout() {
        super.layout()
        refreshMaskIfNeeded()
    }

    func refreshMaskIfNeeded() {
        let size = bounds.size
        guard size.width > 1, size.height > 1 else { return }
        if renderedMaskKind == maskKind && renderedMaskSize == size {
            return
        }
        renderedMaskKind = maskKind
        renderedMaskSize = size

        let kind = maskKind
        let image = NSImage(size: size, flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.addPath(kind.makePath(in: rect))
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            return true
        }
        image.isTemplate = false
        maskImage = image
    }
}
