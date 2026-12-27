import SwiftUI
import AVKit

private struct OutputOptions {
    var preset:Int
    var cap = 0
    var cq:Double?
    var text:String?
    var value:Double { cq ?? VideoPlan.qualities[preset] }
    func rate(_ plan:VideoPlan) -> Double {
        guard let text else { return plan.suggested }
        return Double(text.replacingOccurrences(of:",",with:".")) ?? 0
    }
}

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
    @State private var available = CGSize(width:1200,height:800)
    private var previewHeight:CGFloat { max(200,available.height * 0.92 - 250) }
    private var previewWidth:CGFloat { available.width * 0.94 - 48 }
    @Environment(\.dismiss) var dismiss

    @State private var allowSoftware = false
    @State private var abr = false
    @State private var clips = [URL:Clip]()
    @State private var failures = [URL:String]()
    // nil identifies the combined output, independent of clip order.
    @State private var options = [URL?:OutputOptions]()

    private var groups:[[URL]] { merged ? [urls] : urls.map { [$0] } }
    private func settings(_ group:[URL]) -> Binding<OutputOptions> {
        let key = merged ? nil : group.first
        return Binding(get:{ options[key] ?? OutputOptions(preset:quality) },
                       set:{ options[key] = $0 })
    }

    private func plan(_ group:[URL]) throws -> VideoPlan {
        let items = group.compactMap { clips[$0] }
        guard items.count == group.count else {
            throw Problem(group.compactMap { failures[$0] }.first ?? L("Reading metadata…"))
        }
        let config = settings(group).wrappedValue
        return try VideoPlan(items,quality:config.preset,cap:config.cap)
    }

    private var ready:[[URL]] {
        groups.filter { group in
            guard let p = try? plan(group) else { return false }
            return !abr || p.estimate(settings(group).wrappedValue.rate(p)) != nil
        }
    }

    private var controls:some View {
        HStack(spacing:20) {
            VStack(alignment:.leading) {
                Text(L("Mode")).font(.headline)
                Picker("",selection:$merged) {
                    Text(L("Compress Individually")).tag(false)
                    Text(L("Merge and Compress")).tag(true)
                }.labelsHidden().pickerStyle(.segmented)
            }
            VStack(alignment:.leading) {
                Text(L("Rate control")).font(.headline)
                Picker("",selection:$abr) {
                    Text(L("Fixed quality")).tag(false)
                    Text(L("Average bitrate")).tag(true)
                }.labelsHidden().pickerStyle(.segmented)
            }
        }
    }

    @ViewBuilder private func details(_ group:[URL]) -> some View {
        let config = settings(group)
        switch Result(catching:{ try plan(group) }) {
        case .failure(let error):
            Text(error.localizedDescription).foregroundStyle(.orange)
        case .success(let p):
            let source = p.sourceMbps > 0 ? String(format:"%.3f Mbps",p.sourceMbps) : "—"
            let fps = Double(group.first.flatMap { clips[$0]?.fps } ?? 0)
            let target = config.wrappedValue.rate(p)
            VStack(alignment:.leading,spacing:8) {
                Text(source + String(format:"   ·   %.2f → %.2f FPS   ·   ",fps,p.fps) + LF("Audio %.0f kbps",p.audioBps/1000))
                    .foregroundStyle(.secondary).monospacedDigit()
                HStack(spacing:12) {
                    Picker(L("FPS limit"),selection:config.cap) {
                        Text(L("Original FPS")).tag(0)
                        ForEach([24,25,30,50,60],id:\.self) { n in
                            Text("\(n) FPS").tag(n).disabled(Double(n) >= fps)
                        }
                    }.labelsHidden().frame(width:130)
                    Picker(L("Quality"),selection:Binding(get:{ config.wrappedValue.preset },set:{
                        config.wrappedValue.preset = $0
                        config.wrappedValue.cq = nil
                    })) {
                        ForEach(CompressionQuality.allCases,id:\.self) { Text($0.title).tag($0.rawValue) }
                    }.labelsHidden().frame(width:148)
                    Divider().frame(height:18)
                    if abr {
                        TextField("",text:Binding(get:{ config.wrappedValue.text ?? String(format:"%.3g",p.suggested) },set:{ config.wrappedValue.text=$0 }))
                            .textFieldStyle(.roundedBorder).frame(width:74).accessibilityLabel(L("Target"))
                        Text("Mbps")
                        if let n = p.estimate(target) { Text("≈ " + bytes(n)).foregroundStyle(.secondary) }
                    } else {
                        Text(String(format:"CQ %.2f",config.wrappedValue.value)).monospacedDigit()
                        Slider(value:Binding(get:{ config.wrappedValue.value },set:{ config.wrappedValue.cq=$0 }),in:0...1,step:0.01)
                            .accessibilityLabel(L("Fixed quality"))
                    }
                    Spacer(minLength:0)
                    Button {
                        if abr { config.wrappedValue.text=nil } else { config.wrappedValue.cq=nil }
                    } label:{ Image(systemName:"arrow.counterclockwise") }
                    .buttonStyle(.borderless).help(L("Suggested"))
                }
                if abr && p.estimate(target) == nil {
                    Text(L("Enter a positive rate below the source video rate. Re-encoding may increase size and reduce quality.")).foregroundStyle(.orange)
                }
            }.font(.callout)
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label(L("Video Workshop"),systemImage:"film.stack").font(.title2.bold()).foregroundStyle(.primary)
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
                let eligible = ready
                Text(abr ? L("Single pass · Estimated from duration and audio + video rates. Invalid items are skipped.") : L("Single pass · Higher CQ favors detail and generally produces larger files."))
                    .foregroundStyle(.secondary)
                if merged && !urls.isEmpty { details(urls).padding(12).background(.background,in:RoundedRectangle(cornerRadius:10)) }
                List {
                    ForEach(urls,id:\.self) { url in
                        VStack(alignment:.leading) {
                            Label(url.lastPathComponent,systemImage:"film").font(.headline).lineLimit(1).truncationMode(.middle)
                            if !merged { details([url]) }
                        }.padding(.vertical,8)
                    }.onMove{urls.move(fromOffsets:$0,toOffset:$1)}
                }.listStyle(.inset).frame(height:merged ? 130 : 248).clipShape(RoundedRectangle(cornerRadius:10))
                Toggle(L("Allow software encoding if hardware is unavailable (slower)"),isOn:$allowSoftware)
                Text(L("Drag to reorder. Review each output before confirming. HDR requires Save As and may lose dynamic metadata.")).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(L("Close")){dismiss()}
                    Spacer()
                    Text(LF("%d ready of %d",eligible.count,groups.count))
                    Button(L("Start")) {
                        pending = eligible
                        start()
                    }
                        .disabled(eligible.isEmpty || urls.contains { clips[$0] == nil && failures[$0] == nil } || (merged && urls.count<2)).buttonStyle(.borderedProminent)
                }
            }
            if !message.isEmpty {Text(message).foregroundStyle(.orange).textSelection(.enabled)}
        }.padding(24).frame(width:result == nil ? 800 : previewWidth + 48).interactiveDismissDisabled()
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
            if merged {
                let width = min(previewWidth,previewHeight * 16 / 9)
                PlaybackView(player:output)
                    .frame(width:width,height:width * 9 / 16)
                    .background(.black).frame(maxWidth:.infinity)
            } else {
                PairedPreview(original:original,output:output,height:previewHeight)
                    .id(r.output)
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
        message="";progress=0
        job = Task {
            do {
                let config = settings(group).wrappedValue
                let target = abr ? config.rate(try plan(group)) : nil
                let rendered = try await Encoder.run(group,quality:config.preset,cap:config.cap,cq:config.value,mbps:target,allowSoftware:allowSoftware){value in Task { @MainActor in progress=value }}
                if let screen = NSApp.keyWindow?.screen ?? NSScreen.main { available = screen.visibleFrame.size }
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
            guard r.ownsOutput else { throw Problem(L("Output verification failed. Originals were preserved.")) }
            if dest.deletingLastPathComponent().standardizedFileURL == r.output.deletingLastPathComponent().standardizedFileURL {
                try Files.move(r.output,to:dest)
            } else {
                try Files.fm.copyItem(at:r.output,to:dest)
            }
            Workspace.notifyChanges(in: [dest.deletingLastPathComponent()])
            if merged {clean=true;message=L("Saved to ")+dest.path}else{next()}
        } catch {message=error.localizedDescription}
    }
    func replace(_ r:Render){
        let src=r.sources[0]
        do {
            guard r.ownsOutput, r.unchanged(), let date=r.originalDate,try src.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate == date,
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
        original.replaceCurrentItem(with:nil);output.replaceCurrentItem(with:nil)
        if let result, result.ownsOutput { try? Files.fm.removeItem(at:result.output) }
        result=nil
        pending.removeFirst()
        start()
    }
    func end(){next()}
}
