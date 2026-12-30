import AVFoundation
import AVKit
import SwiftUI

@main struct VideoChecks {
    @MainActor static func checkWorkshop(_ result:Render) async throws {
        let queue = Workshop.shared
        let source = result.sources[0]
        queue.open()
        let window = queue.window!
        precondition(window.styleMask.contains(.resizable) && window.sheetParent == nil && queue.urls.isEmpty)
        queue.open()
        precondition(queue.window === window)
        precondition(queue.add([source,source,source.deletingPathExtension().appendingPathExtension("txt")]))
        precondition(queue.urls.count == 1)
        window.setContentSize(CGSize(width:780,height:560))
        try await Task.sleep(for:.milliseconds(300))
        window.contentView?.layoutSubtreeIfNeeded()
        let folder = source.deletingLastPathComponent()
        let extra = [String(repeating:"超长视频文件名",count:9)+"_001.mov",
                     String(repeating:"very-long-video-name-",count:9)+"_002.mov","short.mov"]
            .map { folder.appendingPathComponent($0) }
        for url in extra { try Files.fm.copyItem(at:source,to:url) }
        precondition(queue.add(extra))
        for size in [CGSize(width:880,height:650),CGSize(width:780,height:560)] {
            window.setContentSize(size)
            try await Task.sleep(for:.milliseconds(400))
            window.contentView?.layoutSubtreeIfNeeded()
            precondition(window.contentView?.bounds.size == size && queue.urls.count == 4)
        }
        queue.urls = [source]
        precondition(WorkshopEstimate.savings(original:128000000,estimated:61440000) == 52)
        precondition(WorkshopEstimate.savings(original:100,estimated:125) == -25)
        precondition(WorkshopEstimate.savings(original:0,estimated:100) == nil)
        print("PASS long workshop filenames, minimum window and savings estimates")
        queue.active = true
        queue.present(result) {}
        let preview = queue.preview!
        precondition(preview !== window && preview.sheetParent == nil && preview.styleMask.contains(.resizable))
        preview.setContentSize(CGSize(width:810,height:470))
        preview.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for:.milliseconds(200))
        preview.performClose(nil)
        precondition(!preview.isVisible && result.ownsOutput)
        preview.makeKeyAndOrderFront(nil)
        precondition(preview.isVisible)
        queue.finishPreview()
        queue.active = false
        window.performClose(nil)
        precondition(queue.window == nil && queue.urls.isEmpty && Files.fm.fileExists(atPath:source.path))
        print("PASS independent workshop and preview, queue filtering, resize, hide and reopen")
    }

    @MainActor static func checkComparison(_ source:URL, _ output:URL) async throws {
        _ = NSApplication.shared
        let players = [AVPlayer(url:source), AVPlayer(url:output)]
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:720,height:240),styleMask:[.titled],backing:.buffered,defer:false)
        let host = NSHostingView(rootView:PairedPreview(original:players[0],output:players[1],height:200).frame(width:720,height:240))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func views(_ node:NSView) -> [AVPlayerView] {
            if let view = node as? AVPlayerView { return [view] }
            return node.subviews.flatMap { views($0) }
        }
        for _ in 0..<150 {
            if views(host).count == 2 && players.allSatisfy({ $0.currentItem?.status == .readyToPlay }) { break }
            try await Task.sleep(for:.milliseconds(30))
        }
        precondition(views(host).count == 2 && players.allSatisfy({ $0.currentItem?.status == .readyToPlay }))
        precondition(views(host).allSatisfy { $0.controlsStyle == .none })
        PairedPreview.play(players[0],players[1],at:.zero)
        try await Task.sleep(for:.milliseconds(450))
        let times = players.map { $0.currentTime().seconds }
        print("Paired playback",times)
        precondition(times.min()! > 0 && abs(times[0]-times[1]) < 0.1 && players[0].isMuted)
        players.forEach { $0.pause() }
        players.forEach { $0.replaceCurrentItem(with:nil) }
        window.contentView = nil
        print("PASS dual AVPlayerView comparison after encoding")
    }

    static func checkReplacement(_ root:URL) throws {
        let dir = root.appendingPathComponent("replacement",isDirectory:true)
        try Files.fm.createDirectory(at:dir,withIntermediateDirectories:false)
        let source = dir.appendingPathComponent("雪山.MOV")
        let output = dir.appendingPathComponent("test.phinder_pending.mov")
        try Data([1,2,3]).write(to:source)
        try Data([4]).write(to:output)
        let result = Render(sources:[source],output:output,hdr:false,
                            outputStamp:try FileStamp(output),inputs:[try FileStamp(source)],size:.zero)
        var recovery:URL?
        do {
            try result.replaceOriginal { staged in
                recovery = staged
                let current = try FileStamp(source), backup = try FileStamp(staged)
                precondition(current == result.outputStamp && backup == result.inputs[0])
                throw Problem("simulated trash failure")
            }
            fatalError("expected rollback")
        } catch { precondition(error.localizedDescription == "simulated trash failure") }
        precondition(result.unchanged() && result.ownsOutput)
        precondition(!Files.fm.fileExists(atPath:recovery!.deletingLastPathComponent().path))

        do {
            try result.replaceOriginal { staged in
                recovery = staged
                try Data([9]).write(to:source,options:.atomic)
                throw Problem("changed during trash")
            }
            fatalError("unsafe rollback")
        } catch { precondition(error.localizedDescription.contains(recovery!.path)) }
        let preserved = try Data(contentsOf:recovery!), other = try Data(contentsOf:source)
        precondition(preserved == Data([1,2,3]) && other == Data([9]))
        let testSource = dir.appendingPathComponent("success-\(UUID().uuidString).mov")
        try Data([1,2,3]).write(to:testSource)
        try Data([4]).write(to:output)
        let success = Render(sources:[testSource],output:output,hdr:false,
                             outputStamp:try FileStamp(output),inputs:[try FileStamp(testSource)],size:.zero)
        var trashed:URL?
        try success.replaceOriginal { staged in
            let url = try Files.trash(staged)
            trashed = url
            return url
        }
        let restored = dir.appendingPathComponent("retrieved.mov")
        try Files.move(trashed!,to:restored)
        let before = try Data(contentsOf:restored), after = try Data(contentsOf:testSource)
        precondition(before == Data([1,2,3]) && after == Data([4]) && !success.ownsOutput)
        print("PASS atomic replacement, Trash recovery, rollback and conflict protection")
    }

    @MainActor static func checkMergedCleanup(_ root:URL) async throws {
        let w = Workspace()
        let sources = ["first.01.MOV","b.mov","c.mov","a.mov"].map { root.appendingPathComponent($0) }
        for (i,url) in sources.enumerated() { try Data([UInt8(i)]).write(to:url) }
        let output = root.appendingPathComponent("merge.phinder_pending.mov")
        try Data([42]).write(to:output)
        let render = Render(sources:sources,output:output,hdr:false,outputStamp:try FileStamp(output),
                            inputs:try sources.map(FileStamp.init),size:.zero)
        let occupied = root.appendingPathComponent("first.01_合并.MOV")
        precondition(render.suggestedFilename == occupied.lastPathComponent)
        try Data([99]).write(to:occupied)
        let saved = try render.saveMerged()
        let retained = try Data(contentsOf:occupied)
        precondition(retained == Data([99]) && saved.url.lastPathComponent == "first.01_合并_01.MOV")
        precondition(render.unchanged() && saved.unchanged && render.canTrashMergedSources)
        var restricted = render
        restricted.saveOnly = true
        precondition(!restricted.canTrashMergedSources)
        var status:String?
        restricted.trashAfterSaving(saved,in:w){ status = $0 }
        precondition(status?.isEmpty == false && render.unchanged())
        render.trashAfterSaving(saved,in:w){ status = $0 }
        while w.busy { try await Task.sleep(for:.milliseconds(5)) }
        precondition(status == "" && saved.unchanged && sources.allSatisfy { !Files.fm.fileExists(atPath:$0.path) })
        w.undo()
        while w.busy { try await Task.sleep(for:.milliseconds(5)) }
        precondition(saved.unchanged && render.unchanged())
        try Data([0,1]).write(to:saved.url)
        render.trashAfterSaving(saved,in:w){ status = $0 }
        precondition(status?.isEmpty == false && render.unchanged())
        print("PASS merge save, four originals to Trash, grouped undo and changed output protection")
    }

    static func main() async throws {
        let root = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Files.fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? Files.fm.removeItem(at:root) }
        try checkReplacement(root)
        try await checkMergedCleanup(root)
        for (ext,expected) in [("MP4","mp4"),("mov","mov"),("m4v","mov"),("avi","mov")] {
            precondition(Encoder.outputExtension(for:root.appendingPathComponent("sample."+ext)) == expected)
        }
        let url = root.appendingPathComponent("test.mov")
        let writer = try AVAssetWriter(outputURL:url,fileType:.mov)
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:640,AVVideoHeightKey:360])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:nil)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Problem("writer") }
        writer.startSession(atSourceTime:.zero)
        for frame in 0..<30 {
            var pixel:CVPixelBuffer?
            CVPixelBufferCreate(nil,640,360,kCVPixelFormatType_32BGRA,nil,&pixel)
            let buf = pixel!
            CVPixelBufferLockBaseAddress(buf,[])
            memset(CVPixelBufferGetBaseAddress(buf),Int32(frame*7),CVPixelBufferGetDataSize(buf))
            CVPixelBufferUnlockBaseAddress(buf,[])
            while !input.isReadyForMoreMediaData {
                if let error=writer.error {throw error}
                try await Task.sleep(for:.milliseconds(5))
            }
            guard adaptor.append(buf,withPresentationTime:CMTime(value:Int64(frame),timescale:30)) else {throw writer.error ?? Problem("append")}
        }
        input.markAsFinished()
        await writer.finishWriting()
        let original = try Data(contentsOf:url)
        guard let item = try Item.scan(root).first(where: { $0.name == url.lastPathComponent }) else { throw Problem("Missing test video") }
        let details = await MediaDetails.read(item)
        precondition(details?.resolution == "640 × 360" && details?.frameRate == "30 FPS")
        precondition(details?.duration.map { MediaTime.label($0) == "00:01" } == true)
        precondition(MediaTime.label(3599.99) == "59:59" && MediaTime.label(3600) == "1:00:00")
        precondition(MediaTime.label(65,hours:true) == "0:01:05" && MediaTime.label(.nan) == nil)
        let rate = MediaDetails(pixels:.zero, fps:59.94).frameRate
        precondition(rate == "59.94 FPS" || rate == "59,94 FPS")
        print("PASS video status resolution and fractional FPS")
        let sampler = try await VideoSampler(url:url)
        let start = try await sampler.sample(at:0)
        let middle = try await sampler.sample(at:0.5)
        let end = try await sampler.sample(at:1)
        precondition(start.actualTime < middle.actualTime && middle.actualTime < end.actualTime)
        precondition(end.image.width <= 384 && end.image.height <= 288)
        print("PASS hover preview frame order and size")
        #if arch(x86_64)
        let fallback = true
        #else
        let fallback = false
        #endif
        let sourceClip = try await Clip(url)
        let fields = await sourceClip.infoFields().map { $0.1 }
        precondition(fields.contains("H.264 (AVC)") && fields.contains("00:01") && !sourceClip.saveOnly)
        do {
            _ = try await Encoder.run([url],quality:1,expected:[]){ _ in }
            preconditionFailure("changed source accepted")
        } catch { precondition(error.localizedDescription == L("Source changed. Remove it and add it again.")) }
        print("PASS codec, duration and source recheck")
        let plan = try VideoPlan([sourceClip],quality:1,cap:24)
        let target = plan.sourceMbps / 2
        precondition(plan.fps == 24 && plan.suggested == 2.5 && plan.audioBps == 0)
        precondition(plan.estimate(plan.sourceMbps) == nil && plan.estimate(.nan) == nil)
        precondition(plan.estimate(target) == Int(target * 1e6 * plan.seconds / 8))
        do {
            _ = try await Encoder.run([url],quality:1,mbps:plan.sourceMbps){_ in}
            fatalError("source rate accepted")
        } catch is Problem {}
        for q in 0...2 {
            precondition(!EncodingPasses.wantsMultiple(abr:false, quality:q))
            precondition(EncodingPasses.wantsMultiple(abr:true, quality:q) == (q != 0))
        }
        let duration = CMTime(value:16536,timescale:600)
        let rounded = CMTimeRange(start:.zero,duration:CMTime(value:16540,timescale:600))
        let ranges = Encoder.readingRanges([NSValue(timeRange:rounded)],duration:duration)
        precondition(ranges.count == 1 && ranges[0].timeRangeValue.end == duration)
        let partial = CMTimeRange(start:CMTime(value:12,timescale:1),duration:CMTime(value:2,timescale:1))
        precondition(Encoder.readingRanges([NSValue(timeRange:partial)],duration:duration).first?.timeRangeValue == partial)
        print("PASS multipass range clipping and partial rereads")
        func failure(_ code:Int, domain:String = NSOSStatusErrorDomain) -> NSError {
            NSError(domain:AVFoundationErrorDomain,code:AVError.unknown.rawValue,userInfo:[
                NSUnderlyingErrorKey:NSError(domain:domain,code:code)
            ])
        }
        precondition(Encoder.retrySinglePass(failure(-12135)))
        precondition(!Encoder.retrySinglePass(failure(-12134)))
        precondition(!Encoder.retrySinglePass(failure(-12135,domain:NSCocoaErrorDomain)))
        precondition(!Encoder.retrySinglePass(CancellationError()))
        let abr = try await Encoder.run([url],quality:1,cap:24,mbps:target,allowSoftware:fallback){_ in}
        defer { try? Files.fm.removeItem(at:abr.output) }
        print("ABR result",abr.passes)
        precondition(abr.passes != .single)
        let small = try await Encoder.run([url],quality:0,mbps:target,allowSoftware:fallback){_ in}
        defer { try? Files.fm.removeItem(at:small.output) }
        precondition(small.passes == .single)
        let baseline = try await Encoder.run([url],quality:1,cap:24,mbps:target,allowSoftware:fallback,allowMultiPass:false){_ in}
        defer { try? Files.fm.removeItem(at:baseline.output) }
        precondition(baseline.passes == .fallback)
        let filesBefore = try Set(Files.fm.contentsOfDirectory(atPath:root.path))
        do {
            _ = try await Task {
                try await Encoder.run([url],quality:2,mbps:target,allowSoftware:fallback) { progress in
                    if progress > 0 { withUnsafeCurrentTask { $0?.cancel() } }
                }
            }.value
            fatalError("Cancelled ABR export completed")
        } catch is CancellationError {}
        let filesAfter = try Set(Files.fm.contentsOfDirectory(atPath:root.path))
        precondition(filesBefore == filesAfter, "Added \(filesAfter.subtracting(filesBefore)), missing \(filesBefore.subtracting(filesAfter))")
        print("PASS ABR compact, forced single-pass fallback and cancellation cleanup")
        let reduced = try await Clip(abr.output)
        precondition(abs(reduced.fps-24)<0.1 && reduced.size == sourceClip.size && reduced.audio == nil)
        print("PASS ABR size estimate, rate guard and 24 FPS")
        let custom = try await Encoder.run([url],quality:1,cap:25,cq:0.64,allowSoftware:fallback){_ in}
        defer { try? Files.fm.removeItem(at:custom.output) }
        precondition(custom.output.lastPathComponent.hasSuffix(".phinder_pending.mov"))
        precondition(custom.passes == .single)
        let cqClip = try await Clip(custom.output)
        precondition(abs(cqClip.fps-25)<0.1)
        try await checkComparison(url,custom.output)
        try await checkWorkshop(custom)
        let listed = try Item.scan(root)
        precondition(listed.contains { $0.name == custom.output.lastPathComponent && $0.video && custom.outputStamp.sameFile($0.url) })
        let alternate = root.appendingPathComponent("alternate.mov")
        try Files.fm.copyItem(at:url,to:alternate)
        let before = try FileStamp(alternate)
        let modified = try alternate.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate!
        try Files.fm.moveItem(at:alternate,to:root.appendingPathComponent("preserved.mov"))
        try original.write(to:alternate)
        try Files.fm.setAttributes([.modificationDate:modified],ofItemAtPath:alternate.path)
        precondition(!before.sameFile(alternate))
        print("PASS active pending video visibility and same-name source replacement detection")
        for bitrate in [128000,320000] {
            let sound = root.appendingPathComponent("tone-\(bitrate).m4a")
            do {
                let file = try AVAudioFile(forWriting:sound,settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:48000,AVNumberOfChannelsKey:2,AVEncoderBitRateKey:bitrate])
                let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:48000)!
                buffer.frameLength = 48000
                for channel in 0..<2 {
                    for i in 0..<48000 { buffer.floatChannelData![channel][i] = Float.random(in:-0.1...0.1) }
                }
                try file.write(from:buffer)
            }
            let mix = AVMutableComposition()
            let audioAsset = AVURLAsset(url:sound)
            defer { withExtendedLifetime(audioAsset) {} }
            let soundTrack = try await audioAsset.loadTracks(withMediaType:.audio).first!
            for track in [sourceClip.track,soundTrack] {
                let dest = mix.addMutableTrack(withMediaType:track.mediaType,preferredTrackID:kCMPersistentTrackID_Invalid)!
                try dest.insertTimeRange(CMTimeRange(start:.zero,duration:sourceClip.duration),of:track,at:.zero)
            }
            let movie = root.appendingPathComponent("sound-\(bitrate).mov")
            let session = AVAssetExportSession(asset:mix,presetName:AVAssetExportPresetPassthrough)!
            try await session.export(to:movie,as:.mov)
            let before = try await Clip(movie)
            let audioFields = await before.infoFields()
            precondition(audioFields.contains { $0.1.contains("AAC") && $0.1.contains("kHz") })
            let second = mix.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid)!
            try second.insertTimeRange(CMTimeRange(start:.zero,duration:sourceClip.duration),of:soundTrack,at:.zero)
            let dual = root.appendingPathComponent("dual-\(bitrate).mov")
            try await AVAssetExportSession(asset:mix,presetName:AVAssetExportPresetPassthrough)!.export(to:dual,as:.mov)
            let doubleAudio = try await Clip(dual)
            precondition(doubleAudio.audioTracks.count == 2 && doubleAudio.saveOnly)
            print("PASS dual audio protection and AAC metadata")
            let abrAudio = try await Encoder.run([movie],quality:2,mbps:target,allowSoftware:fallback){_ in}
            defer { try? Files.fm.removeItem(at:abrAudio.output) }
            let audioCheck = try await Clip(abrAudio.output)
            precondition(abs(audioCheck.audioRate - min(before.audioRate,256000)) < 20000)
            let encoded = try await Encoder.run([movie],quality:1,allowSoftware:fallback){_ in}
            defer { try? Files.fm.removeItem(at:encoded.output) }
            let after = try await Clip(encoded.output)
            NSLog("Audio bps %f %f",before.audioRate,after.audioRate)
            precondition(after.audioRate > 0 && abs(after.audioRate - min(before.audioRate,256000)) < 20000)
        }
        let first = root.appendingPathComponent("雪山.晨曦.01.mov")
        try Files.fm.copyItem(at:url,to:first)
        for q in 0...3 {
            let result = try await Encoder.run(q==3 ? [first,url]:[url],quality:q%3,allowSoftware:fallback){_ in}
            defer {try? Files.fm.removeItem(at:result.output)}
            precondition(result.suggestedFilename == (q == 3 ? "雪山.晨曦.01_合并.mov" : "test-HEVC.mov"))
            precondition(result.ownsOutput)
            precondition(result.output.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path)
            precondition(result.output.lastPathComponent.hasSuffix(".phinder_pending.mov"))
            let clip = try await Clip(result.output)
            precondition(clip.size.width == 640 && clip.size.height == 360 && abs(clip.duration.seconds - (q==3 ? 2:1)) < 0.12)
            let format = try await clip.track.load(.formatDescriptions).first
            precondition(format?.mediaSubType == .hevc)
            let source = try Data(contentsOf:url)
            precondition(source == original)
            if q == 0 {
                let dest = root.appendingPathComponent("saved.mov")
                let saved = try result.save(to:dest)
                precondition(saved.unchanged && !result.ownsOutput)
                try Files.fm.removeItem(at:dest)
                precondition(!saved.unchanged)
            }
            if q == 3 {
                precondition(result.unchanged())
                let folder = root.appendingPathComponent("exports",isDirectory:true)
                try Files.fm.createDirectory(at:folder,withIntermediateDirectories:false)
                let dest = folder.appendingPathComponent(result.suggestedFilename)
                try Data([42]).write(to:dest)
                do { _ = try result.save(to:dest); fatalError("overwrote destination") } catch {}
                let existing = try Data(contentsOf:dest)
                precondition(existing == Data([42]) && result.ownsOutput)
                try Files.fm.removeItem(at:dest)
                let saved = try result.save(to:dest)
                let contents = try Files.fm.contentsOfDirectory(atPath:folder.path)
                precondition(contents == [dest.lastPathComponent] && saved.unchanged && result.ownsOutput)
                precondition(Files.fm.contentsEqual(atPath:dest.path,andPath:result.output.path))
                try Data([0]).write(to:dest)
                precondition(!saved.unchanged && result.unchanged())
                print("PASS video save, collision, retry and changed destination")
                let date = try first.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate!
                try Files.fm.moveItem(at:first,to:root.appendingPathComponent("old-first.mov"))
                try original.write(to:first)
                try Files.fm.setAttributes([.modificationDate:date],ofItemAtPath:first.path)
                precondition(!result.unchanged())
                try Files.fm.moveItem(at:result.output,to:root.appendingPathComponent("old-output.mov"))
                try Data([1]).write(to:result.output)
                precondition(!result.ownsOutput)
                let retry = folder.appendingPathComponent("retry.mov")
                do { _ = try result.save(to:retry); fatalError("saved changed output") } catch {}
                precondition(!Files.fm.fileExists(atPath:retry.path))
                print("PASS reject replaced merge input and output")
            }
            print("PASS",q,clip.size,clip.duration.seconds,result.bytes)
        }
    }
}
