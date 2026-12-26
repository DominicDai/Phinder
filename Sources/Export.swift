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
                Text("视频工作台").font(.title2.bold())
                Spacer()
                Text("HEVC  ·  保留分辨率").foregroundStyle(.secondary)
            }
            if let result {
                comparison(result)
            } else if job != nil {
                Text(pending.first?.first?.lastPathComponent ?? "")
                ProgressView(value:progress)
                Text("正在编码 · 剩余 \(pending.count) 项")
                Button("取消任务"){ job?.cancel() }
            } else {
                Picker("处理方式",selection:$merged) {
                    Text("逐段压缩").tag(false)
                    Text("合并并压缩").tag(true)
                }.pickerStyle(.segmented)
                Picker("画质",selection:$quality){
                    ForEach(CompressionQuality.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }.pickerStyle(.segmented)
                List {
                    ForEach(urls,id:\.self) { url in
                        Label(url.lastPathComponent,systemImage:"film")
                    }.onMove{urls.move(fromOffsets:$0,toOffset:$1)}
                }.frame(height:200)
                Text("拖动调整顺序。每个输出需预览确认。HDR 仅允许另存，动态元数据可能变化。").foregroundStyle(.secondary)
                HStack {
                    Button("关闭"){dismiss()}
                    Spacer()
                    Button("开始处理") {pending = merged ? [urls] : urls.map{[$0]}; start()}
                        .disabled(urls.isEmpty || (merged && urls.count<2)).buttonStyle(.borderedProminent)
                }
            }
            if !message.isEmpty {Text(message).foregroundStyle(.orange).textSelection(.enabled)}
        }.padding(24).frame(width:800).interactiveDismissDisabled()
        .confirmationDialog("确认将以下原片移入废纸篓？",isPresented:$confirm) {
            Button("移入废纸篓",role:.destructive) {
                guard let result, result.unchanged() else {message="原片发生变化，已保留";return}
                w.perform(.trash,result.sources)
                end()
            }
            Button("保留原片",role:.cancel){end()}
        } message:{Text(urls.map(\.lastPathComponent).joined(separator:"\n"))}
    }
    func comparison(_ r:Render)->some View {
        VStack(alignment:.leading) {
            HStack {
                if !merged {VideoPlayer(player:original)}
                VideoPlayer(player:output)
            }.frame(height:260)
            HStack {
                Button("同步播放"){original.play();output.play()}
                Button("暂停"){original.pause();output.pause()}
                Slider(value:$position,in:0...1,onEditingChanged:{editing in
                    if !editing, let duration = output.currentItem?.duration, duration.isNumeric {
                        let t = CMTimeMultiplyByFloat64(duration,multiplier:position)
                        original.seek(to:t);output.seek(to:t)
                    }
                })
            }
            Text("\(Int(r.size.width)) × \(Int(r.size.height)) · \(r.hdr ? "HDR":"SDR") · 原始 \(bytes(r.originalBytes)) → 输出 \(bytes(r.bytes))")
            Text(r.bytes>=r.originalBytes ? "输出未变小，建议保留原片" : "预计节省 \(bytes(r.originalBytes-r.bytes))（\(100-r.bytes*100/max(1,r.originalBytes))%）")
            HStack {
                if clean {
                    Button("保留原片"){end()}
                    Button("选择清理原片…"){confirm=true}.disabled(r.hdr)
                } else {
                    Button("放弃本项"){next()}
                    Spacer()
                    Button("另存为…"){save(r)}
                    if !merged {
                        Button("确认替换原件"){replace(r)}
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
                message=Task.isCancelled ? "已取消，原件未改动" : error.localizedDescription
                urls=pending.flatMap{$0}
            }
            job=nil
        }
    }
    func save(_ r:Render){
        let dialog=NSSavePanel()
        dialog.nameFieldStringValue = (merged ? "合并" : r.sources[0].deletingPathExtension().lastPathComponent+"-HEVC")+"."+r.output.pathExtension
        dialog.directoryURL=r.sources[0].deletingLastPathComponent()
        dialog.allowedContentTypes = r.output.pathExtension=="mov" ? [.quickTimeMovie]:[.mpeg4Movie]
        guard dialog.runModal() == .OK, let dest=dialog.url else{return}
        do {
            try Files.fm.copyItem(at:r.output,to:dest)
            NotificationCenter.default.post(name:.changedFiles,object:nil)
            if merged {clean=true;message="已另存至 "+dest.path}else{next()}
        } catch {message=error.localizedDescription}
    }
    func replace(_ r:Render){
        let src=r.sources[0]
        do {
            guard r.unchanged(), let date=r.originalDate,try src.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate == date,
                  try Render.bytes(src)==r.originalBytes else {throw Problem("源文件发生变化，请另存")}
            let backup=try Files.trash(src)
            do { try Files.move(r.output,to:src) }
            catch {
                do { try Files.move(backup,to:src) }
                catch {message="替换失败，原件仍在 "+backup.path;return}
                throw error
            }
            NotificationCenter.default.post(name:.changedFiles,object:nil)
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
