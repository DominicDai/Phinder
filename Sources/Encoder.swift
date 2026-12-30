import AVFoundation
import VideoToolbox
import os

struct Clip {
    let url:URL
    let asset:AVURLAsset
    let track:AVAssetTrack
    let size:CGSize
    let transform:CGAffineTransform
    let duration:CMTime
    let fps:Float
    let transfer:String
    let hdr:Bool
    let videoCodec:FourCharCode?
    let audioTracks:[AVAssetTrack]
    let extraTracks:Bool
    let possibleVFR:Bool
    let sourceStamp:FileStamp?
    var saveOnly:Bool { extraTracks || possibleVFR }
    let audio:AVAssetTrack?
    let videoRate:Double
    let audioRate:Double
    let audioFormat:CMAudioFormatDescription?
    init(_ url:URL) async throws {
        sourceStamp = try? FileStamp(url)
        self.url = url
        let source = AVURLAsset(url:url)
        asset = source
        let tracks = try await source.load(.tracks)
        guard let video = tracks.first(where: { $0.mediaType == .video }) else { throw Problem(L("No video track found.")) }
        track = video
        audioTracks = tracks.filter { $0.mediaType == .audio }
        audio = audioTracks.first
        extraTracks = audioTracks.count > 1 || tracks.filter { $0.mediaType == .video }.count > 1 ||
            tracks.contains { [.subtitle,.text,.closedCaption].contains($0.mediaType) }
        videoRate = Double(try await video.load(.estimatedDataRate))
        audioRate = Double(try await audio?.load(.estimatedDataRate) ?? 0)
        audioFormat = try await audio?.load(.formatDescriptions).first
        duration = try await source.load(.duration)
        let nominal = try await video.load(.nominalFrameRate)
        fps = nominal
        let shortest = try? await video.load(.minFrameDuration).seconds
        possibleVFR = shortest.map { $0.isFinite && $0 > 0 && nominal > 0 && 1/$0 > Double(nominal)*1.02 } ?? false
        transform = try await video.load(.preferredTransform)
        let rect = CGRect(origin:.zero,size:try await video.load(.naturalSize)).applying(transform)
        size = rect.standardized.size
        let format = try await video.load(.formatDescriptions).first
        videoCodec = format?.mediaSubType.rawValue
        transfer = format.flatMap{ CMFormatDescriptionGetExtension($0,extensionKey:kCMFormatDescriptionExtension_TransferFunction) as? String } ?? ""
        hdr = transfer == AVVideoTransferFunction_ITU_R_2100_HLG || transfer == AVVideoTransferFunction_SMPTE_ST_2084_PQ
    }
}

struct SavedOutput {
    let url: URL
    let stamp: FileStamp
    var unchanged: Bool { (try? FileStamp(url)) == stamp }
}

enum EncodingPasses: Equatable {
    case single, fallback, retried, requested(Int)

    static func wantsMultiple(abr: Bool, quality: Int) -> Bool {
        abr && (1...2).contains(quality)
    }

    var label: String {
        switch self {
        case .single: return L("Single pass")
        case .retried: return L("ABR · Single pass after retry")
        case .fallback: return L("ABR · Multi-pass unavailable, used single pass")
        case .requested(let count): return count == 1 ? L("ABR · Single pass") : LF("ABR · %d passes", count)
        }
    }
}

struct Render {
    var passes: EncodingPasses = .single
    let sources:[URL]
    let output:URL
    var suggestedFilename:String {
        let first = sources[0]
        let stem = first.deletingPathExtension().lastPathComponent
        guard sources.count > 1 else { return stem + "-HEVC." + output.pathExtension }
        let ext = first.pathExtension.lowercased() == output.pathExtension.lowercased()
            ? first.pathExtension : output.pathExtension
        return stem + "_合并." + ext
    }

    func saveMerged() throws -> SavedOutput {
        guard sources.count > 1, unchanged() else { throw Problem(L("Original changed and was preserved.")) }
        let folder = sources[0].deletingLastPathComponent()
        let base = folder.appendingPathComponent(suggestedFilename)
        for index in 0...99999 {
            let candidate = index == 0 ? base : folder.appendingPathComponent(
                base.deletingPathExtension().lastPathComponent + String(format:"_%02d",index)
            ).appendingPathExtension(base.pathExtension)
            if !Files.fm.fileExists(atPath:candidate.path) { return try save(to:candidate) }
        }
        throw Problem(L("No available filename."))
    }
    let hdr:Bool
    let outputStamp:FileStamp
    let inputs:[FileStamp]
    var saveOnly = false
    var ownsOutput:Bool { (try? FileStamp(output)) == outputStamp }
    var originalBytes:Int { inputs.reduce(0){ $0 + $1.size } }
    var bytes:Int { outputStamp.size }
    let size:CGSize
    // Publish only a complete file. The final rename stays on the destination volume.
    func save(to destination: URL) throws -> SavedOutput {
        let invalid = Problem(L("Output verification failed. Originals were preserved."))
        guard ownsOutput else { throw invalid }
        let directory = destination.deletingLastPathComponent()
        let target = try Files.target(directory, destination.lastPathComponent)
        let saved: SavedOutput
        if directory.standardizedFileURL == output.deletingLastPathComponent().standardizedFileURL {
            try Files.renameExclusive(output, to:target)
            saved = SavedOutput(url:target, stamp:outputStamp)
        } else {
            let temp = directory.appendingPathComponent("Phinder-" + UUID().uuidString + ".phinder_pending." + output.pathExtension)
            try Files.fm.copyItem(at:output, to:temp)
            let copy = try FileStamp(temp)
            do {
                guard ownsOutput, copy.size == bytes else { throw invalid }
                try Files.renameExclusive(temp, to:target)
            } catch {
                if (try? FileStamp(temp)) == copy { try? Files.fm.removeItem(at:temp) }
                throw error
            }
            saved = SavedOutput(url:target, stamp:copy)
        }
        guard saved.unchanged else { throw invalid }
        return saved
    }

    // Keep the source path occupied even if the process exits at the swap.
    func replaceOriginal(trash: (URL) throws -> URL = Files.trash) throws {
        guard sources.count == 1, let source = sources.first, !hdr, !saveOnly, bytes < originalBytes,
              ["mov","mp4"].contains(source.pathExtension.lowercased()),
              source.pathExtension.lowercased() == output.pathExtension.lowercased(),
              source.deletingLastPathComponent().standardizedFileURL == output.deletingLastPathComponent().standardizedFileURL,
              ownsOutput, unchanged() else {
            throw Problem(L("Source changed. Save as a new file."))
        }
        let folder = source.deletingLastPathComponent()
            .appendingPathComponent("Phinder-Recovery-" + UUID().uuidString, isDirectory:true)
        let staged = folder.appendingPathComponent(source.lastPathComponent)
        let registration = ActiveRecoveryFolder(folder)
        try Files.fm.createDirectory(at:folder, withIntermediateDirectories:false)
        defer {
            // Never remove a nonempty recovery directory.
            _ = rmdir(folder.path)
            withExtendedLifetime(registration) {}
        }
        let recovery = Problem(LF("Replacement interrupted. Check the source, Trash and recovery path: %@", staged.path))
        func matches(_ url:URL, _ stamp:FileStamp) -> Bool { (try? FileStamp(url)) == stamp }
        func swap() throws {
            guard renamex_np(source.path, staged.path, UInt32(RENAME_SWAP)) == 0 else {
                let code = errno
                throw POSIXError(POSIXErrorCode(rawValue:code) ?? .EIO)
            }
        }

        func restorePreview() throws {
            guard matches(staged,outputStamp) else { throw recovery }
            do { try Files.renameExclusive(staged,to:output) } catch { throw recovery }
        }
        try Files.renameExclusive(output,to:staged)
        do {
            guard unchanged(), matches(staged,outputStamp) else {
                throw Problem(L("Source changed. Save as a new file."))
            }
            try swap()
        } catch {
            try restorePreview()
            throw error
        }

        let original = inputs[0]
        guard matches(source,outputStamp), matches(staged,original) else { throw recovery }
        do {
            _ = try trash(staged)
        } catch {
            // Roll back only while both entries are still ours.
            guard matches(source,outputStamp), matches(staged,original) else { throw recovery }
            do { try swap() } catch { throw recovery }
            try restorePreview()
            throw error
        }
    }

    func unchanged() -> Bool {
        inputs.count == sources.count && zip(sources,inputs).allSatisfy { (try? FileStamp($0.0)) == $0.1 }
    }
}

enum Encoder {
    static func outputExtension(for source:URL) -> String {
        source.pathExtension.lowercased() == "mp4" ? "mp4" : "mov"
    }

    static func readingRanges(_ requested:[NSValue],duration:CMTime) -> [NSValue] {
        // The writer rounds the last sample end up to a frame boundary.
        // The reader rejects even a fractional frame beyond the timeline.
        let available = CMTimeRange(start:.zero,duration:duration)
        return requested.compactMap { value -> NSValue? in
            let range = CMTimeRangeGetIntersection(value.timeRangeValue,otherRange:available)
            guard range.isValid, !range.isEmpty else { return nil }
            return NSValue(timeRange:range)
        }
    }

    static func retrySinglePass(_ error:Error) -> Bool {
        let outer = error as NSError
        guard outer.domain == AVFoundationErrorDomain, outer.code == AVError.unknown.rawValue,
              let cause = outer.userInfo[NSUnderlyingErrorKey] as? NSError else { return false }
        return cause.domain == NSOSStatusErrorDomain && cause.code == -12135
    }

    static func run(_ urls:[URL],quality:Int,cap:Int = 0,cq:Double? = nil,mbps:Double? = nil,allowSoftware:Bool = false,allowMultiPass:Bool = true,expected:[FileStamp]? = nil,stage:@escaping @Sendable (String)->Void = { _ in },progress:@escaping @Sendable (Double)->Void) async throws -> Render {
        try Task.checkCancellation()
        let originals = try expected ?? urls.map(FileStamp.init)
        var retryFrom: Int?
        do {
            return try await encode(urls,quality:quality,cap:cap,cq:cq,mbps:mbps,allowSoftware:allowSoftware,
                                    allowMultiPass:allowMultiPass,expected:originals,stage:stage,
                                    multiProgress:{ retryFrom = $0 },progress:progress)
        } catch {
            try Task.checkCancellation()
            guard let completed = retryFrom, retrySinglePass(error) else { throw error }
            // The failed writer has been torn down. Reopen only the same inputs
            // and preserve the requested rate, frame cap and hardware policy.
            let baseline = Double(completed)/100
            return try await encode(urls,quality:quality,cap:cap,cq:cq,mbps:mbps,allowSoftware:allowSoftware,
                                    allowMultiPass:false,expected:originals,stage:stage,retrying:true,multiProgress:{ _ in }) { value in
                progress(baseline + (1-baseline)*value)
            }
        }
    }

    private static func encode(_ urls:[URL],quality:Int,cap:Int = 0,cq:Double? = nil,mbps:Double? = nil,allowSoftware:Bool = false,allowMultiPass:Bool = true,expected:[FileStamp]? = nil,stage:@escaping @Sendable (String)->Void = { _ in },retrying:Bool = false,multiProgress:(Int?)->Void,progress:@escaping @Sendable (Double)->Void) async throws -> Render {
        let inputs = try urls.map(FileStamp.init)
        if let expected, inputs != expected { throw Problem(L("Source changed. Remove it and add it again.")) }
        var clips = [Clip]()
        for url in urls { clips.append(try await Clip(url)) }
        guard let first = clips.first else {throw Problem(L("Select a video first."))}
        let size = CGSize(width:clips.map(\.size.width).max()!,height:clips.map(\.size.height).max()!)
        let plan = try VideoPlan(clips,quality:quality,cap:cap)
        if let mbps, plan.estimate(mbps) == nil { throw Problem(L("Enter a positive rate below the source video rate. Re-encoding may increase size and reduce quality.")) }
        let timeline = AVMutableComposition()
        guard let v = timeline.addMutableTrack(withMediaType:.video,preferredTrackID:kCMPersistentTrackID_Invalid),
              let a = timeline.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid) else {throw Problem(L("Cannot create a timeline."))}
        var time = CMTime.zero
        var instructions = [AVMutableVideoCompositionInstruction]()
        for c in clips {
            let range = CMTimeRange(start:.zero,duration:c.duration)
            try v.insertTimeRange(range,of:c.track,at:time)
            if let audio = c.audio { try a.insertTimeRange(range,of:audio,at:time) }
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start:time,duration:c.duration)
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack:v)
            let scale = min(size.width/c.size.width,size.height/c.size.height)
            let offset = CGAffineTransform(translationX:(size.width-c.size.width*scale)/2,y:(size.height-c.size.height*scale)/2)
            layer.setTransform(c.transform.concatenating(CGAffineTransform(scaleX:scale,y:scale)).concatenating(offset),at:time)
            instruction.layerInstructions = [layer]
            instructions.append(instruction)
            time = time + c.duration
        }
        let composition = AVMutableVideoComposition()
        composition.instructions = instructions
        composition.renderSize = size
        composition.frameDuration = CMTime(seconds:1/plan.fps,preferredTimescale:60000)
        let reader = try AVAssetReader(asset:timeline)
        let pixels = first.hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let vo = AVAssetReaderVideoCompositionOutput(videoTracks:[v],videoSettings:[kCVPixelBufferPixelFormatTypeKey as String:pixels])
        vo.videoComposition = composition
        let ext = outputExtension(for:first.url)
        let out = first.url.deletingLastPathComponent().appendingPathComponent("Phinder-"+UUID().uuidString+".phinder_pending."+ext)
        let writer = try AVAssetWriter(outputURL:out,fileType:ext == "mov" ? .mov:.mp4)
        var done = false
        var created:FileStamp?
        defer {
            if !done {
                reader.cancelReading()
                if writer.status == .writing { writer.cancelWriting() }
                if created?.sameFile(out) == true { try? Files.fm.removeItem(at:out) }
            }
        }
        writer.metadata = (try? await first.asset.load(.metadata)) ?? []
        var compression:[String:Any] = [AVVideoProfileLevelKey:first.hdr ? kVTProfileLevel_HEVC_Main10_AutoLevel : kVTProfileLevel_HEVC_Main_AutoLevel]
        if let mbps { compression[AVVideoAverageBitRateKey] = Int(mbps * 1e6) }
        else {
            let value = cq ?? VideoPlan.qualities[quality]
            guard (0...1).contains(value) else { throw Problem(L("Fixed quality")) }
            compression[AVVideoQualityKey] = value
        }
        var settings:[String:Any] = [
            AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:Int(size.width),AVVideoHeightKey:Int(size.height),
            AVVideoCompressionPropertiesKey:compression,
            AVVideoEncoderSpecificationKey:[(allowSoftware ? kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder : kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder) as String:true]
        ]
        if first.hdr {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_2020,AVVideoTransferFunctionKey:first.transfer,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_2020]
            composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_2020
            composition.colorTransferFunction = first.transfer
            composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_2020
        }
        guard writer.canApply(outputSettings:settings,forMediaType:.video) else {throw Problem(L("This Mac does not support these HEVC settings."))}
        var streams:[(AVAssetReaderOutput,AVAssetWriterInput)] = [(vo,AVAssetWriterInput(mediaType:.video,outputSettings:settings))]
        let videoInput = streams[0].1
        let requested = EncodingPasses.wantsMultiple(abr: mbps != nil, quality: quality)
        videoInput.performsMultiPassEncodingIfSupported = requested && allowMultiPass
        // Keep AVFoundation's analysis files out of the user's media folder.
        if requested && allowMultiPass { writer.directoryForTemporaryFiles = Files.fm.temporaryDirectory }
        vo.supportsRandomAccess = requested
        let audio = clips.contains{$0.audio != nil}
        if audio, let track = clips.first(where:{ $0.audio != nil }), track.audioRate <= 256000 {
            let input = AVAssetWriterInput(mediaType:.audio,outputSettings:nil,sourceFormatHint:track.audioFormat)
            streams.append((AVAssetReaderTrackOutput(track:a,outputSettings:nil),input))
        } else if audio {
            streams.append((AVAssetReaderTrackOutput(track:a,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM]),AVAssetWriterInput(mediaType:.audio,outputSettings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:48000,AVNumberOfChannelsKey:2,AVEncoderBitRateKey:256000,AVEncoderBitRateStrategyKey:AVAudioBitRateStrategy_Constant])))
        }
        for (source,sink) in streams {
            guard reader.canAdd(source),writer.canAdd(sink) else {throw Problem(L("Unsupported media track."))}
            reader.add(source);writer.add(sink)
        }
        guard reader.startReading(),writer.startWriting() else {throw reader.error ?? writer.error ?? Problem(L("Cannot start the encoder."))}
        created = try? FileStamp(out)
        writer.startSession(atSourceTime:.zero)
        let multi = requested && allowMultiPass && videoInput.canPerformMultiplePasses
        var passes: EncodingPasses = retrying ? .retried : requested ? .fallback : .single
        var last = -1
        if multi {
            // Let the writer choose the number of passes and the exact ranges to reread.
            let passReady = OSAllocatedUnfairLock(initialState:false)
            videoInput.respondToEachPassDescription(on: DispatchQueue(label:"Phinder.videoPass")) {
                passReady.withLock { $0 = true }
            }
            var count = 0
            multiProgress(0)
            // Audio is written once. The muxer may need it before it can
            // acknowledge the end of a video pass, including the last one.
            func feedAudio() throws -> Bool {
                guard streams.count > 1 else { return false }
                let (source,sink) = streams[1]
                guard sink.isReadyForMoreMediaData else { return false }
                if let sample = source.copyNextSampleBuffer() {
                    guard sink.append(sample) else { throw writer.error ?? Problem(L("Encoding failed.")) }
                } else {
                    sink.markAsFinished()
                    streams.removeLast()
                }
                return true
            }
            while true {
                while !passReady.withLock({ ready in
                    defer { ready = false }
                    return ready
                }) {
                    try Task.checkCancellation()
                    if let error = writer.error ?? reader.error { throw error }
                    if try !feedAudio() { try await Task.sleep(for:.milliseconds(3)) }
                }
                try Task.checkCancellation()
                if let error = writer.error ?? reader.error { throw error }
                guard let pass = videoInput.currentPassDescription else { break }
                if count > 0 {
                    let ranges = readingRanges(pass.sourceTimeRanges,duration:time)
                    guard !ranges.isEmpty else { throw Problem(L("Encoding failed.")) }
                    vo.reset(forReadingTimeRanges:ranges)
                }
                count += 1
                stage(LF("Pass %d", count))
                while true {
                    try Task.checkCancellation()
                    if let error = writer.error ?? reader.error { throw error }
                    let audioAdvanced = try feedAudio()
                    guard videoInput.isReadyForMoreMediaData else {
                        if audioAdvanced { continue }
                        try await Task.sleep(for:.milliseconds(3))
                        continue
                    }
                    guard let sample = vo.copyNextSampleBuffer() else { break }
                    guard videoInput.append(sample) else { throw writer.error ?? Problem(L("Encoding failed.")) }
                    let ratio = sample.presentationTimeStamp.seconds / time.seconds
                    if ratio.isFinite {
                        // Each pass gets half the remaining video budget. Reserve 5% for audio and verification.
                        let percent = Int((1 - (2 - min(1,max(0,ratio))) / pow(2.0,Double(count))) * 95)
                        if percent > last { multiProgress(percent); progress(Double(percent)/100); last = percent }
                    }
                }
                videoInput.markCurrentPassAsFinished()
            }
            try Task.checkCancellation()
            guard count > 0 else { throw writer.error ?? Problem(L("Encoding failed.")) }
            multiProgress(nil)
            passes = .requested(count)
            vo.markConfigurationAsFinal()
            videoInput.markAsFinished()
            streams.removeFirst()
            if !streams.isEmpty { stage(L("Processing audio")) }
        } else { stage(retrying ? L("Retrying in single pass") : passes.label) }
        while !streams.isEmpty {
            try Task.checkCancellation()
            if let error = writer.error ?? reader.error { throw error }
            var advanced = false
            for i in streams.indices.reversed() {
                let (source,sink) = streams[i]
                if !sink.isReadyForMoreMediaData {continue}
                advanced = true
                guard let sample = source.copyNextSampleBuffer() else {
                    if source === vo && requested { vo.markConfigurationAsFinal() }
                    sink.markAsFinished()
                    streams.remove(at:i)
                    continue
                }
                guard sink.append(sample) else {throw writer.error ?? Problem(L("Encoding failed."))}
                let ratio = sample.presentationTimeStamp.seconds/time.seconds
                let percent = ratio.isFinite ? Int((multi ? 95 : 0) + min(1,max(0,ratio)) * (multi ? 4 : 99)) : 0
                if percent > last { progress(Double(percent)/100);last=percent }
            }
            if !advanced { try await Task.sleep(for:.milliseconds(3)) }
        }
        guard reader.status == .completed else {throw reader.error ?? Problem(L("Reading did not finish."))}
        stage(L("Finalizing output"))
        await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Problem(L("Output failed."))}
        stage(L("Verifying output"))
        let check = try await Clip(out)
        let invalid = Problem(L("Output verification failed. Originals were preserved."))
        guard check.size == size, check.hdr == first.hdr, check.videoCodec == kCMVideoCodecType_HEVC,
              check.audioTracks.count == (audio ? 1 : 0), abs(check.duration.seconds-time.seconds)<0.2,
              abs(Double(check.fps)-plan.fps) <= max(0.5,1/time.seconds) else { throw invalid }
        let generator = AVAssetImageGenerator(asset:check.asset)
        let frame = 1/plan.fps
        let tolerance = CMTime(seconds:frame*1.5,preferredTimescale:60000)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        for second in [0,check.duration.seconds/2,max(0,check.duration.seconds-frame)] {
            try Task.checkCancellation()
            let sample = try await generator.image(at:CMTime(seconds:second,preferredTimescale:60000))
            guard abs(sample.actualTime.seconds-second) <= tolerance.seconds + 0.001 else { throw invalid }
        }
        try Task.checkCancellation()
        guard try urls.map(FileStamp.init) == inputs else { throw Problem(L("Original changed and was preserved.")) }
        let stamp = try FileStamp(out)
        if let created, !created.sameFile(out) { throw Problem(L("Cannot verify file identity.")) }
        let result = Render(passes:passes,sources:urls,output:out,hdr:first.hdr,outputStamp:stamp,inputs:inputs,saveOnly:clips.contains { $0.saveOnly },size:size)
        done = true
        progress(1)
        return result
    }
}

struct VideoPlan {
    static let qualities = [0.32,0.57,0.82]
    let fps, sourceMbps, seconds, audioBps, suggested:Double
    init(_ clips:[Clip], quality:Int, cap:Int) throws {
        guard let first = clips.first, clips.allSatisfy({ $0.fps.isFinite && $0.fps > 0 && $0.duration.seconds.isFinite && $0.duration.seconds > 0 }) else { throw Problem(L("Missing duration or frame rate.")) }
        guard clips.allSatisfy({ ($0.size.width >= $0.size.height) == (first.size.width >= first.size.height) }) else {throw Problem(L("Merge landscape and portrait videos separately."))}
        guard clips.allSatisfy({$0.hdr == first.hdr && (!$0.hdr || $0.transfer == first.transfer)}) else {throw Problem(L("Group clips by dynamic range."))}
        guard clips.allSatisfy({abs($0.fps-first.fps)<0.01}) else { throw Problem(L("Group clips by frame rate.")) }
        fps = min(Double(first.fps),cap > 0 ? Double(cap) : .infinity)
        let total = clips.reduce(0.0){ $0 + $1.duration.seconds }
        seconds = total
        sourceMbps = clips.allSatisfy { $0.videoRate.isFinite && $0.videoRate > 0 }
            ? clips.reduce(0.0){ $0 + $1.videoRate * $1.duration.seconds } / total / 1e6 : 0
        let tracks = clips.filter { $0.audio != nil }
        guard tracks.allSatisfy({ clip in
            guard let desc = clip.audioFormat, let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee else { return false }
            return clip.audioRate.isFinite && clip.audioRate > 0 && (1...2).contains(asbd.mChannelsPerFrame)
        }) else { throw Problem(L("Unknown audio rate or unsupported channel layout.")) }
        if tracks.isEmpty { audioBps = 0 }
        else if tracks.allSatisfy({ $0.audioRate > 256000 }) { audioBps = 256000 }
        else {
            guard let format = tracks.first?.audioFormat, format.mediaSubType.rawValue == kAudioFormatMPEG4AAC,
                tracks.allSatisfy({ $0.audioRate <= 256000 && $0.audioFormat == format }) else {
                throw Problem(L("Audio cannot be copied safely. Process compatible AAC tracks separately."))
            }
            audioBps = tracks.reduce(0.0){ $0 + $1.audioRate * $1.duration.seconds } / total
        }
        let edge = clips.map { max($0.size.width,$0.size.height) }.max()!
        let table:[[Double]]
        switch edge {
        case ...1280: table = [[1.5,2.5,4],[2.5,4,6],[4,7,11]]
        case ...1920: table = [[3,5,8],[5,8,12],[9,14,21]]
        case ...2880: table = [[5,9,15],[8,14,22],[14,25,39]]
        case ...4096: table = [[10,16,25],[16,25,40],[28,45,70]]
        default: table = [[35,60,95],[56,96,152],[98,168,266]]
        }
        suggested = table[fps <= 30.1 ? 0 : fps <= 60.1 ? 1 : 2][quality] * (first.hdr ? 1.2 : 1)
    }

    func estimate(_ mbps:Double) -> Int? {
        let n = (mbps * 1e6 + audioBps) * seconds / 8
        guard (0.001...1000).contains(mbps), mbps < sourceMbps, n < Double(Int.max) else { return nil }
        return Int(n)
    }
}

extension Clip {
    var protectionNotice: String {
        extraTracks ? L("Additional tracks or subtitles may be lost. Save As only.") :
            L("Possible variable frame rate. Save As only.")
    }

    static func codec(_ code: FourCharCode) -> String {
        let bytes = [24,16,8,0].map { UInt8(truncatingIfNeeded:code >> $0) }
        guard bytes.allSatisfy({ (32...126).contains($0) }) else { return String(format:"0x%08X",code) }
        let name = String(decoding:bytes,as:UTF8.self).trimmingCharacters(in:.whitespaces)
        return ["hvc1":"HEVC (H.265)","hev1":"HEVC (H.265)","avc1":"H.264 (AVC)",
                "apcn":"ProRes 422","apch":"ProRes 422 HQ","ap4h":"ProRes 4444","aac":"AAC",
                "lpcm":"PCM","av01":"AV1","vp09":"VP9"][name] ?? name
    }

    func infoFields() async -> [(String,String)] {
        var fields = [(String,String)]()
        if let code = videoCodec { fields.append((L("Video codec"),Self.codec(code))) }
        if let time = MediaTime.label(duration.seconds) { fields.append((L("Duration"),time)) }
        if let rate = MediaDetails(pixels:size,fps:fps).frameRate { fields.append((L("Frame rate"),rate)) }
        if videoRate > 0 { fields.append((L("Video bitrate"),String(format:"%.2f Mbps",videoRate/1e6))) }
        if !transfer.isEmpty { fields.append((L("Transfer function"),(hdr ? "HDR · " : "") + transfer)) }
        fields.append((L("Audio tracks"),String(audioTracks.count)))
        for (index,track) in audioTracks.enumerated() {
            guard let format = try? await track.load(.formatDescriptions).first else { continue }
            var parts = [Self.codec(format.mediaSubType.rawValue)]
            if let data = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
                parts += [String(format:"%.4g kHz",data.mSampleRate/1000), "\(data.mChannelsPerFrame) ch"]
            }
            if let bps = try? await track.load(.estimatedDataRate), bps > 0 { parts.append(String(format:"%.0f kbps",bps/1000)) }
            fields.append((L("Audio") + " \(index+1)",parts.joined(separator:" · ")))
        }
        if let metadata = try? await asset.load(.commonMetadata) {
            for (key,label) in [(AVMetadataKey.commonKeyMake,L("Manufacturer")),(.commonKeyModel,L("Camera")),
                                (.commonKeyCreationDate,L("Capture Time")),(.commonKeySoftware,L("Software"))] {
                if let entry = metadata.first(where:{ $0.commonKey == key }),
                   let text = try? await entry.load(.stringValue), !text.isEmpty { fields.append((label,text)) }
            }
        }
        return fields
    }
}
