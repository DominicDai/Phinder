import SwiftUI
import AVKit

struct Export:View {
    let w:Workspace
    @State var urls:[URL]
    @State private var merged = false
    @State var quality: Int
    @State private var pending = [[URL]]()
    @State private var result:Render?
    @State private var job:Task<Void,Never>?
    @State private var progress = 0.0
    @State private var message = ""
    @State private var clean = false
    @State private var confirm = false
    @State private var original = AVPlayer()
    @State private var output = AVPlayer()
    @State private var position = 0.0
    @Environment(\.dismiss) var dismiss

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(L("Video Workshop")).font(.title2.bold())
                Spacer()
                Text(L("HEVC · Original resolution")).foregroundStyle(.secondary)
            }
            if let result {
                comparison(result)
            } else if job != nil {
                Text(pending.first?.first?.lastPathComponent ?? "")
                ProgressView(value:progress)
                Text(LF("Encoding · %d remaining",pending.count))
                Button(L("Cancel Task")){ job?.cancel() }
            } else {
                Picker(L("Mode"),selection:$merged) {
                    Text(L("Compress Individually")).tag(false)
                    Text(L("Merge and Compress")).tag(true)
                }.pickerStyle(.segmented)
                Picker(L("Quality"),selection:$quality){
                    ForEach(CompressionQuality.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }.pickerStyle(.segmented)
                List {
                    ForEach(urls,id:\.self) { url in
                        Label(url.lastPathComponent,systemImage:"film")
                    }.onMove{urls.move(fromOffsets:$0,toOffset:$1)}
                }.frame(height:200)
                Text(L("Drag to reorder. Review each output before confirming. HDR requires Save As and may lose dynamic metadata.")).foregroundStyle(.secondary)
                HStack {
                    Button(L("Close")){dismiss()}
                    Spacer()
                    Button(L("Start")) {pending = merged ? [urls] : urls.map{[$0]}; start()}
                        .disabled(urls.isEmpty || (merged && urls.count<2)).buttonStyle(.borderedProminent)
                }
            }
            if !message.isEmpty {Text(message).foregroundStyle(.orange).textSelection(.enabled)}
        }.padding(24).frame(width:800).interactiveDismissDisabled()
        .confirmationDialog(L("Move these originals to the Trash?"),isPresented:$confirm) {
            Button(L("Move to Trash"),role:.destructive) {
                guard let result, result.unchanged() else {message=L("Original changed and was preserved.");return}
                w.perform(.trash,result.sources)
                end()
            }
            Button(L("Keep Originals"),role:.cancel){end()}
        } message:{Text(urls.map(\.lastPathComponent).joined(separator:"\n"))}
    }
    func comparison(_ r:Render)->some View {
        VStack(alignment:.leading) {
            HStack {
                if !merged {VideoPlayer(player:original)}
                VideoPlayer(player:output)
            }.frame(height:260)
            HStack {
                Button(L("Play in Sync")){original.play();output.play()}
                Button(L("Pause")){original.pause();output.pause()}
                Slider(value:$position,in:0...1,onEditingChanged:{editing in
                    if !editing, let duration = output.currentItem?.duration, duration.isNumeric {
                        let t = CMTimeMultiplyByFloat64(duration,multiplier:position)
                        original.seek(to:t);output.seek(to:t)
                    }
                })
            }
            Text("\(Int(r.size.width)) × \(Int(r.size.height)) · \(r.hdr ? "HDR":"SDR") · " + LF("Original %@ → Output %@",bytes(r.originalBytes),bytes(r.bytes)))
            Text(r.bytes>=r.originalBytes ? L("Output is no smaller. Keep the original.") : LF("Estimated savings: %@ (%d%%)",bytes(r.originalBytes-r.bytes),Int(100-r.bytes*100/max(1,r.originalBytes))))
            HStack {
                if clean {
                    Button(L("Keep Originals")){end()}
                    Button(L("Choose Originals to Trash…")){confirm=true}.disabled(r.hdr)
                } else {
                    Button(L("Discard Output")){next()}
                    Spacer()
                    Button(L("Save As…")){save(r)}
                    if !merged {
                        Button(L("Replace Original")){replace(r)}
                            .disabled(r.hdr || !["mov","mp4"].contains(r.sources[0].pathExtension.lowercased()) || r.bytes>=r.originalBytes)
                    }
                }
            }
        }
    }
    func bytes(_ n:Int)->String {ByteCountFormatter.string(fromByteCount:Int64(n),countStyle:.file)}
    func start(){
        guard let group=pending.first else { dismiss();return }
        message="";progress=0;position=0
        job = Task {
            do {
                let rendered = try await Encoder.run(group,quality:quality){value in Task { @MainActor in progress=value }}
                result=rendered
                output.replaceCurrentItem(with:AVPlayerItem(url:rendered.output))
                if !merged { original.replaceCurrentItem(with:AVPlayerItem(url:group[0]));original.isMuted=true }
            } catch {
                message=Task.isCancelled ? L("Canceled. Originals unchanged.") : error.localizedDescription
                urls=pending.flatMap{$0}
            }
            job=nil
        }
    }
    func save(_ r:Render){
        let dialog=NSSavePanel()
        dialog.nameFieldStringValue = (merged ? L("Merged") : r.sources[0].deletingPathExtension().lastPathComponent+"-HEVC")+"."+r.output.pathExtension
        dialog.directoryURL=r.sources[0].deletingLastPathComponent()
        dialog.allowedContentTypes = r.output.pathExtension=="mov" ? [.quickTimeMovie]:[.mpeg4Movie]
        guard dialog.runModal() == .OK, let dest=dialog.url else{return}
        do {
            try Files.fm.copyItem(at:r.output,to:dest)
            Workspace.notifyChanges(in: [dest.deletingLastPathComponent()])
            if merged {clean=true;message=L("Saved to ")+dest.path}else{next()}
        } catch {message=error.localizedDescription}
    }
    func replace(_ r:Render){
        let src=r.sources[0]
        do {
            guard r.unchanged(), let date=r.originalDate,try src.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate == date,
                  try Render.bytes(src)==r.originalBytes else {throw Problem(L("Source changed. Save as a new file."))}
            let backup=try Files.trash(src)
            do { try Files.move(r.output,to:src) }
            catch {
                do { try Files.move(backup,to:src) }
                catch {message=L("Replacement failed. Original remains at ")+backup.path;return}
                throw error
            }
            Workspace.notifyChanges(in: [src.deletingLastPathComponent()])
            next()
        } catch { message=error.localizedDescription }
    }
    func next(){
        original.pause();output.pause()
        if let result { try? Files.fm.removeItem(at:result.output) }
        result=nil
        pending.removeFirst()
        start()
    }
    func end(){next()}
}
