import AnnotationModel
import CoreGraphics
import Foundation

public struct TextEffects: Equatable {
    public let outline: RGBAColor
    public let pointSize: CGFloat
    // Stroke straddles the glyph edge. The second pass covers its inner half.
    public static let strokePercent = 20.0

    public init(color: RGBAColor, pointSize: CGFloat) {
        outline = color.contrastingOutline
        self.pointSize = pointSize
    }

    public func draw(in context: CGContext, bounds: CGRect, content: () -> Void) {
        let transform = context.ctm
        let pixels = pointSize * sqrt(abs(transform.a * transform.d - transform.b * transform.c))
        context.saveGState()
        context.setLineJoin(.round)
        context.setShadow(offset: CGSize(width: 0, height: -pixels * 0.05),
                          blur: pixels * 0.08, color: CGColor(gray: 0, alpha: 0.4))
        let margin = pointSize * 0.5 + 2
        context.beginTransparencyLayer(in: bounds.insetBy(dx: -margin, dy: -margin), auxiliaryInfo: nil)
        content()
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

extension RGBAColor {
    var contrastingOutline: RGBAColor {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        return luminance >= 0.5 ? .black : .white
    }
}
