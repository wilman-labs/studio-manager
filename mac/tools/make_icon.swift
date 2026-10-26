// Draws the app icon. No artwork in the repo: the icon is geometry, so it
// regenerates at any size and there is nothing binary to keep in sync.
//
//   swift tools/make_icon.swift <output.icns>
import AppKit
import CoreGraphics
import Foundation

// MARK: - Drawing

/// Apple's icon grid leaves the rounded square inset from the canvas edge.
let contentInset: CGFloat = 0.09
/// Corner radius as a fraction of the square's side, approximating the
/// system's squircle closely enough at every size we render.
let cornerFraction: CGFloat = 0.2237

func drawIcon(in ctx: CGContext, side S: CGFloat) {
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high

    let inset = S * contentInset
    let box = CGRect(x: inset, y: inset, width: S - inset * 2, height: S - inset * 2)
    let radius = box.width * cornerFraction

    // Background: a rounded square with a vertical gradient.
    let squircle = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius,
                          transform: nil)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let space = CGColorSpaceCreateDeviceRGB()
    let gradient = CGGradient(colorsSpace: space, colors: [
        CGColor(colorSpace: space, components: [0.13, 0.17, 0.26, 1])!,  // top
        CGColor(colorSpace: space, components: [0.05, 0.07, 0.12, 1])!,  // bottom
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient,
                           start: CGPoint(x: 0, y: box.maxY),
                           end: CGPoint(x: 0, y: box.minY),
                           options: [])
    ctx.restoreGState()

    // Aperture: a disc with a hexagonal opening, and the blade edges
    // running outward from each corner of that opening. Continuing each
    // hexagon edge past its vertex is what gives an iris its spiral; blades
    // drawn as separate wedges just read as a star.
    let centre = CGPoint(x: box.midX, y: box.midY)
    let outer = box.width * 0.325
    let inner = outer * 0.46
    let blades = 6
    let dark = CGColor(colorSpace: space, components: [0.07, 0.09, 0.15, 1])!
    let blade = CGColor(colorSpace: space, components: [0.97, 0.97, 0.99, 1])!

    func point(_ radius: CGFloat, _ degrees: CGFloat) -> CGPoint {
        let r = degrees * .pi / 180
        return CGPoint(x: centre.x + radius * cos(r), y: centre.y + radius * sin(r))
    }

    // The disc.
    ctx.setFillColor(blade)
    ctx.addEllipse(in: CGRect(x: centre.x - outer, y: centre.y - outer,
                              width: outer * 2, height: outer * 2))
    ctx.fillPath()

    let corners = (0..<blades).map { point(inner, CGFloat($0) * 60 + 90) }

    // The opening.
    ctx.setFillColor(dark)
    let hole = CGMutablePath()
    hole.addLines(between: corners)
    hole.closeSubpath()
    ctx.addPath(hole)
    ctx.fillPath()

    // Blade edges: from each corner, continue the edge that arrived there
    // until it meets the rim.
    ctx.setStrokeColor(dark)
    ctx.setLineWidth(max(S * 0.016, 1))
    ctx.setLineCap(.butt)
    for i in 0..<blades {
        let v = corners[i]
        let previous = corners[(i + blades - 1) % blades]
        var d = CGPoint(x: v.x - previous.x, y: v.y - previous.y)
        let length = sqrt(d.x * d.x + d.y * d.y)
        d = CGPoint(x: d.x / length, y: d.y / length)

        // Distance along d from v to the rim: solve |v + t.d - centre| = outer.
        let rel = CGPoint(x: v.x - centre.x, y: v.y - centre.y)
        let b = 2 * (rel.x * d.x + rel.y * d.y)
        let c = rel.x * rel.x + rel.y * rel.y - outer * outer
        let t = (-b + sqrt(b * b - 4 * c)) / 2

        ctx.move(to: v)
        ctx.addLine(to: CGPoint(x: v.x + d.x * t, y: v.y + d.y * t))
        ctx.strokePath()
    }
}

// MARK: - Rendering

func render(side: Int) -> CGImage {
    let S = CGFloat(side)
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    drawIcon(in: ctx, side: S)
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

let args = CommandLine.arguments
let output = URL(fileURLWithPath: args.count > 1 ? args[1] : "AppIcon.icns")
let fm = FileManager.default
// Kept beside the output rather than in a temp directory, so the individual
// sizes can be looked at. An icon that only works at 512 is easy to ship.
let work = output.deletingLastPathComponent().appendingPathComponent("StudioManager.iconset")
try? fm.removeItem(at: work)
try fm.createDirectory(at: work, withIntermediateDirectories: true)

// The sizes iconutil expects, each at 1x and 2x.
for base in [16, 32, 128, 256, 512] {
    writePNG(render(side: base), to: work.appendingPathComponent("icon_\(base)x\(base).png"))
    writePNG(render(side: base * 2), to: work.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

// A standalone preview, so the icon can be looked at without installing it.
writePNG(render(side: 512), to: output.deletingLastPathComponent()
    .appendingPathComponent("icon-preview.png"))

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", work.path, "-o", output.path]
try task.run()
task.waitUntilExit()
guard task.terminationStatus == 0 else { exit(task.terminationStatus) }
print("wrote \(output.path)")
