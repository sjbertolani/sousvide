// Reproducible, code-drawn app icon. No external assets or image dependencies.
import AppKit
import Foundation

let output = URL(fileURLWithPath: "ios/OfflineJoule/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let variants: [(String, Int, Int)] = [("iphone", 20, 2), ("iphone", 20, 3), ("iphone", 29, 2), ("iphone", 29, 3), ("iphone", 40, 2), ("iphone", 40, 3), ("iphone", 60, 2), ("iphone", 60, 3), ("ios-marketing", 1024, 1)]
var images: [[String: String]] = []
for (idiom, points, scale) in variants {
    let pixels = points * scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let transform = NSAffineTransform(); transform.scale(by: CGFloat(pixels) / 1024); transform.concat()
    NSColor(calibratedRed: 0.035, green: 0.34, blue: 0.33, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024, height: 1024)).fill()
    NSColor(calibratedRed: 0.92, green: 0.98, blue: 0.94, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 444, y: 262, width: 136, height: 560), xRadius: 68, yRadius: 68).fill()
    NSColor(calibratedRed: 0.035, green: 0.34, blue: 0.33, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 478, y: 718, width: 68, height: 68)).fill()
    NSColor(calibratedRed: 0.92, green: 0.98, blue: 0.94, alpha: 1).setStroke()
    for level in [220.0, 320.0] {
        let wave = NSBezierPath(); wave.lineWidth = 24; wave.lineCapStyle = .round
        wave.move(to: NSPoint(x: 205, y: level))
        wave.curve(to: NSPoint(x: 512, y: level), controlPoint1: NSPoint(x: 310, y: level + 52), controlPoint2: NSPoint(x: 410, y: level - 52))
        wave.curve(to: NSPoint(x: 819, y: level), controlPoint1: NSPoint(x: 615, y: level + 52), controlPoint2: NSPoint(x: 720, y: level - 52))
        wave.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    let filename = "Icon-\(points)@\(scale)x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(filename))
    images.append(["idiom": idiom, "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": filename])
}
let catalog: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("Contents.json"))
