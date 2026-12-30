import SwiftUI
import AVKit

private func bytes(_ n:Int)->String {ByteCountFormatter.string(fromByteCount:Int64(n),countStyle:.file)}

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

private struct EncodingProgress:View {
    @Binding var value:Double
    var body:some View { ProgressView(value:value) }
}

struct Export:View {
    let queue:Workshop
    private var urls:[URL] { queue.urls }
    @AppStorage(Preference.quality) private var defaultQuality = CompressionQuality.balanced
    @State private var merged = false
    @State private var pending = [[URL]]()
    @State private var result:Render?
    @State private var job:Task<Void,Never>?
    @State private var progress = 0.0
    @State private var stage = ""
    @State private var pausedForError = false
    @State private var message = ""
    @State private var allowSoftware = false
    @State private var abr = false
    @State private var items = [URL:Item]()
    @State private var clips = [URL:Clip]()
    @State private var failures = [URL:String]()
    // nil identifies the combined output, independent of clip order.
    @State private var options = [URL?:OutputOptions]()

    private var groups:[[URL]] { merged && !urls.isEmpty ? [urls] : urls.map { [$0] } }
    private func settings(_ group:[URL]) -> Binding<OutputOptions> {
        let key = merged ? nil : group.first
        return Binding(get:{ options[key] ?? OutputOptions(preset:defaultQuality.rawValue) },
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

    private var encodingHint:String {
        let inputs = pending.first ?? urls
        let container:String
        if let first = inputs.first {
            let ext = Encoder.outputExtension(for:first)
            let uniform = merged || inputs.dropFirst().allSatisfy { Encoder.outputExtension(for:$0) == ext }
            container = uniform ? ext.uppercased() : "MP4 / MOV"
        } else {
            container = "MP4 / MOV"
        }
        let automatic = EncodingPasses.wantsMultiple(abr: abr, quality: settings(inputs).wrappedValue.preset)
        let mode = automatic ? L("ABR · Multi-pass if available") : abr ? L("ABR · Single pass") : L("CQ · Single pass")
        let note = inputs.contains { clips[$0]?.hdr == true }
            ? L("HDR requires Save As and may lose dynamic metadata.")
            : merged ? L("First clip determines container.") : abr ? L("Size is estimated.") : L("Higher CQ retains more detail.")
        return ["HEVC (H.265)",container,mode,L("Original resolution"),note].joined(separator:"  ·  ")
    }

    private var controls:some View {
        HStack(alignment:.center,spacing:10) {
            Text(L("Mode")).fontWeight(.medium)
            Picker(L("Mode"),selection:$merged) {
                Text(L("Compress Individually")).tag(false)
                Text(L("Merge and Compress")).tag(true)
            }
            Spacer(minLength:8)
            Text(L("Rate control")).fontWeight(.medium)
            Picker(L("Rate control"),selection:$abr) {
                Text(L("Fixed quality")).tag(false)
                Text(L("Average bitrate")).tag(true)
            }
        }
        .labelsHidden().pickerStyle(.segmented).lineLimit(1)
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
                Text(source + String(format:"   ·   %.2f → %.2f FPS   ·   ",fps,p.fps) + (p.audioBps > 0 ? LF("Audio %.0f kbps",p.audioBps/1000) : L("No audio")))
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
                        Slider(value:Binding(get:{ config.wrappedValue.value },set:{ config.wrappedValue.cq=($0*100).rounded()/100 }),in:0...1)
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

    @State private var targeted = false

    private func remove(_ url:URL) {
        queue.urls.removeAll { $0 == url }
        items[url] = nil
        clips[url] = nil
        failures[url] = nil
        options[url] = nil
        queue.notice = ""
    }

    var body: some View {
        @Bindable var model = queue
        let eligible = ready
        let lockedURLs = Set(pending.joined())
        VStack(spacing:12) {
            controls.disabled(queue.active)
            if queue.active {
                HStack(spacing:12) {
                    if pausedForError {
                        Text(pending.first?.first?.lastPathComponent ?? "").lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(L("Stop Queue")) { stopQueue() }
                        if !merged {
                            Button(L("Skip")) {
                                pending.removeFirst()
                                start()
                            }
                        }
                        Button(L("Retry")) { start() }.buttonStyle(.borderedProminent)
                    } else if result != nil {
                        Image(systemName:"checkmark.circle.fill").foregroundStyle(.green)
                        Text(pending.first?.first?.lastPathComponent ?? "").lineLimit(1)
                        Spacer()
                        Button(L("Encoded preview")) { queue.preview?.makeKeyAndOrderFront(nil) }.buttonStyle(.borderedProminent)
                    } else {
                        Text(LF("Encoding · %d remaining",pending.count))
                        if !stage.isEmpty { Text(stage).font(.caption).monospacedDigit() }
                        EncodingProgress(value:$progress)
                        Button(L("Cancel Task")) { job?.cancel() }
                    }
                }.padding(12).background(.quaternary,in:RoundedRectangle(cornerRadius:10))
            } else if merged && !urls.isEmpty {
                details(urls).padding(12).background(.background,in:RoundedRectangle(cornerRadius:10))
            }
            VStack(spacing:0) {
                if !urls.isEmpty {
                    List {
                        ForEach(urls,id:\.self) { url in
                            let locked = lockedURLs.contains(url)
                            VStack(alignment:.leading,spacing:7) {
                                HStack {
                                    if !queue.active { Image(systemName:"line.3.horizontal").foregroundStyle(.tertiary) }
                                    if let item = items[url] {
                                        Thumbnail(item:item).frame(width:62,height:36)
                                            .background(.black).clipShape(RoundedRectangle(cornerRadius:5))
                                    } else { Image(systemName:"film").foregroundStyle(.tint) }
                                    Text(url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle).help(url.path)
                                    Spacer()
                                    if let clip = clips[url] {
                                        Text("\(Int(clip.size.width)) × \(Int(clip.size.height))  ·  \(clip.hdr ? "HDR" : "SDR")")
                                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                    }
                                    Button { remove(url) } label:{ Image(systemName:"xmark.circle.fill").font(.title3) }
                                        .buttonStyle(.borderless).foregroundStyle(.secondary).disabled(locked)
                                        .help(L("Remove from queue")).accessibilityLabel(L("Remove from queue"))
                                }
                                if let clip = clips[url], clip.saveOnly {
                                    Text(clip.protectionNotice).font(.caption).foregroundStyle(.orange)
                                }
                                if !merged { details([url]).disabled(locked) }
                            }.padding(.vertical,7)
                        }.onMove(perform:queue.active ? nil : { model.urls.move(fromOffsets:$0,toOffset:$1) })
                    }.listStyle(.inset)
                    Divider()
                }
                VStack(spacing:10) {
                    if urls.isEmpty {
                        Image(systemName:"tray.and.arrow.down").font(.system(size:38,weight:.light)).foregroundStyle(.tint)
                    }
                    Text(L("Drop videos here")).font(urls.isEmpty ? .title3.bold() : .callout)
                    if urls.isEmpty { Text(L("Add files from Finder or Phinder.")).foregroundStyle(.secondary) }
                }.frame(maxWidth:.infinity,maxHeight:urls.isEmpty ? .infinity : 38)
                .contentShape(Rectangle()).onTapGesture { queue.choose() }
                .accessibilityAddTraits(.isButton).accessibilityAction { queue.choose() }
            }
            .background(Color(nsColor:.controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(targeted ? Color.accentColor : Color.secondary.opacity(0.22),lineWidth:targeted ? 2 : 1))
            .dropDestination(for:FileDrag.self) { items,_ in
                queue.add(items.flatMap(\.urls))
            } isTargeted:{ targeted = $0 }
            if !message.isEmpty || !queue.notice.isEmpty {
                Label(message.isEmpty ? queue.notice : message,systemImage:"exclamationmark.triangle").font(.callout).foregroundStyle(.orange).lineLimit(2).textSelection(.enabled).help(message.isEmpty ? queue.notice : message)
            }
            HStack {
                Toggle(L("Allow software encoding if hardware is unavailable (slower)"),isOn:$allowSoftware)
                    .controlSize(.small).disabled(queue.active && !pausedForError)
                Spacer()
                Text(LF("%d ready of %d",eligible.count,groups.count)).foregroundStyle(.secondary).monospacedDigit()
                Button(L("Start")) {
                    pending = eligible
                    queue.active = true
                    start()
                }.buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(queue.active || eligible.isEmpty || urls.contains { clips[$0] == nil && failures[$0] == nil } || (merged && urls.count<2))
            }
            Text(encodingHint)
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth:.infinity,alignment:.leading)
                .help(merged ? L("Drag to reorder. Review each output before confirming. HDR requires Save As and may lose dynamic metadata.") :
                    abr ? L("Estimated from duration and audio + video rates. Invalid items are skipped.") : L("Single pass · Higher CQ favors detail and generally produces larger files."))
        }.padding(.horizontal,18).padding(.vertical,14)
        .task(id:urls) {
            for url in urls where clips[url] == nil && failures[url] == nil {
                if Task.isCancelled { return }
                do {
                    let clip = try await Clip(url)
                    guard !Task.isCancelled else { return }
                    let info = try? url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
                    items[url] = Item(url:url,folder:false,photo:false,video:true,
                                      date:info?.contentModificationDate ?? .distantPast,
                                      size:info?.fileSize ?? 0,name:url.lastPathComponent)
                    clips[url] = clip
                } catch { if !Task.isCancelled { failures[url] = error.localizedDescription } }
            }
        }
    }
    private func stopQueue() {
        pausedForError = false
        pending.removeAll()
        queue.active = false
        message = ""
    }

    func start(){
        pausedForError = false
        message = ""
        guard let group=pending.first else { queue.active=false;return }
        guard let first = group.first else { return }
        let folder = first.deletingLastPathComponent()
        stage = ""
        progress=0
        job = Task {
            do {
                let config = settings(group).wrappedValue
                let target = abr ? config.rate(try plan(group)) : nil
                let expected = group.compactMap { clips[$0]?.sourceStamp }
                let rendered = try await Encoder.run(group,quality:config.preset,cap:config.cap,cq:config.value,mbps:target,allowSoftware:allowSoftware,expected:expected,stage:{ text in
                    Task { @MainActor in
                        if stage.isEmpty { Workspace.notifyChanges(in:[folder]) }
                        stage = text
                    }
                }){value in Task { @MainActor in progress=value }}
                result = rendered
                queue.present(rendered) {
                    guard result?.output == rendered.output else { return }
                    queue.finishPreview()
                    result = nil
                    pending.removeFirst()
                    for url in group { remove(url) }
                    start()
                }
            } catch {
                if Task.isCancelled {
                    stopQueue()
                    message = L("Canceled. Originals unchanged.")
                } else {
                    pausedForError = true
                    let failure = error as NSError
                    let detail = (failure.userInfo[NSUnderlyingErrorKey] as? NSError) ?? failure
                    let code = error is Problem ? "" : " (\(detail.domain) \(detail.code))"
                    message = [stage, error.localizedDescription + code].filter { !$0.isEmpty }.joined(separator:" · ")
                }
            }
            Workspace.notifyChanges(in:[folder])
            job=nil
        }
    }
}

extension Render {
    var canTrashMergedSources:Bool {
        sources.count > 1 && !saveOnly && !hdr && Set(sources).count == sources.count
    }

    @MainActor func trashAfterSaving(_ saved:SavedOutput, in workspace:Workspace, completion:@escaping (String)->Void) {
        guard saved.unchanged else {
            completion(L("Saved video changed or is missing. Originals were preserved."))
            return
        }
        guard canTrashMergedSources, unchanged(), !workspace.busy else {
            completion(L("Originals were kept. Check the source files and current file operations."))
            return
        }
        workspace.perform(.trash,sources,verified:Dictionary(uniqueKeysWithValues:zip(sources,inputs)),
                          requiredOutput:(saved.url,saved.stamp),completion:completion)
    }
}

struct OutputPreview:View {
    let w:Workspace
    let r:Render
    let finished:() -> Void
    private var merged:Bool { r.sources.count > 1 }
    @State private var message = ""
    @State private var savedWithWarning = false
    private var cleanupTitle:String { LF("Save and delete %d original videos",r.sources.count) }
    @State private var original = AVPlayer()
    @State private var output = AVPlayer()

    var body:some View {
        VStack(spacing:12) {
            HStack(spacing:10) {
                Image(systemName:"checkmark.circle.fill").foregroundStyle(.green).font(.title2)
                Text(L("Encoded preview")).font(.headline)
                Spacer()
                Text(r.passes.label).font(.caption).foregroundStyle(.secondary)
                Text("HEVC   ·   \(Int(r.size.width)) × \(Int(r.size.height))   ·   \(r.hdr ? "HDR":"SDR")")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            GeometryReader { proxy in
                if merged {
                    let width = min(proxy.size.width,proxy.size.height * 16 / 9)
                    PlaybackView(player:output).frame(width:width,height:width * 9 / 16)
                        .background(.black).clipShape(RoundedRectangle(cornerRadius:10))
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    PairedPreview(original:original,output:output,height:max(100,proxy.size.height-40))
                }
            }
            HStack {
                Text(LF("Original %@ → Output %@",bytes(r.originalBytes),bytes(r.bytes))).monospacedDigit()
                Spacer()
                if r.bytes >= r.originalBytes {
                    Text(L("Output is no smaller. Keep the original.")).foregroundStyle(.orange)
                } else {
                    Text(LF("Estimated savings: %@ (%d%%)",bytes(r.originalBytes-r.bytes),Int(100-r.bytes*100/max(1,r.originalBytes))))
                        .foregroundStyle(.green).fontWeight(.medium)
                }
            }
            if r.saveOnly { Text(L("Some tracks or frame timings may change. Save As only.")).foregroundStyle(.orange) }
            if r.hdr { Text(L("HDR requires Save As and may lose dynamic metadata.")).foregroundStyle(.orange) }
            if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled).help(message) }
            Divider()
            HStack {
                if Workshop.shared.saving {
                    ProgressView().controlSize(.small)
                    Text(L("Saving video…"))
                    Spacer()
                } else if savedWithWarning {
                    Spacer()
                    Button(L("Done")){next()}.buttonStyle(.borderedProminent)
                } else {
                    Button(L("Discard Output")){next()}
                    Spacer()
                    if merged {
                        Button(cleanupTitle + "…",role:.destructive){save(r,trashOriginals:true)}
                            .disabled(!r.canTrashMergedSources || w.busy)
                            .help(L("After saving and verifying the merged video, move the listed originals to the Trash."))
                    } else {
                        Button(L("Replace Original")){replace(r)}
                            .disabled(r.saveOnly || r.hdr || !["mov","mp4"].contains(r.sources[0].pathExtension.lowercased()) || r.bytes>=r.originalBytes)
                    }
                    Button(L("Save As…")){save(r)}.buttonStyle(.borderedProminent)
                }
            }.controlSize(.large)
        }.padding(.horizontal,18).padding(.vertical,14)
        .onAppear {
            guard output.currentItem == nil else { return }
            output.replaceCurrentItem(with:AVPlayerItem(url:r.output))
            if !merged { original.replaceCurrentItem(with:AVPlayerItem(url:r.sources[0])); original.isMuted=true }
        }
        .onReceive(NotificationCenter.default.publisher(for:Workshop.hidePreview)) { event in
            if event.object as? NSWindow === Workshop.shared.preview {
                original.pause(); output.pause()
            }
        }
    }

    func save(_ r:Render, trashOriginals:Bool = false){
        let dialog=NSSavePanel()
        if trashOriginals {
            guard r.canTrashMergedSources, !w.busy else { return }
            dialog.prompt = cleanupTitle
            dialog.message = L("After saving and verifying the merged video, move the listed originals to the Trash.")
            let paths = NSTextView.scrollableTextView()
            paths.frame.size = NSSize(width:420,height:min(140,CGFloat(r.sources.count)*32+12))
            paths.hasVerticalScroller = true
            if let text = paths.documentView as? NSTextView {
                text.isEditable = false
                text.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
                text.string = r.sources.map(\.path).joined(separator:"\n")
            }
            dialog.accessoryView = paths
        }
        dialog.nameFieldStringValue = r.suggestedFilename
        dialog.directoryURL=r.sources[0].deletingLastPathComponent()
        dialog.allowedContentTypes = r.output.pathExtension=="mov" ? [.quickTimeMovie]:[.mpeg4Movie]
        guard dialog.runModal() == .OK, let dest=dialog.url else{return}
        guard !Workshop.shared.saving else { return }
        Workshop.shared.saving = true
        message = ""
        Task {
            do {
                let result = try await Task.detached(priority:.userInitiated) {
                    try r.save(to:dest)
                }.value
                Workspace.notifyChanges(in:[dest.deletingLastPathComponent(),r.output.deletingLastPathComponent()])
                guard trashOriginals else {
                    Workshop.shared.saving = false
                    next()
                    return
                }
                r.trashAfterSaving(result,in:w) { failure in
                    Workshop.shared.saving = false
                    if failure.isEmpty { next() }
                    else {
                        savedWithWarning = true
                        message = failure + "\n" + L("Saved to ") + dest.path
                    }
                }
            } catch {
                Workshop.shared.saving = false
                message = error.localizedDescription
            }
        }
    }
    func replace(_ r:Render){
        guard !Workshop.shared.saving else { return }
        Workshop.shared.saving = true
        message = ""
        original.pause()
        output.pause()
        Task {
            defer { Workshop.shared.saving = false }
            do {
                try await Task.detached(priority:.userInitiated) { try r.replaceOriginal() }.value
                Workspace.notifyChanges(in:[r.sources[0].deletingLastPathComponent()])
                next()
            } catch {
                message = error.localizedDescription
                Workspace.notifyChanges(in:[r.sources[0].deletingLastPathComponent()])
            }
        }
    }
    func next(){
        original.pause();output.pause()
        original.replaceCurrentItem(with:nil);output.replaceCurrentItem(with:nil)
        if r.ownsOutput {
            try? Files.fm.removeItem(at:r.output)
            Workspace.notifyChanges(in:[r.output.deletingLastPathComponent()])
        }
        finished()
    }
}
