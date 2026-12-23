// Renders the app icon from docs/brand/icon.svg. Usage: swift make_icon.swift icon.svg out.png [pixels]
import AppKit
let a = CommandLine.arguments
guard a.count >= 3, let image = NSImage(contentsOf: URL(fileURLWithPath: a[1])) else { fatalError("usage: render.swift in.svg out.png [pixels]") }
let px = a.count > 3 ? Int(a[3]) ?? 1024 : 1024
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { fatalError("no bitmap") }
rep.size = NSSize(width: px, height: px)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
