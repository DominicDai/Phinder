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

    @State private var allowSoftware = false
    @State private var abr = false
    @State private var cap = 0
    @State private var clips = [URL:Clip]()
    @State private var failures = [URL:String]()
    @State private var edits = [[URL]:String]()
    @State private var targets = [[URL]:Double]()

    private var groups:[[URL]] { merged ? [urls] : urls.map { [$0] } }
    private func plan(_ group:[URL]) throws -> VideoPlan {
        let items = group.compactMap { clips[$0] }
        guard items.count == group.count else {
            throw Problem(group.compactMap { failures[$0] }.first ?? L("Reading metadata…"))
        }
        return try VideoPlan(items,quality:quality,cap:cap)
    }
    private func rate(_ group:[URL], _ p:VideoPlan) -> Double {
        guard let text = edits[group] else { return p.suggested }
        return Double(text.replacingOccurrences(of:",",with:".")) ?? 0
    }
    private var ready:[[URL]] {
        groups.filter { group in
            guard let p = try? plan(group) else { return false }
            return !abr || p.estimate(rate(group,p)) != nil
        }
    }
    private var controls:some View {
        Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:10) {
            GridRow {
                Text(L("Mode"))
                Picker("",selection:$merged) {
                    Text(L("Compress Individually")).tag(false)
                    Text(L("Merge and Compress")).tag(true)
                }.labelsHidden().pickerStyle(.segmented)
            }
            GridRow {
                Text(L("Rate control"))
                Picker("",selection:$abr) {
                    Text(L("Fixed quality")).tag(false)
                    Text(L("Average bitrate")).tag(true)
                }.labelsHidden().pickerStyle(.segmented)
            }
            GridRow {
                Text(L("Quality"))
                Picker("",selection:$quality){
                    ForEach(CompressionQuality.allCases,id:\.self) { Text($0.title).tag($0.rawValue) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            GridRow {
                Text(L("FPS limit"))
                Picker("",selection:$cap) {
                    Text(L("Original FPS")).tag(0)
                    ForEach([24,25,30,50,60],id:\.self) { Text(String($0)).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
        }
    }
    private func details(_ group:[URL]) -> AnyView {
        do {
            let p = try plan(group)
            let target = rate(group,p)
            let source = p.sourceMbps > 0 ? String(format:"%.3f Mbps",p.sourceMbps) : "—"
            let fps = String(format:"%.2f → %.2f FPS",Double(clips[group[0]]!.fps),p.fps)
            return AnyView(VStack(alignment:.leading,spacing:4) {
                Text(source + " · " + fps + " · " + LF("Audio %.0f kbps",p.audioBps/1000)).foregroundStyle(.secondary)
                if abr {
                    HStack {
                        Text(L("Target"))
                        TextField("",text:Binding(get:{ edits[group] ?? String(format:"%.3g",p.suggested) },set:{ edits[group]=$0 }))
                            .textFieldStyle(.roundedBorder).frame(width:78)
                        Text("Mbps")
                        Button(L("Suggested")){ edits[group]=nil }.disabled(edits[group] == nil)
                        if let n = p.estimate(target) { Text("≈ " + bytes(n)) }
                    }
                    if p.estimate(target) == nil {
                        Text(L("Enter a positive rate below the source video rate. Re-encoding may increase size and reduce quality.")).foregroundStyle(.orange)
                    }
                }
            }.font(.callout))
        } catch { return AnyView(Text(error.localizedDescription).foregroundStyle(.orange)) }
    }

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
                controls
                Toggle(L("Allow software encoding if hardware is unavailable (slower)"),isOn:$allowSoftware)
                let eligible = ready
                Text(abr ? L("Single pass · Estimated from duration and audio + video rates. Invalid items are skipped.") : L("Single pass · Quality varies by preset. File size depends on scene complexity."))
                    .foregroundStyle(.secondary)
                if merged && !urls.isEmpty { details(urls) }
                List {
                    ForEach(urls,id:\.self) { url in
                        VStack(alignment:.leading) {
                            Label(url.lastPathComponent,systemImage:"film").lineLimit(1)
                            if !merged { details([url]) }
                        }.padding(.vertical,4)
                    }.onMove{urls.move(fromOffsets:$0,toOffset:$1)}
                }.frame(height:170)
                Text(L("Drag to reorder. Review each output before confirming. HDR requires Save As and may lose dynamic metadata.")).foregroundStyle(.secondary)
                HStack {
                    Button(L("Close")){dismiss()}
                    Spacer()
                    Text(LF("%d ready of %d",eligible.count,groups.count))
                    Button(L("Start")) {
                        pending = eligible
                        targets.removeAll()
                        if abr {
                            for group in pending {
                                if let p = try? plan(group) { targets[group] = rate(group,p) }
                            }
                        }
                        start()
                    }
                        .disabled(eligible.isEmpty || urls.contains { clips[$0] == nil && failures[$0] == nil } || (merged && urls.count<2)).buttonStyle(.borderedProminent)
                }
            }
            if !message.isEmpty {Text(message).foregroundStyle(.orange).textSelection(.enabled)}
        }.padding(24).frame(width:800).interactiveDismissDisabled()
        .task {
            for url in urls {
                if Task.isCancelled { return }
                do { clips[url] = try await Clip(url) }
                catch { failures[url] = error.localizedDescription }
            }
        }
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
                let rendered = try await Encoder.run(group,quality:quality,cap:cap,mbps:targets[group],allowSoftware:allowSoftware){value in Task { @MainActor in progress=value }}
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
