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

// SwiftUI menu pickers hug their titles on macOS. Use the available column
// width so a different selection or language cannot move the next field.
private struct WorkshopPicker: NSViewRepresentable {
    let title:String
    @Binding var selection:Int
    let choices:[(Int,String,Bool)]

    final class Coordinator:NSObject {
        var selection:Binding<Int>
        init(_ selection:Binding<Int>) { self.selection = selection }
        @objc func changed(_ sender:NSPopUpButton) {
            if let item = sender.selectedItem { selection.wrappedValue = item.tag }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($selection) }
    func makeNSView(context:Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame:.zero,pullsDown:false)
        button.setAccessibilityLabel(title)
        button.autoenablesItems = false
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        button.setContentHuggingPriority(.defaultLow,for:.horizontal)
        button.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        for (tag,name,_) in choices {
            button.addItem(withTitle:name)
            button.lastItem?.tag = tag
        }
        return button
    }
    func updateNSView(_ button:NSPopUpButton,context:Context) {
        context.coordinator.selection = $selection
        button.isEnabled = context.environment.isEnabled
        button.controlSize = context.environment.controlSize == .small ? .small : .regular
        for (tag,_,enabled) in choices { button.menu?.item(withTag:tag)?.isEnabled = enabled }
        button.selectItem(withTag:selection)
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:NSPopUpButton,context:Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width:width,height:nsView.intrinsicContentSize.height)
    }
}

struct WorkshopEstimate: View {
    let original: Int
    let estimated: Int?
    let compact: Bool

    private var originalText:String { original > 0 ? bytes(original) : "—" }
    private var tint: Color { (estimated ?? 0) > original && original > 0 ? .orange : .blue }

    static func savings(original:Int, estimated:Int) -> Double? {
        guard original > 0 else { return nil }
        return 100 * (1 - Double(estimated) / Double(original))
    }

    private func figure(_ label:String, _ value:String) -> some View {
        VStack(alignment:.leading, spacing:3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold))
        }
    }

    private func bar(_ n:Int) -> some View {
        GeometryReader { area in
            Capsule().fill(tint.opacity(0.16))
                .overlay(alignment:.leading) {
                    Capsule().fill(tint).frame(width:area.size.width * min(1, Double(n)/Double(original)))
                }
        }.frame(height:compact ? 4 : 7).accessibilityHidden(true)
    }

    var body:some View {
        HStack(spacing:compact ? 10 : 20) {
            if let n = estimated, let percent = Self.savings(original:original,estimated:n) {
                let summary = LF(percent < 0 ? "Est. increase %.1f%%" : "Est. savings %.1f%%",abs(percent))
                if compact {
                    VStack(spacing:5) {
                        Text(originalText + " → " + bytes(n)).font(.caption.weight(.medium))
                        bar(n)
                    }
                    Divider().frame(height:17)
                    Text(summary).font(.callout.bold()).foregroundStyle(tint)
                } else {
                    figure(L("Original size"),originalText)
                    Image(systemName:"arrow.right").foregroundStyle(.secondary)
                    figure(L("Estimated output"),bytes(n))
                    bar(n)
                    VStack(alignment:.trailing,spacing:3) {
                        Text(summary).font(.headline).foregroundStyle(tint)
                        Text(LF(percent < 0 ? "About %@ larger" : "About %@ smaller",bytes(abs(original-n))))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                if compact { Text(L("Original size") + " " + originalText).font(.caption.bold()) }
                else { figure(L("Original size"),originalText) }
                Spacer(minLength:0)
                Text("—").font(.caption).foregroundStyle(.secondary)
            }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal,compact ? 10 : 16)
        .frame(maxWidth:.infinity).frame(height:compact ? 42 : 68)
        .background(tint.opacity(0.09),in:RoundedRectangle(cornerRadius:compact ? 8 : 0))
        .help(L("Estimated from duration and audio + video rates. Invalid items are skipped."))
    }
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
        let mixed = !merged && pending.isEmpty && abr && inputs.contains {
            EncodingPasses.wantsMultiple(abr:true, quality:settings([$0]).wrappedValue.preset) != automatic
        }
        let mode = mixed ? "ABR" : automatic ? L("ABR · Multi-pass if available") : abr ? L("ABR · Single pass") : L("CQ · Single pass")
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

    private func originalSize(_ group:[URL]) -> Int {
        let sizes = group.compactMap { clips[$0]?.sourceStamp?.size }
        return sizes.count == group.count ? sizes.reduce(0,+) : 0
    }

    private func estimate(_ group:[URL], plan:VideoPlan, compact:Bool) -> some View {
        let total = originalSize(group)
        return WorkshopEstimate(original:total,estimated:plan.estimate(settings(group).wrappedValue.rate(plan)),
                                compact:compact)
    }

    private func field<Content:View>(_ title:String, large:Bool, @ViewBuilder content:()->Content) -> some View {
        let layout = large ? AnyLayout(VStackLayout(alignment:.leading,spacing:5)) : AnyLayout(HStackLayout(spacing:7))
        return layout {
            Text(title).font(.callout).foregroundStyle(.secondary).fixedSize()
            content().frame(minWidth:0,maxWidth:.infinity)
        }.frame(minWidth:0,maxWidth:.infinity)
    }

    private func parameters(_ group:[URL], _ plan:VideoPlan, large:Bool) -> some View {
        let config = settings(group)
        let fps = Double(group.first.flatMap { clips[$0]?.fps } ?? 0)
        var limits:[(Int,String,Bool)] = [(0,L("Original FPS"),true)]
        for n in [24,25,30,50,60] { limits.append((n,"\(n) FPS",Double(n) < fps)) }
        let presets:[(Int,String,Bool)] = CompressionQuality.allCases.map { ($0.rawValue,$0.title,true) }
        let preset = Binding<Int>(get:{ config.wrappedValue.preset },set:{ value in
            config.wrappedValue.preset = value
            config.wrappedValue.cq = nil
            if abr { config.wrappedValue.text = nil }
        })
        let rateControl = field(abr ? L("Target") : "CQ",large:large) {
            HStack(spacing:6) {
                if abr {
                    TextField("",text:Binding(get:{ config.wrappedValue.text ?? String(format:"%.3g",plan.suggested) },set:{ config.wrappedValue.text=$0 }))
                        .textFieldStyle(.roundedBorder).accessibilityLabel(L("Target"))
                    Text("Mbps").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(String(format:"%.2f",config.wrappedValue.value)).monospacedDigit()
                    Slider(value:Binding(get:{ config.wrappedValue.value },set:{ config.wrappedValue.cq=($0*100).rounded()/100 }),in:0...1)
                        .accessibilityLabel(L("Fixed quality"))
                }
                Button {
                    if abr { config.wrappedValue.text=nil } else { config.wrappedValue.cq=nil }
                } label:{ Image(systemName:"arrow.counterclockwise") }
                .buttonStyle(.borderless).help(L("Suggested"))
            }
        }
        return VStack(spacing:0) {
            VStack(spacing:6) {
                HStack(spacing:large ? 22 : 15) {
                    field(L("FPS limit"),large:large) {
                        WorkshopPicker(title:L("FPS limit"),selection:config.cap,choices:limits)
                    }.frame(width:merged ? 204 : nil)
                    field(L("Quality preset"),large:large) {
                        WorkshopPicker(title:L("Quality preset"),selection:preset,choices:presets)
                    }.frame(width:merged ? 204 : nil)
                    if abr || !large { rateControl }
                }.lineLimit(1).controlSize(large ? .regular : .small)
                .frame(height:large ? 46 : 22)
                if abr && plan.estimate(config.wrappedValue.rate(plan)) == nil {
                    Text(L("Enter a positive rate below the source video rate. Re-encoding may increase size and reduce quality."))
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            .padding(.horizontal,14).padding(.vertical,large ? 13 : 8)
            .background(merged ? Color.clear : Color.blue.opacity(0.035))
            if large {
                if abr { estimate(group,plan:plan,compact:false) }
                else {
                    rateControl.padding(.horizontal,16).frame(height:68)
                        .background(Color.blue.opacity(0.09))
                }
            }
        }
    }

    @ViewBuilder private func mergedSettings() -> some View {
        switch Result(catching:{ try plan(urls) }) {
        case .failure(let error):
            Text(error.localizedDescription).foregroundStyle(.orange)
        case .success(let p):
            let total = originalSize(urls)
            VStack(spacing:0) {
                HStack(spacing:8) {
                    Image(systemName:"clock")
                    Text(MediaTime.label(p.seconds) ?? "—")
                    Text("·")
                    Text(String(format:"%.2f Mbps   ·   %.2f FPS",p.sourceMbps,p.fps))
                    Text("·")
                    Text(p.audioBps > 0 ? LF("Audio %.0f kbps",p.audioBps/1000) : L("No audio"))
                    Spacer(minLength:4)
                    if total > 0 {
                        Text(L("Original size") + " " + bytes(total))
                        if abr, let n = p.estimate(settings(urls).wrappedValue.rate(p)),
                           let percent = WorkshopEstimate.savings(original:total,estimated:n) {
                            Image(systemName:"arrow.right")
                            Text(bytes(n))
                            Text(LF(percent < 0 ? "Est. increase %.1f%%" : "Est. savings %.1f%%",abs(percent)))
                                .fontWeight(.semibold).foregroundStyle(percent < 0 ? Color.orange : Color.blue)
                                .help(L("Estimated from duration and audio + video rates. Invalid items are skipped."))
                        }
                    }
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                .frame(height:32).padding(.horizontal,14)
                Divider().padding(.horizontal,14)
                parameters(urls,p,large:false).padding(.vertical,3)
            }
            .background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(.quaternary))
        }
    }

    private func clipRow(_ url:URL, locked:Bool, compactHeight:Bool) -> some View {
        let single = !merged && urls.count == 1
        let pair = !merged && urls.count == 2
        let width:CGFloat = single ? (compactHeight ? 224 : 288) : pair ? 108 : 78
        let clip = clips[url]
        let current = merged ? nil : Result(catching:{ try plan([url]) })
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:single ? 18 : 10) {
                if !queue.active && urls.count > 1 { Image(systemName:"line.3.horizontal").foregroundStyle(.tertiary) }
                Group {
                    if let item = items[url] { Thumbnail(item:item) }
                    else { Image(systemName:"film").foregroundStyle(.white) }
                }
                .frame(width:width,height:width*9/16).background(.black)
                .overlay(alignment:.bottomTrailing) {
                    if let clip, let duration = MediaTime.label(clip.duration.seconds) {
                        Text(duration).font(.caption2.monospacedDigit()).padding(.horizontal,4).padding(.vertical,2)
                            .foregroundStyle(.white).background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:4)).padding(4)
                    }
                }.clipShape(RoundedRectangle(cornerRadius:single ? 10 : 6))
                VStack(alignment:.leading,spacing:single ? 12 : 3) {
                    Text(verbatim:url.lastPathComponent).font(single ? .title3.bold() : .headline)
                        .lineLimit(1).truncationMode(.middle).help(url.lastPathComponent)
                    if let clip {
                        let resolution = "\(Int(clip.size.width)) × \(Int(clip.size.height))"
                        let fps = String(format:"%.2f fps",clip.fps)
                        let rate = clip.videoRate > 0 ? String(format:"%.2f Mbps",clip.videoRate/1e6) : "—"
                        let format = single ? clip.videoCodec.map(Clip.codec) ?? "" : rate
                        let size = merged || !abr ? clip.sourceStamp.map { bytes($0.size) } : nil
                        Text(([resolution,fps,clip.hdr ? "HDR":"SDR",format] + [size].compactMap { $0 }).joined(separator:"  ·  "))
                            .font(single ? .callout : .caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        if single, case .success(let p) = current {
                            HStack(spacing:22) {
                                metric(L("Video bitrate"),rate)
                                metric(L("Audio bitrate"),clip.audioRate > 0 ? String(format:"%.0f kbps",clip.audioRate/1000) : "—")
                                metric(L("Output FPS"),String(format:"%.2f fps",p.fps))
                            }.padding(.top,4)
                        }
                    }
                }
                .frame(minWidth:0,maxWidth:.infinity,alignment:.leading).clipped()
                if abr, !single, case .success(let p) = current {
                    estimate([url],plan:p,compact:true).frame(width:compactHeight ? 268 : 288).layoutPriority(1)
                }
                Button { remove(url) } label:{ Image(systemName:"xmark.circle.fill").font(.title3) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).disabled(locked)
                    .help(L("Remove from queue")).fixedSize()
            }.padding(.horizontal,14).padding(.vertical,single ? 17 : 7)
            if let clip, clip.saveOnly {
                Text(clip.protectionNotice).font(.caption).foregroundStyle(.orange).padding(.horizontal,14).padding(.bottom,4)
            }
            if let current {
                switch current {
                case .failure(let error):
                    Text(error.localizedDescription).font(.caption).foregroundStyle(.orange).padding(8)
                case .success(let p):
                    parameters([url],p,large:single).disabled(locked)
                }
            }
        }
        .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:12))
        .clipShape(RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).stroke(Color.blue.opacity(0.14)))
    }

    private func metric(_ label:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).fontWeight(.medium)
        }.lineLimit(1)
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
                        Text(pending.first?.first?.lastPathComponent ?? "").lineLimit(1).truncationMode(.middle)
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
                mergedSettings()
            }
            GeometryReader { area in
                let tight = area.size.width < 790 || area.size.height < 440
                VStack(spacing:8) {
                    if !urls.isEmpty {
                        List {
                            ForEach(urls,id:\.self) { url in
                                clipRow(url,locked:lockedURLs.contains(url),compactHeight:tight)
                                    .listRowInsets(EdgeInsets(top:4,leading:1,bottom:4,trailing:1))
                                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                            }.onMove(perform:queue.active ? nil : { model.urls.move(fromOffsets:$0,toOffset:$1) })
                        }
                        .listStyle(.plain).scrollContentBackground(.hidden)
                        .contentMargins(.vertical,0,for:.scrollContent)
                    }
                    VStack(spacing:10) {
                        if urls.isEmpty {
                            Image(systemName:"tray.and.arrow.down").font(.system(size:38,weight:.light)).foregroundStyle(.tint)
                        }
                        Label(L("Drop videos here"),systemImage:"plus").font(urls.isEmpty ? .title3.bold() : .callout)
                            .foregroundStyle(.blue)
                        if urls.isEmpty { Text(L("Add files from Finder or Phinder.")).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth:.infinity,maxHeight:urls.isEmpty ? .infinity : nil)
                    .frame(height:urls.isEmpty ? nil : !merged && urls.count == 1 && !queue.active ? (tight ? 65 : 104) : 40)
                    .background(Color.blue.opacity(0.025),in:RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.blue.opacity(targeted ? 0.9 : 0.32),style:StrokeStyle(lineWidth:1,dash:[4,3])))
                    .contentShape(Rectangle()).onTapGesture { queue.choose() }
                    .accessibilityAddTraits(.isButton).accessibilityAction { queue.choose() }
                }
            }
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
                        Button(cleanupTitle,role:.destructive){save(r,trashOriginals:true)}
                            .disabled(!r.canTrashMergedSources || w.busy)
                            .help(L("Save beside the first video, then move the originals to the Trash after verification."))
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
        let destination:URL?
        if trashOriginals {
            guard r.canTrashMergedSources, !w.busy else { return }
            destination = nil
        } else {
            let dialog = NSSavePanel()
            dialog.nameFieldStringValue = r.suggestedFilename
            dialog.directoryURL = r.sources[0].deletingLastPathComponent()
            dialog.allowedContentTypes = r.output.pathExtension == "mov" ? [.quickTimeMovie]:[.mpeg4Movie]
            guard dialog.runModal() == .OK, let dest = dialog.url else { return }
            destination = dest
        }
        guard !Workshop.shared.saving else { return }
        Workshop.shared.saving = true
        message = ""
        Task {
            do {
                let result = try await Task.detached(priority:.userInitiated) {
                    if let destination { return try r.save(to:destination) }
                    return try r.saveMerged()
                }.value
                Workspace.notifyChanges(in:[result.url.deletingLastPathComponent(),r.output.deletingLastPathComponent()])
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
                        message = failure + "\n" + L("Saved to ") + result.url.path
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
