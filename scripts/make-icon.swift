// Draws the app icon as a 1024 px PNG: a thumper planted in the sand, its
// beat spreading out in rings.
// Usage: swift scripts/make-icon.swift out.png

import AppKit
import ImageIO

let size: CGFloat = 1024
let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((value >> 16) & 0xff) / 255, green: CGFloat((value >> 8) & 0xff) / 255,
        blue: CGFloat(value & 0xff) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!
}

func pill(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// Fills a shape with a left-to-right gradient, so it reads as a cylinder
func cylinder(_ path: CGPath, _ colors: [CGColor]) {
    let box = path.boundingBox
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(
        gradient(colors), start: CGPoint(x: box.minX, y: 0), end: CGPoint(x: box.maxX, y: 0), options: [])
    ctx.restoreGState()
}

// Plate, on the macOS icon grid, with a soft drop shadow
let plate = pill(CGRect(x: 100, y: 100, width: 824, height: 824), 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: hex(0x000000, 0.3))
ctx.addPath(plate)
ctx.setFillColor(hex(0xf6c98a))
ctx.fillPath()
ctx.restoreGState()

ctx.addPath(plate)
ctx.clip()

// Sky and sun
ctx.drawLinearGradient(
    gradient([hex(0xfbe6bd), hex(0xf4b56c)]), start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 440), options: [])
ctx.setFillColor(hex(0xffffff, 0.6))
ctx.fillEllipse(in: CGRect(x: 668, y: 690, width: 132, height: 132))

// A far dune, then the ground the thumper stands on
let farDune = CGMutablePath()
farDune.move(to: CGPoint(x: 100, y: 560))
farDune.addCurve(to: CGPoint(x: 924, y: 500), control1: CGPoint(x: 360, y: 660), control2: CGPoint(x: 640, y: 440))
farDune.addLine(to: CGPoint(x: 924, y: 100))
farDune.addLine(to: CGPoint(x: 100, y: 100))
farDune.closeSubpath()
ctx.addPath(farDune)
ctx.setFillColor(hex(0xeaa25c))
ctx.fillPath()

let ground = CGMutablePath()
ground.move(to: CGPoint(x: 100, y: 450))
ground.addCurve(to: CGPoint(x: 924, y: 500), control1: CGPoint(x: 360, y: 400), control2: CGPoint(x: 660, y: 570))
ground.addLine(to: CGPoint(x: 924, y: 100))
ground.addLine(to: CGPoint(x: 100, y: 100))
ground.closeSubpath()
ctx.saveGState()
ctx.addPath(ground)
ctx.clip()
ctx.drawLinearGradient(
    gradient([hex(0xdc8532), hex(0xb4561b)]), start: CGPoint(x: 0, y: 520), end: CGPoint(x: 0, y: 100), options: [])

// The beat, spreading across the sand
let foot = CGPoint(x: 512, y: 296)
ctx.setLineWidth(15)
for (rx, ry, alpha) in [(176.0, 44.0, 0.85), (292.0, 73.0, 0.55), (408.0, 102.0, 0.3)] {
    ctx.setStrokeColor(hex(0xffe2b3, alpha))
    ctx.strokeEllipse(in: CGRect(x: foot.x - rx, y: foot.y - ry, width: rx * 2, height: ry * 2))
}
ctx.setFillColor(hex(0x5a2606, 0.4))
ctx.fillEllipse(in: CGRect(x: foot.x - 118, y: foot.y - 30, width: 236, height: 60))
ctx.restoreGState()

// The thumper: foot, housing, piston rod, and the weight raised to strike
let dark = [hex(0x4a3d36), hex(0x2a221e), hex(0x18130f)]
cylinder(pill(CGRect(x: 498, y: 590, width: 28, height: 110), 0), [hex(0x9a8a7e), hex(0x6a5b51)])
cylinder(pill(CGRect(x: 420, y: 678, width: 184, height: 112), 34), dark)
cylinder(pill(CGRect(x: 450, y: 312, width: 124, height: 290), 30), dark)
cylinder(pill(CGRect(x: 416, y: 280, width: 192, height: 50), 25), dark)

// One small light, in the app's accent
ctx.setFillColor(hex(0x3b82f6))
ctx.fillEllipse(in: CGRect(x: 496, y: 516, width: 32, height: 32))

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(out.path)") }
