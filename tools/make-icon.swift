// Renders Chalk's app icon as a set of PNGs, then packs them with iconutil.
// Everything is drawn as vectors so each size is rendered crisp from scratch.

import Foundation
import CoreGraphics
import ImageIO

let canvas: CGFloat = 1024

// MARK: - helpers

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

struct Rng {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func unit() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double((state >> 11) & 0xFFFF_FFFF) / Double(0xFFFF_FFFF)
    }
    mutating func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
}

/// Superellipse — matches the silhouette macOS uses for app icons much better than a plain rounded rect.
func squircle(center: CGPoint, half: CGFloat, exponent n: CGFloat = 4.6) -> CGPath {
    let path = CGMutablePath()
    let steps = 900
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * .pi * 2
        let ct = cos(t), st = sin(t)
        let x = center.x + half * copysign(pow(abs(ct), 2 / n), ct)
        let y = center.y + half * copysign(pow(abs(st), 2 / n), st)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}

/// Chalk: short overlapping segments with varying pressure, so the line has grain and a dry edge
/// instead of looking like a fat clean vector stroke.
func chalkStroke(_ ctx: CGContext, from a: CGPoint, to b: CGPoint,
                 width: CGFloat, alpha: CGFloat, rng: inout Rng) {
    let dx = b.x - a.x, dy = b.y - a.y
    let len = max(0.001, sqrt(dx * dx + dy * dy))
    let nx = -dy / len, ny = dx / len          // unit normal
    let steps = max(6, Int(len / 11))

    // One continuous grain path: the jitter is connected, so there are no stitched gaps.
    var points: [CGPoint] = []
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let edge = min(1, min(t, 1 - t) * 6)          // keep the ends on their anchors
        let drift = (CGFloat(rng.between(-0.85, 0.85)) + CGFloat(sin(Double(i) * 0.9)) * 0.35) * edge
        points.append(CGPoint(x: a.x + dx * t + nx * drift, y: a.y + dy * t + ny * drift))
    }

    let path = CGMutablePath()
    path.move(to: points[0])
    for p in points.dropFirst() { path.addLine(to: p) }

    // Faint dust halo under the stroke.
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(path)
    ctx.setLineWidth(width * 1.85)
    ctx.setStrokeColor(color(0xF8F6EE, alpha * 0.06))
    ctx.strokePath()

    ctx.addPath(path)
    ctx.setLineWidth(width)
    ctx.setStrokeColor(color(0xF8F6EE, alpha * 0.88))
    ctx.strokePath()

    // Press harder on some stretches, lighter on others, like a real hand.
    for i in 1...steps where rng.unit() < 0.5 {
        ctx.setLineWidth(width * CGFloat(rng.between(0.55, 0.95)))
        ctx.setStrokeColor(color(0xF8F6EE, alpha * CGFloat(rng.between(0.25, 0.65))))
        ctx.move(to: points[i - 1])
        ctx.addLine(to: points[i])
        ctx.strokePath()
    }
}

func chalkCell(_ ctx: CGContext, rect: CGRect, hex: UInt32) {
    let r = CGRect(x: rect.minX + 13, y: rect.minY + 12,
                   width: rect.width - 26, height: rect.height - 24)
    let path = CGPath(roundedRect: r, cornerWidth: 7, cornerHeight: 7, transform: nil)
    ctx.addPath(path)
    ctx.setFillColor(color(hex, 0.93))
    ctx.fillPath()
    // soft chalk double-pass so the fill is not a flat vector block
    ctx.addPath(CGPath(roundedRect: r.insetBy(dx: 4, dy: 4),
                       cornerWidth: 5, cornerHeight: 5, transform: nil))
    ctx.setFillColor(color(hex, 0.22))
    ctx.fillPath()
}

// MARK: - the artwork

func drawIcon(_ ctx: CGContext) {
    var rng = Rng(0x0C4A1C)
    let center = CGPoint(x: canvas / 2, y: canvas / 2)
    let half: CGFloat = 412
    let tile = squircle(center: center, half: half)

    // Flip to a top-left origin so the layout below reads like a sketch.
    ctx.translateBy(x: 0, y: canvas)
    ctx.scaleBy(x: 1, y: -1)

    // Drop shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 16), blur: 46,
                  color: CGColor(srgbRed: 0.05, green: 0.09, blue: 0.08, alpha: 0.42))
    ctx.addPath(tile)
    ctx.setFillColor(color(0x1B2B26))
    ctx.fillPath()
    ctx.restoreGState()

    // Board.
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let board = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                           colors: [color(0x3F6657), color(0x28443C), color(0x192A25)] as CFArray,
                           locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(board,
                           start: CGPoint(x: 240, y: 90),
                           end: CGPoint(x: 800, y: 940),
                           options: [])
    // Light falling from the top-left.
    let sheen = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                           colors: [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.13),
                                    CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                           locations: [0, 1])!
    ctx.drawRadialGradient(sheen,
                           startCenter: CGPoint(x: 330, y: 170), startRadius: 0,
                           endCenter: CGPoint(x: 330, y: 170), endRadius: 720,
                           options: [])
    // Chalk dust.
    for _ in 0..<220 {
        let r = CGFloat(rng.between(0.8, 3.2))
        let p = CGPoint(x: CGFloat(rng.between(170, 860)), y: CGFloat(rng.between(170, 860)))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: CGFloat(rng.between(0.015, 0.07))))
        ctx.fillEllipse(in: CGRect(x: p.x, y: p.y, width: r, height: r))
    }
    // Rim light so the tile keeps an edge on a dark Dock.
    ctx.addPath(squircle(center: center, half: half - 2.5))
    ctx.setLineWidth(5)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.10))
    ctx.strokePath()
    ctx.restoreGState()

    // Grid geometry.
    let left: CGFloat = 218, right: CGFloat = 802
    let top: CGFloat = 214, header: CGFloat = 312, bottom: CGFloat = 712
    let cols = 6
    let colW = (right - left) / CGFloat(cols)
    let rowH = (bottom - header) / 4

    // Highlighted days go under the lines.
    func cell(_ c: Int, _ r: Int) -> CGRect {
        CGRect(x: left + CGFloat(c) * colW, y: header + CGFloat(r) * rowH, width: colW, height: rowH)
    }
    chalkCell(ctx, rect: cell(1, 1), hex: 0xFF8A75)
    chalkCell(ctx, rect: cell(4, 0), hex: 0xF3DE8B)
    chalkCell(ctx, rect: cell(0, 3), hex: 0x96D9C3)

    // Chalk frame + rules.
    let chalk: CGFloat = 0.9
    chalkStroke(ctx, from: CGPoint(x: left, y: top), to: CGPoint(x: right, y: top), width: 15, alpha: chalk, rng: &rng)
    chalkStroke(ctx, from: CGPoint(x: left, y: bottom), to: CGPoint(x: right, y: bottom), width: 15, alpha: chalk, rng: &rng)
    chalkStroke(ctx, from: CGPoint(x: left, y: top), to: CGPoint(x: left, y: bottom), width: 15, alpha: chalk, rng: &rng)
    chalkStroke(ctx, from: CGPoint(x: right, y: top), to: CGPoint(x: right, y: bottom), width: 15, alpha: chalk, rng: &rng)
    chalkStroke(ctx, from: CGPoint(x: left, y: header), to: CGPoint(x: right, y: header), width: 13, alpha: 0.82, rng: &rng)
    for i in 1...cols - 1 {
        let x = left + CGFloat(i) * colW
        chalkStroke(ctx, from: CGPoint(x: x, y: header), to: CGPoint(x: x, y: bottom), width: 10, alpha: 0.62, rng: &rng)
    }
    for i in 1...3 {
        let y = header + CGFloat(i) * rowH
        chalkStroke(ctx, from: CGPoint(x: left, y: y), to: CGPoint(x: right, y: y), width: 10, alpha: 0.62, rng: &rng)
    }

    // A stick of chalk resting on the corner.
    ctx.saveGState()
    ctx.translateBy(x: 792, y: 806)
    ctx.rotate(by: -0.58)
    let stick = CGRect(x: -78, y: -21, width: 156, height: 42)
    let stickPath = CGPath(roundedRect: stick, cornerWidth: 21, cornerHeight: 21, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 2, height: 8), blur: 14,
                  color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35))
    ctx.addPath(stickPath)
    ctx.setFillColor(color(0xF4F1E8))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(stickPath)
    ctx.clip()
    let body = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [color(0xFFFFFF), color(0xEFEBE0), color(0xCFC9BB)] as CFArray,
                          locations: [0, 0.6, 1])!
    ctx.drawLinearGradient(body,
                           start: CGPoint(x: 0, y: -21),
                           end: CGPoint(x: 0, y: 21),
                           options: [])
    ctx.restoreGState()
    ctx.restoreGState()
}

// MARK: - render + write

func render(size: Int) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: size, height: size,
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(size) / canvas, y: CGFloat(size) / canvas)
    drawIcon(ctx)
    return ctx.makeImage()
}

func write(_ image: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        FileHandle.standardError.write("cannot write \(url.path)\n".data(using: .utf8)!)
        exit(1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/Chalk.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)

let variants: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in variants {
    guard let img = render(size: px) else { exit(1) }
    write(img, to: iconset.appendingPathComponent("\(name).png"))
}

// Standalone 1024 master, handy for the README and for re-packaging by hand.
guard let master = render(size: 1024) else { exit(1) }
let outDir = root.appendingPathComponent("app/Icon")
try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)
write(master, to: outDir.appendingPathComponent("Chalk-1024.png"))

let icnsURL = outDir.appendingPathComponent("Chalk.icns")
try? fm.removeItem(at: icnsURL)

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", icnsURL.path]
try! task.run()
task.waitUntilExit()
if task.terminationStatus != 0 { exit(task.terminationStatus) }

let bytes = (try? Data(contentsOf: icnsURL))?.count ?? 0
print("icon: \(icnsURL.path) (\(bytes) bytes, \(variants.count) sizes)")
