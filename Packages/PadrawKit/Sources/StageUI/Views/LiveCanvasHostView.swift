import AppKit
import SwiftUI

@MainActor
struct LiveCanvasHostView: NSViewRepresentable {
    let canvasView: NSView

    func makeNSView(context: Context) -> LiveCanvasContainerView {
        let container = LiveCanvasContainerView()
        container.mount(canvasView)
        return container
    }

    func updateNSView(_ container: LiveCanvasContainerView, context: Context) {
        container.mount(canvasView)
    }

    static func dismantleNSView(_ container: LiveCanvasContainerView, coordinator: ()) {
        container.unmount()
    }
}

@MainActor
final class LiveCanvasContainerView: NSView {
    private weak var hostedCanvas: NSView?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        hostedCanvas?.frame = bounds
    }

    func mount(_ canvasView: NSView) {
        if hostedCanvas === canvasView, canvasView.superview === self {
            canvasView.frame = bounds
            return
        }

        unmount()

        if canvasView.superview != nil, canvasView.superview !== self {
            canvasView.removeFromSuperview()
        }

        canvasView.translatesAutoresizingMaskIntoConstraints = true
        canvasView.autoresizingMask = [.width, .height]
        canvasView.frame = bounds
        addSubview(canvasView)
        hostedCanvas = canvasView
    }

    func unmount() {
        if let existing = hostedCanvas, existing.superview === self {
            existing.removeFromSuperview()
        }
        hostedCanvas = nil
    }
}
