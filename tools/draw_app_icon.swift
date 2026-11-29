// Fit the writeup's original artwork into opaque square iPhone app icons.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let output = URL(fileURLWithPath: "ios/OfflineJoule/Assets.xcassets/AppIcon.appiconset")
let source = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "ios/Artwork/you-wouldnt-steal-a-sous-vide.png")
guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
    fatalError("Cannot load app-icon artwork at \(source.path)")
}
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let variants: [(String, Int, Int)] = [("iphone", 20, 2), ("iphone", 20, 3), ("iphone", 29, 2), ("iphone", 29, 3), ("iphone", 40, 2), ("iphone", 40, 3), ("iphone", 60, 2), ("iphone", 60, 3), ("ios-marketing", 1024, 1)]
var images: [[String: String]] = []
for (idiom, points, scale) in variants {
    let pixels = points * scale
    guard let context = CGContext(data: nil, width: pixels, height: pixels,
        bitsPerComponent: 8, bytesPerRow: pixels * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError("Cannot create RGB bitmap") }
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    context.interpolationQuality = .high
    let fit = min(CGFloat(pixels) / CGFloat(artwork.width), CGFloat(pixels) / CGFloat(artwork.height))
    let size = CGSize(width: CGFloat(artwork.width) * fit, height: CGFloat(artwork.height) * fit)
    context.draw(artwork, in: CGRect(x: (CGFloat(pixels) - size.width) / 2,
        y: (CGFloat(pixels) - size.height) / 2, width: size.width, height: size.height))
    let filename = "Icon-\(points)@\(scale)x.png"
    guard let rendered = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent(filename) as CFURL,
              UTType.png.identifier as CFString, 1, nil) else { fatalError("Cannot encode icon") }
    CGImageDestinationAddImage(destination, rendered, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Cannot save icon") }
    images.append(["idiom": idiom, "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": filename])
}
let catalog: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("Contents.json"))
