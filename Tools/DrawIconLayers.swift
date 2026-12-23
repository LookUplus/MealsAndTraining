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
    writePNG(context, name: name, in: folder)
}

func writePNG(_ context: CGContext, name: String, in folder: URL) {
    let file = folder.appendingPathComponent(name + ".png")
    guard let image = context.makeImage(),
          let output = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("Could not encode \(name)") }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { fatalError("Could not write \(name)") }
}

func drawPlate(_ context: CGContext) {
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

func drawCheckmark(_ context: CGContext) {
    context.setStrokeColor(color(0xEF8354))
    context.setLineWidth(53)
    context.move(to: CGPoint(x: 495, y: 517))
    context.addLine(to: CGPoint(x: 556, y: 452))
    context.addLine(to: CGPoint(x: 680, y: 583))
    context.strokePath()
}

// Safari supplies the Home Screen mask. Draw edge to edge, without the desktop
// icon's baked-in corners, outer highlight or transparent pixels.
func touchIcon(_ size: Int, in folder: URL) {
    let pixels = size * 8
    func canvas(_ side: Int) -> CGContext {
        guard let context = CGContext(data: nil, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { fatalError("Could not create RGB canvas") }
        return context
    }
    let art = canvas(pixels)
    let scale = CGFloat(pixels) / CGFloat(canvasSize)
    art.scaleBy(x: scale, y: scale)
    art.setLineCap(.round)
    art.setLineJoin(.round)
    let gradient = CGGradient(colorsSpace: sRGB,
                              colors: [color(0x585967), color(0x2D3142)] as CFArray, locations: nil)!
    art.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvasSize), end: .zero, options: [])
    art.setShadow(offset: CGSize(width: 0, height: -5 * scale), blur: 11 * scale,
                  color: CGColor(srgbRed: 0.05, green: 0.06, blue: 0.12, alpha: 0.32))
    drawPlate(art)
    drawCheckmark(art)

    let icon = canvas(size)
    icon.interpolationQuality = .high
    icon.draw(art.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size))
    writePNG(icon, name: "apple-touch-icon-\(size)", in: folder)
}

let args = CommandLine.arguments.dropFirst()
let appleTouch = args.first == "--apple-touch"
guard args.count == (appleTouch ? 2 : 1), let destination = args.last else {
    fatalError("Usage: swift Tools/DrawIconLayers.swift [--apple-touch] <output directory>")
}
let folder = URL(fileURLWithPath: destination, isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
if appleTouch {
    for size in [120, 152, 167, 180] { touchIcon(size, in: folder) }
} else {
    writeLayer("Plate and Fork", in: folder, paint: drawPlate)
    writeLayer("Checkmark", in: folder, paint: drawCheckmark)
}
