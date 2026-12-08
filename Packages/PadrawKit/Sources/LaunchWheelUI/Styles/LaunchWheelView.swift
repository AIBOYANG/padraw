import SwiftUI

struct LaunchWheelView: View {
    static let canvasSize = LaunchWheelMetrics.canvasSize
    static let outerRadius: CGFloat = LaunchWheelMetrics.outerRadius
    static let deadZoneRadius: CGFloat = LaunchWheelMetrics.deadZoneRadius
    static let visibleEdgeRadius: CGFloat = LaunchWheelMetrics.visibleEdgeRadius

    let state: LaunchWheelDisplayState

    var body: some View {
        Group {
            switch state.activeStyle {
            case .liquidGlass:
                LiquidGlassWheelView(state: state)
            case .floatingPetals:
                FloatingPetalsWheelView(state: state)
            }
        }
        .frame(width: Self.canvasSize.width, height: Self.canvasSize.height)
        .background(Color.clear)
        .preferredColorScheme(.dark)
    }
}
