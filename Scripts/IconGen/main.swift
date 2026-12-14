// Renders Coda's app icons from the vector mark in Sources/Coda/Views/CodaGlyph.swift.
// Run with Scripts/generate_icons.sh; it writes into Resources/Assets.xcassets/AppIcon.appiconset.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let coral = CGColor(srgbRed: 0xE7 / 255.0, green: 0x63 / 255.0, blue: 0x3F / 255.0, alpha: 1)
let coralLight = CGColor(srgbRed: 0xF0 / 255.0, green: 0x78 / 255.0, blue: 0x55 / 255.0, alpha: 1)
let coralDeep = CGColor(srgbRed: 0xDC / 255.0, green: 0x56 / 255.0, blue: 0x33 / 255.0, alpha: 1)
let paper = CGColor(srgbRed: 0xFB / 255.0, green: 0xF8 / 255.0, blue: 0xF4 / 255.0, alpha: 1)
let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func makeContext(_ px: Int, opaque: Bool) -> CGContext {
    let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: srgb, bitmapInfo: info)!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    return ctx
}

func write(_ ctx: CGContext, to url: URL) {
    let image = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(url.path)") }
}

/// iPhone: a full-bleed opaque square; iOS applies its own corner mask.
func renderIOS(_ px: Int) -> CGContext {
    let s = CGFloat(px)
    let ctx = makeContext(px, opaque: true)
    let gradient = CGGradient(colorsSpace: srgb, colors: [coralLight, coral, coralDeep] as CFArray,
                              locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])
    ctx.setFillColor(white)
    CodaGlyph.fill(in: ctx, center: CGPoint(x: s / 2, y: s / 2), tile: s)
    return ctx
}

/// Mac: the macOS grid — an 824/1024 rounded tile with a soft drop shadow, and a gently raised
/// mark, inside a transparent canvas.
func renderMac(_ px: Int) -> CGContext {
    let s = CGFloat(px)
    let ctx = makeContext(px, opaque: false)
    let small = px <= 32
    let tileSide = s * 824 / 1024
    let tile = CGRect(x: (s - tileSide) / 2, y: (s - tileSide) / 2 + s * 0.006, width: tileSide, height: tileSide)
    let radius = tileSide * 0.2237
    let tilePath = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Drop shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.028,
                  color: CGColor(gray: 0, alpha: 0.30))
    ctx.addPath(tilePath)
    ctx.setFillColor(coral)
    ctx.fillPath()
    ctx.restoreGState()

    // Tile gradient.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: srgb, colors: [coralLight, coral, coralDeep] as CFArray,
                              locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    ctx.restoreGState()

    let weight: CodaGlyph.Weight = small ? .small : .regular
    let center = CGPoint(x: tile.midX, y: tile.midY)
    if !small {
        // Raised look: a soft shadow below the mark.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.010), blur: s * 0.018,
                      color: CGColor(srgbRed: 0.45, green: 0.15, blue: 0.05, alpha: 0.45))
        ctx.setFillColor(paper)
        CodaGlyph.fill(in: ctx, center: center, tile: tileSide, weight: weight)
        ctx.restoreGState()
    }
    ctx.setFillColor(paper)
    CodaGlyph.fill(in: ctx, center: center, tile: tileSide, weight: weight)
    return ctx
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: IconGen <AppIcon.appiconset dir>")
    exit(1)
}
let out = URL(fileURLWithPath: args[1], isDirectory: true)

write(renderIOS(1024), to: out.appendingPathComponent("ios_1024.png"))
for (points, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for scale in scales {
        let name = scale == 1 ? "mac_\(points)x\(points).png" : "mac_\(points)x\(points)@2x.png"
        write(renderMac(points * scale), to: out.appendingPathComponent(name))
    }
}
print("Wrote icons to \(out.path)")
