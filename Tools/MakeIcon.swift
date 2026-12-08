import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(source, 0, nil),
      artwork.width == 1024, artwork.height == 1024
else { fatalError("Expected a 1024 px Icon Composer export") }

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func representation(size: Int) -> CGImage? {
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: sRGB,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }

    // Icon Composer previews are edge-to-edge. Compatibility icons use the Mac icon grid.
    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    let margin = CGFloat(size) * 100 / 1024
    context.interpolationQuality = .high
    context.draw(artwork, in: bounds.insetBy(dx: margin, dy: margin))
    return context.makeImage()
}

func appendLength(_ length: Int, to data: inout Data) {
    var bigEndian = UInt32(length).bigEndian
    withUnsafeBytes(of: &bigEndian) { data.append(contentsOf: $0) }
}

var records = Data()
for (tag, size) in [("icp4", 16), ("icp5", 32), ("ic11", 32), ("ic12", 64),
                    ("ic07", 128), ("ic08", 256), ("ic13", 256), ("ic09", 512),
                    ("ic14", 512), ("ic10", 1024)] {
    let png = NSMutableData()
    guard let image = representation(size: size),
          let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("Cannot create the \(size)-pixel icon") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Cannot encode the \(size)-pixel icon") }

    records.append(contentsOf: tag.utf8)
    appendLength(png.length + 8, to: &records)
    records.append(png as Data)
}

var icon = Data("icns".utf8)
appendLength(records.count + 8, to: &icon)
icon.append(records)
try icon.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
