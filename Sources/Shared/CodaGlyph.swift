import CoreGraphics

/// The Coda mark: a high-contrast serif "O" crossed by a tall vertical stroke and a wide
/// horizontal stroke, with slightly flared, rounded ends for a hand-drawn feel.
///
/// Geometry is defined in "tile units": 1.0 is the side of the app icon tile the mark sits on,
/// centred on the origin. `Scripts/IconGen` uses this same file to render the app icons, and the
/// menu bar draws it as a template image, so all three stay in step.
public enum CodaGlyph {
    /// Extra weight for small renderings (menu bar, 16–32 px icons), in tile units.
    /// 0 is the full-size drawing.
    public struct Weight: Sendable {
        public var bar: CGFloat
        public var hairline: CGFloat
        /// Horizontal stretch of the "O" and the cross stroke (1 = the app icon's proportions).
        public var widen: CGFloat
        /// Extra weight on the thick sides of the "O", in tile units.
        public var side: CGFloat

        public init(bar: CGFloat = 0, hairline: CGFloat = 0, widen: CGFloat = 1, side: CGFloat = 0) {
            self.bar = bar
            self.hairline = hairline
            self.widen = widen
            self.side = side
        }

        public static let regular = Weight()
        public static let small = Weight(bar: 0.022, hairline: 0.018)
        /// Lighter and wider than the app icon, so it sits evenly with other menu bar icons.
        public static let menuBar = Weight(bar: -0.006, hairline: -0.004, widen: 1.22, side: -0.02)
        /// For the small mark inside the menu bar ring: weighted so its hairlines hold at ~10 pt.
        public static let ringInset = Weight(bar: 0.024, hairline: 0.02, widen: 1.15, side: -0.005)
    }

    /// Height of the mark (vertical stroke, end to end) in tile units.
    public static let height: CGFloat = 0.774
    /// Width of the mark (horizontal stroke, end to end) in tile units.
    public static let width: CGFloat = 0.684

    /// The "O" (thick sides, hairline top and bottom), in tile units centred on the origin.
    /// Fill it with the even-odd rule.
    public static func ovalPath(weight: Weight = .regular) -> CGPath {
        let ring = CGMutablePath()
        let outerRX = 0.252 * weight.widen
        ring.addEllipse(in: CGRect(x: -outerRX, y: -0.300, width: outerRX * 2, height: 0.600))
        let innerRY = 0.252 - weight.hairline
        let innerRX = 0.127 * weight.widen - weight.hairline * 0.4 - weight.side
        ring.addEllipse(in: CGRect(x: -innerRX, y: -innerRY, width: innerRX * 2, height: innerRY * 2))
        return ring
    }

    /// The vertical and horizontal strokes, in tile units centred on the origin.
    public static func crossPath(weight: Weight = .regular) -> CGPath {
        let path = CGMutablePath()
        path.addPath(taperedBar(
            from: CGPoint(x: 0, y: -height / 2 + 0.03),
            to: CGPoint(x: 0, y: height / 2 - 0.03),
            endWidth: 0.060 + weight.bar,
            midWidth: 0.046 + weight.bar
        ))
        path.addPath(taperedBar(
            from: CGPoint(x: -width * weight.widen / 2 + 0.029, y: 0),
            to: CGPoint(x: width * weight.widen / 2 - 0.029, y: 0),
            endWidth: 0.058 + weight.bar,
            midWidth: 0.046 + weight.bar
        ))
        return path
    }

    /// Fills the mark with the context's current fill colour.
    /// - Parameters:
    ///   - center: where the middle of the mark goes, in context coordinates.
    ///   - tile: how many context points one tile unit is.
    public static func fill(in context: CGContext, center: CGPoint, tile: CGFloat, weight: Weight = .regular) {
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: tile, y: tile)
        context.addPath(ovalPath(weight: weight))
        context.fillPath(using: .evenOdd)
        context.addPath(crossPath(weight: weight))
        context.fillPath()
        context.restoreGState()
    }

    /// A stroke from `a` to `b` that is `endWidth` wide at its rounded ends and pinches to
    /// `midWidth` in the middle.
    private static func taperedBar(from a: CGPoint, to b: CGPoint, endWidth: CGFloat, midWidth: CGFloat) -> CGPath {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = (dx * dx + dy * dy).squareRoot()
        let ux = dx / length, uy = dy / length
        let nx = -uy, ny = ux // left-hand normal
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        let r = endWidth / 2
        // Quadratic control offset so the side passes through midWidth/2 at the middle.
        let c = midWidth - r
        let angle = atan2(ny, nx)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: a.x + nx * r, y: a.y + ny * r))
        path.addQuadCurve(
            to: CGPoint(x: b.x + nx * r, y: b.y + ny * r),
            control: CGPoint(x: mid.x + nx * c, y: mid.y + ny * c)
        )
        path.addArc(center: b, radius: r, startAngle: angle, endAngle: angle - .pi, clockwise: true)
        path.addQuadCurve(
            to: CGPoint(x: a.x - nx * r, y: a.y - ny * r),
            control: CGPoint(x: mid.x - nx * c, y: mid.y - ny * c)
        )
        path.addArc(center: a, radius: r, startAngle: angle - .pi, endAngle: angle - 2 * .pi, clockwise: true)
        path.closeSubpath()
        return path
    }
}
