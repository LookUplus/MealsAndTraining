import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let canvasSize = 1024
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func writeLayer(_ name: String, in folder: URL, paint: (CGContext) -> Void) {
    guard let context = CGContext(data: nil, width: canvasSize, height: canvasSize,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fatalError("Could not create the icon canvas") }
    context.setLineCap(.round)
    context.setLineJoin(.round)
    paint(context)
    let file = folder.appendingPathComponent(name + ".png")
    guard let image = context.makeImage(),
          let output = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("Could not encode \(name)") }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { fatalError("Could not write \(name)") }
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

writeLayer("Plate and Fork", in: folder) { context in
    let outerPlate = CGRect(x: 349, y: 274, width: 476, height: 476)
    context.setFillColor(color(0xF2F1F6))
    context.addEllipse(in: outerPlate)
    context.addEllipse(in: outerPlate.insetBy(dx: 50, dy: 50))
    context.drawPath(using: .eoFill)

    context.setStrokeColor(color(0xF2F1F6))
    context.setLineWidth(33)
    context.move(to: CGPoint(x: 195, y: 709))
    context.addLine(to: CGPoint(x: 195, y: 603))
    context.addQuadCurve(to: CGPoint(x: 252, y: 548), control: CGPoint(x: 195, y: 548))
    context.addQuadCurve(to: CGPoint(x: 309, y: 603), control: CGPoint(x: 309, y: 548))
    context.addLine(to: CGPoint(x: 309, y: 709))
    context.move(to: CGPoint(x: 252, y: 709))
    context.addLine(to: CGPoint(x: 252, y: 314))
    context.strokePath()
}

writeLayer("Checkmark", in: folder) { context in
    context.setStrokeColor(color(0xEF8354))
    context.setLineWidth(53)
    context.move(to: CGPoint(x: 495, y: 517))
    context.addLine(to: CGPoint(x: 556, y: 452))
    context.addLine(to: CGPoint(x: 680, y: 583))
    context.strokePath()
}
