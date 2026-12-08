import SwiftUI

public enum PadrawSurface {
    public static let panelCornerRadius: CGFloat = 14
    public static let controlCornerRadius: CGFloat = 8
    public static let borderLineWidth: CGFloat = 1

    public static let dividerStroke = Color.white.opacity(0.13)

    public static let borderTopHighlight = Color.white.opacity(0.24)
    public static let borderMidEdge = Color.white.opacity(0.11)
    public static let borderBottomEdge = Color.white.opacity(0.05)

    public static var specularBorderGradient: LinearGradient {
        LinearGradient(
            colors: [borderTopHighlight, borderMidEdge, borderBottomEdge],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    public static let controlFill = Color.white.opacity(0.08)
    public static let controlHoverFill = Color.white.opacity(0.15)
    public static let controlPressedFill = Color.white.opacity(0.20)
    public static let controlBorder = Color.white.opacity(0.12)
    public static let controlHoverBorder = Color.white.opacity(0.24)

    public static let highlightTint = Color(red: 0.56, green: 0.93, blue: 1.0)
    public static let highlightFillSoft = Color(red: 0.42, green: 0.88, blue: 1.0, opacity: 0.14)
    public static let highlightFillStrong = Color(red: 0.35, green: 0.84, blue: 1.0, opacity: 0.26)
}
