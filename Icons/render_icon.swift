#!/usr/bin/env swift
// Renders the macOS 27 app icon source (1024x1024 PNG).
// Usage: swift Icons/render_icon.swift Icons/TomatoBarLiquidGlass.png
import AppKit
import CoreGraphics

let outPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Icons/TomatoBarLiquidGlass.png"

let size: CGFloat = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func rgba(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: colorSpace,
        components: [
            CGFloat((hex >> 16) & 0xff) / 255,
            CGFloat((hex >> 8) & 0xff) / 255,
            CGFloat(hex & 0xff) / 255,
            a,
        ]
    )!
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locations)!
}

let ctx = CGContext(
    data: nil,
    width: Int(size),
    height: Int(size),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!

// Work in a top-left origin coordinate system.
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

func colorAt(_ t: CGFloat, _ stops: [(CGFloat, UInt32, CGFloat)]) -> CGColor {
    for i in 0 ..< stops.count - 1 {
        let a = stops[i], b = stops[i + 1]
        if t >= a.0 && t <= b.0 {
            let f = (t - a.0) / max(b.0 - a.0, 0.0001)
            let c1 = rgba(a.1, a.2), c2 = rgba(b.1, b.2)
            let comps1 = c1.components!, comps2 = c2.components!
            return CGColor(
                colorSpace: colorSpace,
                components: (0 ..< 4).map { comps1[$0] + (comps2[$0] - comps1[$0]) * f }
            )!
        }
    }
    return rgba(stops.last!.1, stops.last!.2)
}

// MARK: - Paths

func squircle(center: CGPoint, half: CGFloat, n: CGFloat = 4.6) -> CGPath {
    let path = CGMutablePath()
    let steps = 720
    for i in 0 ... steps {
        let t = CGFloat(i) / CGFloat(steps) * .pi * 2
        let c = cos(t), s = sin(t)
        let x = center.x + half * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = center.y + half * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
        else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}

func tomatoBody() -> CGPath {
    let p = CGMutablePath()
    // Broad, slightly flattened tomato with a dip at the stem.
    p.move(to: CGPoint(x: 512, y: 340))
    p.addCurve(to: CGPoint(x: 706, y: 366),
               control1: CGPoint(x: 574, y: 314),
               control2: CGPoint(x: 646, y: 318))
    p.addCurve(to: CGPoint(x: 822, y: 562),
               control1: CGPoint(x: 782, y: 416),
               control2: CGPoint(x: 830, y: 478))
    p.addCurve(to: CGPoint(x: 690, y: 792),
               control1: CGPoint(x: 814, y: 656),
               control2: CGPoint(x: 774, y: 744))
    p.addCurve(to: CGPoint(x: 512, y: 838),
               control1: CGPoint(x: 622, y: 826),
               control2: CGPoint(x: 566, y: 836))
    p.addCurve(to: CGPoint(x: 334, y: 792),
               control1: CGPoint(x: 458, y: 836),
               control2: CGPoint(x: 402, y: 826))
    p.addCurve(to: CGPoint(x: 202, y: 562),
               control1: CGPoint(x: 250, y: 744),
               control2: CGPoint(x: 210, y: 656))
    p.addCurve(to: CGPoint(x: 318, y: 366),
               control1: CGPoint(x: 194, y: 478),
               control2: CGPoint(x: 242, y: 416))
    p.addCurve(to: CGPoint(x: 512, y: 340),
               control1: CGPoint(x: 378, y: 318),
               control2: CGPoint(x: 450, y: 314))
    p.closeSubpath()
    return p
}

func leaf(base: CGPoint, tip: CGPoint, width: CGFloat, bend: CGFloat) -> CGPath {
    let dx = tip.x - base.x, dy = tip.y - base.y
    let len = hypot(dx, dy)
    let dir = CGPoint(x: dx / len, y: dy / len)
    let perp = CGPoint(x: -dir.y, y: dir.x)

    func pt(_ along: CGFloat, _ side: CGFloat) -> CGPoint {
        CGPoint(
            x: base.x + dir.x * len * along + perp.x * (side + bend * along),
            y: base.y + dir.y * len * along + perp.y * (side + bend * along)
        )
    }

    let p = CGMutablePath()
    p.move(to: pt(0, -width * 0.35))
    p.addCurve(to: tip,
               control1: pt(0.28, -width * 1.05),
               control2: pt(0.72, -width * 0.55))
    p.addCurve(to: pt(0, width * 0.35),
               control1: pt(0.72, width * 0.40),
               control2: pt(0.28, width * 0.70))
    p.closeSubpath()
    return p
}

// MARK: - Background glass tile

let tile = squircle(center: CGPoint(x: 512, y: 512), half: 414)
ctx.saveGState()
ctx.addPath(tile)
ctx.clip()
let bg = gradient(
    [rgba(0xFF9C7C), rgba(0xFF6A55), rgba(0xE13238), rgba(0xB31533)],
    [0, 0.36, 0.72, 1]
)
ctx.drawLinearGradient(
    bg,
    start: CGPoint(x: 180, y: 130),
    end: CGPoint(x: 850, y: 900),
    options: []
)

// Soft light bloom in the upper-left.
let bloom = gradient([rgba(0xFFFFFF, 0.42), rgba(0xFFD2B8, 0.16), rgba(0xFFFFFF, 0)], [0, 0.45, 1])
ctx.drawRadialGradient(
    bloom,
    startCenter: CGPoint(x: 300, y: 250),
    startRadius: 0,
    endCenter: CGPoint(x: 300, y: 250),
    endRadius: 470,
    options: []
)

// Warm bounce light at the bottom-right.
let bounce = gradient([rgba(0xFF8D7B, 0.22), rgba(0xFF8D7B, 0)], [0, 1])
ctx.drawRadialGradient(
    bounce,
    startCenter: CGPoint(x: 760, y: 770),
    startRadius: 0,
    endCenter: CGPoint(x: 760, y: 770),
    endRadius: 320,
    options: []
)
ctx.restoreGState()

// Subtle timer dial behind the tomato.
ctx.saveGState()
let dialCenter = CGPoint(x: 512, y: 525)
ctx.setLineWidth(10)
ctx.setLineCap(.round)
ctx.setStrokeColor(rgba(0xFFFFFF, 0.16))
ctx.addArc(center: dialCenter, radius: 344, startAngle: 0, endAngle: .pi * 2, clockwise: false)
ctx.strokePath()

let arcPath = CGMutablePath()
arcPath.addArc(
    center: dialCenter,
    radius: 344,
    startAngle: -.pi / 2,
    endAngle: -.pi / 2 + .pi * 1.36,
    clockwise: false
)
ctx.setStrokeColor(rgba(0xFFFFFF, 0.42))
ctx.setLineWidth(11)
ctx.addPath(arcPath)
ctx.strokePath()

// End cap dot of the dial arc.
let endAngle = -.pi / 2 + .pi * 1.36
let capPoint = CGPoint(
    x: dialCenter.x + 344 * cos(endAngle),
    y: dialCenter.y + 344 * sin(endAngle)
)
ctx.setFillColor(rgba(0xFFFFFF, 0.86))
ctx.fillEllipse(in: CGRect(x: capPoint.x - 11, y: capPoint.y - 11, width: 22, height: 22))
ctx.restoreGState()

// MARK: - Tomato

let body = tomatoBody()

// Contact shadow on the glass tile.
ctx.saveGState()
ctx.setShadow(
    offset: CGSize(width: 0, height: 26),
    blur: 42,
    color: rgba(0x4A0410, 0.48)
)
ctx.setFillColor(rgba(0x7A0A20, 0.92))
ctx.addPath(body)
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(body)
ctx.clip()

// Base skin gradient: bright warm shoulder to deep crimson base.
let skin = gradient(
    [rgba(0xFF8A63), rgba(0xFF5B46), rgba(0xEF2F2B), rgba(0xC41832), rgba(0x9E0F2B)],
    [0, 0.24, 0.54, 0.82, 1]
)
ctx.drawLinearGradient(
    skin,
    start: CGPoint(x: 300, y: 330),
    end: CGPoint(x: 760, y: 850),
    options: []
)

// Large soft highlight on the upper-left shoulder.
let sheen = gradient(
    [rgba(0xFFE3CE, 0.62), rgba(0xFFB69E, 0.28), rgba(0xFF9B85, 0)],
    [0, 0.45, 1]
)
ctx.saveGState()
ctx.translateBy(x: 396, y: 462)
ctx.rotate(by: -0.38)
ctx.scaleBy(x: 1.55, y: 0.86)
ctx.drawRadialGradient(
    sheen,
    startCenter: .zero,
    startRadius: 0,
    endCenter: .zero,
    endRadius: 190,
    options: []
)
ctx.restoreGState()

// Glossy specular streak.
ctx.saveGState()
ctx.translateBy(x: 366, y: 474)
ctx.rotate(by: -0.48)
let streak = gradient([rgba(0xFFFFFF, 0.72), rgba(0xFFFFFF, 0.12), rgba(0xFFFFFF, 0)], [0, 0.55, 1])
ctx.scaleBy(x: 1, y: 0.42)
ctx.drawRadialGradient(
    streak,
    startCenter: .zero,
    startRadius: 0,
    endCenter: .zero,
    endRadius: 104,
    options: []
)
ctx.restoreGState()

// Deep shade toward the lower-right.
let shade = gradient(
    [rgba(0x8A0A22, 0), rgba(0x8A0A22, 0.14), rgba(0x6E061A, 0.50)],
    [0, 0.42, 1]
)
ctx.drawLinearGradient(
    shade,
    start: CGPoint(x: 410, y: 470),
    end: CGPoint(x: 760, y: 860),
    options: []
)

// Subtle lobe creases: two soft ridges make the silhouette read as a tomato.
func lobeShade(from: CGPoint, to: CGPoint, control: CGPoint, color: CGColor, width: CGFloat) {
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setStrokeColor(color)
    ctx.setLineWidth(width)
    ctx.setShadow(offset: .zero, blur: 26, color: color)
    let p = CGMutablePath()
    p.move(to: from)
    p.addQuadCurve(to: to, control: control)
    ctx.addPath(p)
    ctx.strokePath()
    ctx.restoreGState()
}
lobeShade(
    from: CGPoint(x: 352, y: 382),
    to: CGPoint(x: 326, y: 720),
    control: CGPoint(x: 300, y: 550),
    color: rgba(0xA50F27, 0.20),
    width: 6
)
lobeShade(
    from: CGPoint(x: 664, y: 386),
    to: CGPoint(x: 694, y: 716),
    control: CGPoint(x: 724, y: 548),
    color: rgba(0x8F0A22, 0.22),
    width: 6
)
lobeShade(
    from: CGPoint(x: 420, y: 368),
    to: CGPoint(x: 402, y: 690),
    control: CGPoint(x: 382, y: 530),
    color: rgba(0xFFD0B8, 0.13),
    width: 5
)

// Warm rim light bouncing along the lower edge.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: rgba(0xFF8A70, 0.55))
ctx.setStrokeColor(rgba(0xFFB49C, 0.40))
ctx.setLineWidth(7)
ctx.addPath(body)
ctx.strokePath()
ctx.restoreGState()
ctx.restoreGState()

// MARK: - Stem and calyx

// Stem: gently curved, tapering upward.
func drawStem() {
    let stem = CGMutablePath()
    stem.move(to: CGPoint(x: 512, y: 336))
    stem.addCurve(
        to: CGPoint(x: 548, y: 208),
        control1: CGPoint(x: 516, y: 288),
        control2: CGPoint(x: 528, y: 240)
    )

    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    ctx.setShadow(offset: CGSize(width: 2, height: 8), blur: 12, color: rgba(0x3A1A0A, 0.30))
    ctx.setStrokeColor(rgba(0x2E6A2A))
    ctx.setLineWidth(34)
    ctx.addPath(stem)
    ctx.strokePath()
    ctx.restoreGState()

    // Lighter inner face of the stem.
    let inner = CGMutablePath()
    inner.move(to: CGPoint(x: 506, y: 330))
    inner.addCurve(
        to: CGPoint(x: 541, y: 214),
        control1: CGPoint(x: 509, y: 286),
        control2: CGPoint(x: 521, y: 242)
    )
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setStrokeColor(rgba(0x66B85A, 0.95))
    ctx.setLineWidth(15)
    ctx.addPath(inner)
    ctx.strokePath()

    ctx.setStrokeColor(rgba(0x9ADB86, 0.55))
    ctx.setLineWidth(5)
    ctx.addPath(inner)
    ctx.strokePath()
    ctx.restoreGState()

    // Cut face at the top of the stem.
    ctx.saveGState()
    ctx.translateBy(x: 548, y: 208)
    ctx.rotate(by: 0.32)
    ctx.setFillColor(rgba(0x9BDD84))
    ctx.fillEllipse(in: CGRect(x: -17, y: -10, width: 34, height: 20))
    ctx.setStrokeColor(rgba(0x2F6C2B, 0.55))
    ctx.setLineWidth(4)
    ctx.strokeEllipse(in: CGRect(x: -17, y: -10, width: 34, height: 20))
    ctx.restoreGState()
}

let calyxBase = CGPoint(x: 512, y: 326)

func sepal(tip: CGPoint, width: CGFloat, bend: CGFloat, light: UInt32, dark: UInt32) {
    let path = leaf(base: calyxBase, tip: tip, width: width, bend: bend)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 16, color: rgba(0x4A0812, 0.38))
    ctx.addPath(path)
    ctx.clip()
    let g = gradient([rgba(dark), rgba(0x3E8A38), rgba(light)], [0, 0.55, 1])
    ctx.drawLinearGradient(
        g,
        start: calyxBase,
        end: tip,
        options: []
    )
    ctx.restoreGState()

    // Midrib.
    let p = CGMutablePath()
    let dx = tip.x - calyxBase.x, dy = tip.y - calyxBase.y
    let len = hypot(dx, dy)
    let dir = CGPoint(x: dx / len, y: dy / len)
    let perp = CGPoint(x: -dir.y, y: dir.x)
    let start = CGPoint(x: calyxBase.x + dir.x * len * 0.15, y: calyxBase.y + dir.y * len * 0.15)
    let end = CGPoint(x: calyxBase.x + dir.x * len * 0.82 + perp.x * bend * 0.8,
                      y: calyxBase.y + dir.y * len * 0.82 + perp.y * bend * 0.8)
    let mid = CGPoint(x: calyxBase.x + dir.x * len * 0.48 + perp.x * bend * 0.4,
                      y: calyxBase.y + dir.y * len * 0.48 + perp.y * bend * 0.4)
    p.move(to: start)
    p.addQuadCurve(to: end, control: mid)
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setStrokeColor(rgba(0xD8F6B6, 0.34))
    ctx.setLineWidth(width * 0.10)
    ctx.addPath(p)
    ctx.strokePath()
    ctx.restoreGState()
}

drawStem()

// Back sepals first, then the front drooping one.
sepal(tip: CGPoint(x: 372, y: 238), width: 38, bend: -20, light: 0x7ED36B, dark: 0x2E7430)
sepal(tip: CGPoint(x: 652, y: 238), width: 38, bend: 20, light: 0x7ED36B, dark: 0x2E7430)
sepal(tip: CGPoint(x: 324, y: 374), width: 36, bend: 26, light: 0x6FC85F, dark: 0x2A6D2E)
sepal(tip: CGPoint(x: 700, y: 374), width: 36, bend: -26, light: 0x6FC85F, dark: 0x2A6D2E)
sepal(tip: CGPoint(x: 512, y: 478), width: 42, bend: 0, light: 0x80D46C, dark: 0x2F7832)

// Small center bud where the sepals meet.
ctx.saveGState()
ctx.setFillColor(rgba(0x28652B))
ctx.fillEllipse(in: CGRect(x: 492, y: 306, width: 40, height: 34))
ctx.restoreGState()

// MARK: - Glass rim

ctx.saveGState()
ctx.addPath(tile)
ctx.setLineWidth(7)
ctx.setStrokeColor(rgba(0xFFFFFF, 0.30))
ctx.strokePath()

ctx.addPath(tile)
ctx.setLineWidth(2.5)
ctx.setStrokeColor(rgba(0x8A1326, 0.25))
ctx.strokePath()

// Inner top-left specular rim.
ctx.saveGState()
ctx.addPath(tile)
ctx.clip()
let rimGrad = gradient([rgba(0xFFFFFF, 0.55), rgba(0xFFFFFF, 0.0)], [0, 0.5])
ctx.setLineWidth(16)
ctx.setStrokeColor(rgba(0xFFFFFF, 0.35))
ctx.addPath(squircle(center: CGPoint(x: 512, y: 512), half: 405))
ctx.replacePathWithStrokedPath()
ctx.clip()
ctx.drawLinearGradient(
    rimGrad,
    start: CGPoint(x: 180, y: 160),
    end: CGPoint(x: 600, y: 620),
    options: []
)
ctx.restoreGState()
ctx.restoreGState()

// MARK: - Export

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let png = rep.representation(using: .png, properties: [:])!
let url = URL(fileURLWithPath: outPath)
try! png.write(to: url)
print("wrote \(outPath)")
