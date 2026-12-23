// Draws the 1024 px app icon. Usage: swift make_icon.swift out.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { fatalError("No sRGB colour space") }
guard let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else { fatalError("Could not create the drawing context") }

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

// macOS icon grid: 824 px rounded square centred on a 1024 px canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

let iris = color(0.345, 0.337, 0.839)        // #5856D6
let irisLight = color(0.66, 0.68, 1.0)
let keyEdge = color(0.80, 0.81, 0.99)

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.25))
context.addPath(shape)
context.setFillColor(iris)
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(shape)
context.clip()
if let gradient = CGGradient(colorsSpace: space, colors: [irisLight, iris] as CFArray, locations: nil) {
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
}

// A raised white tile, matching Wipe's keycap.
func roundedRect(_ rect: CGRect, radius: CGFloat, fill: CGColor) {
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.setFillColor(fill)
    context.fillPath()
}
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -20), blur: 36, color: color(0.15, 0.14, 0.45, 0.35))
roundedRect(CGRect(x: 302, y: 288, width: 420, height: 454), radius: 100, fill: keyEdge)
context.restoreGState()
roundedRect(CGRect(x: 302, y: 322, width: 420, height: 420), radius: 100, fill: color(1, 1, 1))

// A disk with a sweep around it.
let centre = CGPoint(x: 512, y: 532)
context.setLineWidth(34)
context.setLineCap(.round)
context.setStrokeColor(color(0.345, 0.337, 0.839, 0.22))
context.strokeEllipse(in: CGRect(x: centre.x - 112, y: centre.y - 112, width: 224, height: 224))
context.setStrokeColor(iris)
context.addArc(center: centre, radius: 112, startAngle: .pi * 0.5, endAngle: .pi * 1.85, clockwise: false)
context.strokePath()
context.setFillColor(iris)
context.fillEllipse(in: CGRect(x: centre.x - 30, y: centre.y - 30, width: 60, height: 60))

// Four-point sparkles.
func sparkle(at p: CGPoint, radius r: CGFloat) {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: p.x, y: p.y + r))
    for end in [CGPoint(x: p.x + r, y: p.y), CGPoint(x: p.x, y: p.y - r),
                CGPoint(x: p.x - r, y: p.y), CGPoint(x: p.x, y: p.y + r)] {
        path.addQuadCurve(to: end, control: CGPoint(x: p.x + (end.x - p.x) * 0.04, y: p.y + (end.y - p.y) * 0.04))
    }
    context.addPath(path)
    context.setFillColor(color(1, 1, 1))
    context.fillPath()
}
sparkle(at: CGPoint(x: 790, y: 784), radius: 66)
sparkle(at: CGPoint(x: 236, y: 276), radius: 30)
context.restoreGState()

guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, UTType.png.identifier as CFString, 1, nil)
else { fatalError("Could not write the icon") }
CGImageDestinationAddImage(destination, image, nil)
CGImageDestinationFinalize(destination)
