import SwiftUI
import ImageIO
import UniformTypeIdentifiers

@main struct PhotoChecks {
    @MainActor static func main() async throws {
        let file = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? Files.fm.removeItem(at:file) }
        let context = CGContext(data:nil,width:1600,height:900,bitsPerComponent:8,bytesPerRow:0,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        let writer = CGImageDestinationCreateWithURL(file as CFURL,UTType.jpeg.identifier as CFString,1,nil)!
        let tags: [CFString:Any] = [
            kCGImagePropertyOrientation:6,
            kCGImagePropertyTIFFDictionary:[kCGImagePropertyTIFFModel:"Test Camera",kCGImagePropertyTIFFMake:"Phinder Lab"],
            kCGImagePropertyExifDictionary:[kCGImagePropertyExifFNumber:2.8,kCGImagePropertyExifISOSpeedRatings:[200],
                                            kCGImagePropertyExifExposureTime:0.008,kCGImagePropertyExifFocalLenIn35mmFilm:50,kCGImagePropertyExifExposureBiasValue:0.5] as [CFString:Any]
        ]
        CGImageDestinationAddImage(writer,context.makeImage()!,tags as CFDictionary)
        precondition(CGImageDestinationFinalize(writer))
        let original = try Data(contentsOf:file)
        let info = PhotoInfo(file)!
        let item = Item(url:file,folder:false,photo:true,video:false,date:Date(),size:original.count,name:file.lastPathComponent)
        let details = await MediaDetails.read(item)
        precondition(details?.resolution == "900 × 1600" && details?.frameRate == nil && details?.duration == nil)
        print("PASS photo status orientation")
        precondition(info.pixels == CGSize(width:900,height:1600))
        let labels = info.fields.map { $0.1 }
        precondition(labels.contains("Test Camera") && labels.contains("ISO 200") && labels.contains("1/125 s"))
        precondition(labels.contains("Phinder Lab") && labels.contains("50 mm") && labels.contains("+0.5 EV"))
        let small = PhotoInfo.decode(file,maxPixels:800)!
        let full = PhotoInfo.decode(file,maxPixels:1600)!
        precondition(small.width == 450 && small.height == 800)
        precondition(full.width == 900 && full.height == 1600)
        let pan = PhotoView.clamp(CGSize(width:-500,height:500),image:info.pixels,viewport:CGSize(width:1000,height:1000))
        precondition(pan == CGSize(width:0,height:300))
        let after = try Data(contentsOf:file)
        precondition(after == original)
        print("PASS photo orientation, EXIF, preview size, full pixels, pan limits and source integrity")
    }
}
