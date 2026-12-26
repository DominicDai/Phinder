import AppKit

let source = URL(fileURLWithPath: "Assets/Phinder.png")
guard let image = NSBitmapImageRep(data: try Data(contentsOf: source))?.cgImage,
      image.width == image.height, image.width >= 1024 else {
    fatalError("Phinder.png 必须为至少 1024 像素的正方形图片")
}
let dir = URL(fileURLWithPath: ".build/Phinder.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

// Encode both standard and Retina slots without requiring a running IconServices session.
func length(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) } }
let color = CGColorSpace(name: CGColorSpace.sRGB)!
var body = Data()
for (size, standard, retina) in [(16,"icp4","ic11"), (32,"icp5","ic12"), (128,"ic07","ic13"),
                                 (256,"ic08","ic14"), (512,"ic09","ic10")] {
    for (scale, code) in [(1, standard), (2, retina)] {
        let n = size * scale
        let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        // Map the painted bounds to the icon canvas and clip stray alpha along the rim.
        context.scaleBy(x: CGFloat(n), y: CGFloat(n))
        let outline = NSBezierPath()
        outline.move(to: CGPoint(x: 0.28, y: 0))
        for _ in 0..<4 {
            outline.line(to: CGPoint(x: 0.72, y: 0))
            outline.curve(to: CGPoint(x: 1, y: 0.28),
                          controlPoint1: CGPoint(x: 0.90, y: 0),
                          controlPoint2: CGPoint(x: 1, y: 0.10))
            outline.transform(using: AffineTransform(translationByX: -0.5, byY: -0.5))
            outline.transform(using: AffineTransform(rotationByDegrees: -90))
            outline.transform(using: AffineTransform(translationByX: 0.5, byY: 0.5))
        }
        outline.close()
        context.addPath(outline.cgPath)
        context.clip()
        context.draw(image, in: CGRect(x: -63.0/1128, y: -55.0/1156, width: 1254.0/1128, height: 1254.0/1156))
        let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        let suffix = scale == 2 ? "@2x" : ""
        try data.write(to: dir.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
        body += Data(code.utf8) + length(data.count + 8) + data
    }
}
let output = URL(fileURLWithPath: ".build/Phinder.app/Contents/Resources/Phinder.icns")
try (Data("icns".utf8) + length(body.count + 8) + body).write(to: output, options: .atomic)
