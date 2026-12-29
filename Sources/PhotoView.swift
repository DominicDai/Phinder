import SwiftUI
import ImageIO

struct PhotoInfo {
    let pixels: CGSize
    let fields: [(String, String)]

    init?(_ url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString:Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let orientation = info[kCGImagePropertyOrientation] as? Int ?? 1
        pixels = orientation >= 5 ? CGSize(width:height,height:width) : CGSize(width:width,height:height)
        let tiff = info[kCGImagePropertyTIFFDictionary] as? [CFString:Any]
        let exif = info[kCGImagePropertyExifDictionary] as? [CFString:Any]
        var values = [(String,String)]()
        if let camera = tiff?[kCGImagePropertyTIFFModel] as? String { values.append((L("Camera"),camera)) }
        if let lens = exif?[kCGImagePropertyExifLensModel] as? String { values.append((L("Lens"),lens)) }
        if let date = exif?[kCGImagePropertyExifDateTimeOriginal] as? String { values.append((L("Capture Time"),date)) }
        if let iso = (exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first {
            values.append((L("ISO"),"ISO \(iso)"))
        }
        if let aperture = exif?[kCGImagePropertyExifFNumber] as? Double {
            values.append((L("Aperture"),String(format:"ƒ/%.3g",aperture)))
        }
        if let time = exif?[kCGImagePropertyExifExposureTime] as? Double, time > 0 {
            values.append((L("Exposure"),time < 0.5 ? String(format:L("1/%.0f s"),1/time) : String(format:L("%.3g s"),time)))
        }
        if let focal = exif?[kCGImagePropertyExifFocalLength] as? Double {
            values.append((L("Focal Length"),String(format:"%.4g mm",focal)))
        }
        if let make = tiff?[kCGImagePropertyTIFFMake] as? String { values.append((L("Manufacturer"),make)) }
        if let focal = exif?[kCGImagePropertyExifFocalLenIn35mmFilm] as? Int, focal > 0 {
            values.append((L("35 mm equivalent"),"\(focal) mm"))
        }
        if let bias = exif?[kCGImagePropertyExifExposureBiasValue] as? Double {
            values.append((L("Exposure bias"),String(format:"%+.3g EV",bias)))
        }
        if let wb = exif?[kCGImagePropertyExifWhiteBalance] as? Int, (0...1).contains(wb) {
            values.append((L("White balance"),wb == 0 ? L("Automatic") : L("Manual")))
        }
        if let flash = exif?[kCGImagePropertyExifFlash] as? Int {
            values.append((L("Flash"),flash & 1 == 1 ? L("Fired") : L("Did not fire")))
        }
        if let profile = info[kCGImagePropertyProfileName] as? String { values.append((L("Color profile"),profile)) }
        if let depth = info[kCGImagePropertyDepth] as? Int { values.append((L("Bit depth"),"\(depth) bit")) }
        if let software = tiff?[kCGImagePropertyTIFFSoftware] as? String { values.append((L("Software"),software)) }
        fields = values
    }

    static func decode(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true,
            kCGImageSourceThumbnailMaxPixelSize:maxPixels
        ]
        return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
    }
}

// Serialize large decodes so rapidly stepping through photos cannot build up full-size images.
private actor PhotoDecoder {
    static let shared = PhotoDecoder()

    func load(_ url: URL, limit: Int) -> CGImage? {
        guard !Task.isCancelled, let info = PhotoInfo(url) else { return nil }
        let full = Int(max(info.pixels.width, info.pixels.height))
        guard !Task.isCancelled else { return nil }
        return PhotoInfo.decode(url, maxPixels:limit == 0 ? full : min(full,limit))
    }
}

struct PhotoView: View {
    let item: Item
    let quickLook: () -> Void
    @Environment(\.displayScale) private var scale
    @State private var actual = false
    @State private var image: CGImage?
    @State private var failed = false
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero

    static func clamp(_ offset: CGSize, image: CGSize, viewport: CGSize) -> CGSize {
        let x = max(0,(image.width - viewport.width)/2)
        let y = max(0,(image.height - viewport.height)/2)
        return CGSize(width:min(x,max(-x,offset.width)),height:min(y,max(-y,offset.height)))
    }

    var body: some View {
        GeometryReader { proxy in
            let bounds = proxy.size
            let limit = actual ? 0 : max(512,Int(ceil(max(bounds.width,bounds.height)*scale/512))*512)
            ZStack {
                if let image {
                    let pixels = CGSize(width:CGFloat(image.width)/scale,height:CGFloat(image.height)/scale)
                    let fit = min(bounds.width/pixels.width,bounds.height/pixels.height)
                    let size = actual ? pixels : CGSize(width:pixels.width*fit,height:pixels.height*fit)
                    let translation = CGSize(width:offset.width+drag.width,height:offset.height+drag.height)
                    Image(decorative:image,scale:scale).resizable()
                        .frame(width:size.width,height:size.height)
                        .offset(Self.clamp(translation,image:size,viewport:bounds))
                        .gesture(DragGesture().updating($drag){ value,state,_ in
                            if actual { state = value.translation }
                        }.onEnded { value in
                            guard actual else { return }
                            let next = CGSize(width:offset.width+value.translation.width,height:offset.height+value.translation.height)
                            offset = Self.clamp(next,image:size,viewport:bounds)
                        })
                } else if failed {
                    Button(L("System Quick Look"),action:quickLook)
                } else { ProgressView() }
            }
            .frame(width:bounds.width,height:bounds.height).clipped()
            .contentShape(Rectangle())
            .onTapGesture(count:2) { toggle() }
            .overlay(alignment:.topTrailing) {
                if image != nil {
                    Button(actual ? L("Fit to Window") : "100%") { toggle() }
                        .help(L("Double-click for actual size or fit. Drag to pan when zoomed."))
                        .padding(12)
                }
            }
            .task(id:limit) {
                failed = false
                let decoded = await PhotoDecoder.shared.load(item.url, limit:limit)
                guard !Task.isCancelled else { return }
                image = decoded
                failed = decoded == nil
            }
        }
    }

    private func toggle() {
        offset = .zero
        actual.toggle()
    }
}
