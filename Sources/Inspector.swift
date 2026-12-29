import SwiftUI
import ImageIO
import AVFoundation

struct PathBar: View {
    let p: Pane
    let highlighted:Bool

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
                        }
                        .foregroundStyle(highlighted && url == p.dir ? Color.primary : Color.secondary)
                        .fontWeight(highlighted && url == p.dir ? .semibold : .regular)
                        .help(L("Go to ") + url.path)
                    }
                }.fixedSize()
            }.scrollIndicators(.hidden).defaultScrollAnchor(.trailing).defaultScrollAnchor(.leading, for: .alignment).id(p.dir)
            Button(L("Copy Path"), systemImage: "doc.on.doc") { Self.copy(p.dir.path) }
                .labelStyle(.iconOnly).help(L("Copy the full path of this folder"))
        }.font(.caption).foregroundStyle(.secondary).buttonStyle(.plain)
    }
}

struct FileDetails: View {
    let item: Item
    @Environment(\.dismiss) private var dismiss
    @State private var dimensions: String?
    @State private var fields = [(String,String)]()
    @State private var reading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Thumbnail(item: item).frame(width: 64, height: 64)
                Text(item.name).font(.title3.bold()).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            }
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    let values = try? item.url.resourceValues(forKeys: [.creationDateKey, .localizedTypeDescriptionKey])
                    LabeledContent(L("Kind"), value: values?.localizedTypeDescription ?? "—")
                    if !item.folder {
                        LabeledContent(L("Size"), value: ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file))
                    }
                    LabeledContent(L("Created"), value: values?.creationDate?.formatted() ?? "—")
                    LabeledContent(L("Modified"), value: item.date == .distantPast ? "—" : item.date.formatted())
                    Text(item.url.path).textSelection(.enabled).foregroundStyle(.secondary)
                    if item.photo || item.video {
                        Divider()
                        Text(item.photo ? L("Photo details") : L("Video details")).font(.headline)
                        if reading { ProgressView().controlSize(.small) }
                        else if dimensions == nil { Text(L("Metadata unavailable")).foregroundStyle(.secondary) }
                        if let dimensions { LabeledContent(L("Resolution"), value:dimensions) }
                        ForEach(fields.indices,id:\.self) { i in
                            LabeledContent(fields[i].0) {
                                Text(verbatim:fields[i].1).multilineTextAlignment(.trailing)
                            }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).padding(.trailing,8)
            }.scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack {
                Button(L("Copy Path")) { PathBar.copy(item.url.path) }
                Spacer()
                Button(L("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 456,height:item.video || item.photo ? 500 : 340)
        .task(id:item) {
            defer { reading = false }
            if item.photo {
                let photo = await Task.detached { PhotoInfo(item.url) }.value
                fields = photo?.fields ?? []
                if let size = photo?.pixels { dimensions = "\(Int(size.width)) × \(Int(size.height))" }
            } else if item.video, let clip = try? await Clip(item.url) {
                dimensions = "\(Int(clip.size.width)) × \(Int(clip.size.height))"
                fields = await clip.infoFields()
            }
        }
    }
}
