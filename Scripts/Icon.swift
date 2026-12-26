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
        context.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        let suffix = scale == 2 ? "@2x" : ""
        try data.write(to: dir.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
        body += Data(code.utf8) + length(data.count + 8) + data
    }
}
let output = URL(fileURLWithPath: ".build/Phinder.app/Contents/Resources/Phinder.icns")
try (Data("icns".utf8) + length(body.count + 8) + body).write(to: output, options: .atomic)
