import SwiftUI
import ImageIO
import AVFoundation

struct PathBar: View {
    let p: Pane

    static func copy(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    var body: some View {
        HStack {
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    ForEach(p.breadcrumbs, id: \.self) { url in
                        if url.path != "/" {
                            Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.tertiary)
                        }
                        Button(Files.fm.displayName(atPath: url.path)) {
                            if url != p.dir { p.open(url) }
                        }.help("前往 " + url.path)
                    }
                }.fixedSize()
            }.scrollIndicators(.hidden).defaultScrollAnchor(.trailing).id(p.dir)
            Button("复制路径", systemImage: "doc.on.doc") { Self.copy(p.dir.path) }
                .labelStyle(.iconOnly).help("复制当前文件夹的完整路径")
        }.font(.caption).foregroundStyle(.secondary).buttonStyle(.plain)
    }
}

struct FileDetails: View {
    let item: Item
    @Environment(\.dismiss) private var dismiss
    @State private var dimensions: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Thumbnail(url: item.url).frame(width: 64, height: 64)
                Text(item.name).font(.title3.bold()).textSelection(.enabled)
            }
            Divider()
            let values = try? item.url.resourceValues(forKeys: [.creationDateKey, .localizedTypeDescriptionKey])
            LabeledContent("种类", value: values?.localizedTypeDescription ?? "—")
            if !item.folder {
                LabeledContent("大小", value: ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file))
            }
            if let dimensions { LabeledContent("分辨率", value: dimensions) }
            LabeledContent("创建时间", value: values?.creationDate?.formatted() ?? "—")
            LabeledContent("修改时间", value: item.date == .distantPast ? "—" : item.date.formatted())
            Text(item.url.path).textSelection(.enabled).foregroundStyle(.secondary)
            HStack {
                Button("复制路径") { PathBar.copy(item.url.path) }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 420)
        .task {
            if item.photo {
                dimensions = await Task.detached {
                    guard let image = CGImageSourceCreateWithURL(item.url as CFURL, nil),
                          let info = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
                          let x = info[kCGImagePropertyPixelWidth] as? Int,
                          let y = info[kCGImagePropertyPixelHeight] as? Int else { return nil as String? }
                    return "\(x) × \(y)"
                }.value
            } else if item.video, let clip = try? await Clip(item.url) {
                dimensions = "\(Int(clip.size.width)) × \(Int(clip.size.height))"
            }
        }
    }
}
