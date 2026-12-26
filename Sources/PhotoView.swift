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
        if let camera = tiff?[kCGImagePropertyTIFFModel] as? String { values.append(("相机",camera)) }
        if let lens = exif?[kCGImagePropertyExifLensModel] as? String { values.append(("镜头",lens)) }
        if let date = exif?[kCGImagePropertyExifDateTimeOriginal] as? String { values.append(("拍摄时间",date)) }
        if let iso = (exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first {
            values.append(("感光度","ISO \(iso)"))
        }
        if let aperture = exif?[kCGImagePropertyExifFNumber] as? Double {
            values.append(("光圈",String(format:"ƒ/%.3g",aperture)))
        }
        if let time = exif?[kCGImagePropertyExifExposureTime] as? Double, time > 0 {
            values.append(("曝光时间",time < 0.5 ? String(format:"1/%.0f 秒",1/time) : String(format:"%.3g 秒",time)))
        }
        if let focal = exif?[kCGImagePropertyExifFocalLength] as? Double {
            values.append(("焦距",String(format:"%.4g mm",focal)))
        }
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
                    Button("系统快速查看",action:quickLook)
                } else { ProgressView() }
            }
            .frame(width:bounds.width,height:bounds.height).clipped()
            .contentShape(Rectangle())
            .onTapGesture(count:2) { toggle() }
            .overlay(alignment:.topTrailing) {
                if image != nil {
                    Button(actual ? "适应窗口" : "100%") { toggle() }
                        .help("双击切换原始像素与适应窗口，放大后拖动画面")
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
