import SwiftUI
import WidgetKit

extension CodaTheme {
    /// Terracotta coral from the Coda icon sheet (#E7633F).
    static let coral = Color(red: 0.906, green: 0.388, blue: 0.247)
    static let coralLight = Color(red: 0.941, green: 0.498, blue: 0.369)
}

private func glyphTransform(in rect: CGRect) -> CGAffineTransform {
    let tile = rect.height / CodaGlyph.height
    return CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: tile, y: tile)
}

private struct CodaOvalShape: Shape {
    var weight: CodaGlyph.Weight
    func path(in rect: CGRect) -> Path {
        Path(CodaGlyph.ovalPath(weight: weight)).applying(glyphTransform(in: rect))
    }
}

private struct CodaCrossShape: Shape {
    var weight: CodaGlyph.Weight
    func path(in rect: CGRect) -> Path {
        Path(CodaGlyph.crossPath(weight: weight)).applying(glyphTransform(in: rect))
    }
}

/// The Coda mark, filled with the current foreground style. Size it by height.
struct CodaMark: View {
    var weight: CodaGlyph.Weight = .regular

    var body: some View {
        ZStack {
            CodaOvalShape(weight: weight).fill(style: FillStyle(eoFill: true))
            CodaCrossShape(weight: weight).fill()
        }
        .aspectRatio(CodaGlyph.width * weight.widen / CodaGlyph.height, contentMode: .fit)
    }
}

/// Concept 1: a ring around the Coda mark that fills clockwise from the top with what's left.
/// With no data, or nothing left, the track is drawn dashed.
struct CodaRingGauge<Center: View>: View {
    /// Fraction left, 0...1, or nil when there's no data yet.
    let fraction: Double?
    var lineWidth: CGFloat
    var ringColor: Color
    var trackColor: Color
    /// Marks the ring as the accent in tinted / Lock Screen rendering.
    var accentRing: Bool = false
    @ViewBuilder var center: () -> Center

    private var isEmpty: Bool { (fraction ?? 0) <= 0.001 }

    var body: some View {
        ZStack {
            Circle()
                .inset(by: lineWidth / 2)
                .stroke(
                    trackColor,
                    style: isEmpty
                        ? StrokeStyle(lineWidth: lineWidth * 0.75, lineCap: .round, dash: [0.1, lineWidth * 2.1])
                        : StrokeStyle(lineWidth: lineWidth)
                )
            if !isEmpty, let fraction {
                progressRing(fraction: min(max(fraction, 0.03), 1))
            }
            center()
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func progressRing(fraction: Double) -> some View {
        let ring = Circle()
            .inset(by: lineWidth / 2)
            .trim(from: 0, to: fraction)
            .stroke(ringColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
        if accentRing {
            ring.widgetAccentable()
        } else {
            ring
        }
    }
}
