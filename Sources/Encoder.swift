import AVFoundation
import VideoToolbox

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
    let audio:AVAssetTrack?
    init(_ url:URL) async throws {
        self.url = url
        let source = AVURLAsset(url:url)
        asset = source
        guard let video = try await source.loadTracks(withMediaType:.video).first else { throw Problem(L("No video track found.")) }
        track = video
        audio = try await source.loadTracks(withMediaType:.audio).first
        duration = try await source.load(.duration)
        fps = try await video.load(.nominalFrameRate)
        transform = try await video.load(.preferredTransform)
        let rect = CGRect(origin:.zero,size:try await video.load(.naturalSize)).applying(transform)
        size = rect.standardized.size
        let format = try await video.load(.formatDescriptions).first
        transfer = format.flatMap{ CMFormatDescriptionGetExtension($0,extensionKey:kCMFormatDescriptionExtension_TransferFunction) as? String } ?? ""
        hdr = transfer == AVVideoTransferFunction_ITU_R_2100_HLG || transfer == AVVideoTransferFunction_SMPTE_ST_2084_PQ
    }
}

struct Render {
    let sources:[URL]
    let output:URL
    let hdr:Bool
    let originalBytes:Int
    let bytes:Int
    let size:CGSize
    let originalDate:Date?
    let inputDates:[Date]
    func unchanged() -> Bool {
        zip(sources,inputDates).allSatisfy { url,date in
            (try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) == date
        }
    }
    static func bytes(_ url:URL)throws -> Int { try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0 }
}

enum Encoder {
    static func run(_ urls:[URL],quality:Int,progress:@escaping @Sendable (Double)->Void) async throws -> Render {
        let dates = try urls.map { url in
            guard let date = try url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate else {throw Problem(L("Cannot verify the original modification date."))}
            return date
        }
        var clips = [Clip]()
        for url in urls { clips.append(try await Clip(url)) }
        guard let first = clips.first else {throw Problem(L("Select a video first."))}
        let originalDate = try first.url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
        let size = CGSize(width:clips.map(\.size.width).max()!,height:clips.map(\.size.height).max()!)
        guard clips.allSatisfy({ ($0.size.width >= $0.size.height) == (first.size.width >= first.size.height) }) else {throw Problem(L("Merge landscape and portrait videos separately."))}
        guard clips.allSatisfy({$0.hdr == first.hdr && (!$0.hdr || $0.transfer == first.transfer)}) else {throw Problem(L("Group clips by dynamic range."))}
        guard clips.allSatisfy({abs($0.fps-first.fps)<0.01}) else { throw Problem(L("Group clips by frame rate.")) }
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
        composition.frameDuration = CMTime(seconds:1/Double(max(first.fps,1)),preferredTimescale:60000)
        let reader = try AVAssetReader(asset:timeline)
        let pixels = first.hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let vo = AVAssetReaderVideoCompositionOutput(videoTracks:[v],videoSettings:[kCVPixelBufferPixelFormatTypeKey as String:pixels])
        vo.videoComposition = composition
        let ext = first.url.pathExtension.lowercased() == "mp4" ? "mp4":"mov"
        let out = Files.fm.temporaryDirectory.appendingPathComponent("Phinder-"+UUID().uuidString+"."+ext)
        let writer = try AVAssetWriter(outputURL:out,fileType:ext == "mov" ? .mov:.mp4)
        var done = false
        defer { if !done {reader.cancelReading(); if writer.status == .writing {writer.cancelWriting()};try? Files.fm.removeItem(at:out)} }
        writer.metadata = (try? await first.asset.load(.metadata)) ?? []
        var settings:[String:Any] = [
            AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:Int(size.width),AVVideoHeightKey:Int(size.height),
            AVVideoCompressionPropertiesKey:[AVVideoQualityKey:[0.32,0.57,0.82][quality], AVVideoProfileLevelKey:first.hdr ? kVTProfileLevel_HEVC_Main10_AutoLevel : kVTProfileLevel_HEVC_Main_AutoLevel] as [String:Any],
            AVVideoEncoderSpecificationKey:[kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder as String:true]
        ]
        if first.hdr {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_2020,AVVideoTransferFunctionKey:first.transfer,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_2020]
            composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_2020
            composition.colorTransferFunction = first.transfer
            composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_2020
        }
        guard writer.canApply(outputSettings:settings,forMediaType:.video) else {throw Problem(L("This Mac does not support these HEVC settings."))}
        var streams:[(AVAssetReaderOutput,AVAssetWriterInput)] = [(vo,AVAssetWriterInput(mediaType:.video,outputSettings:settings))]
        let audio = clips.contains{$0.audio != nil}
        if audio {
            streams.append((AVAssetReaderTrackOutput(track:a,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM]),AVAssetWriterInput(mediaType:.audio,outputSettings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:48000,AVNumberOfChannelsKey:2,AVEncoderBitRateKey:192000])))
        }
        for (source,sink) in streams {
            guard reader.canAdd(source),writer.canAdd(sink) else {throw Problem(L("Unsupported media track."))}
            reader.add(source);writer.add(sink)
        }
        guard reader.startReading(),writer.startWriting() else {throw reader.error ?? writer.error ?? Problem(L("Cannot start the encoder."))}
        writer.startSession(atSourceTime:.zero)
        var last = -1
        while !streams.isEmpty {
            try Task.checkCancellation()
            if let error = writer.error ?? reader.error { throw error }
            var advanced = false
            for i in streams.indices.reversed() {
                let (source,sink) = streams[i]
                if !sink.isReadyForMoreMediaData {continue}
                advanced = true
                guard let sample = source.copyNextSampleBuffer() else {sink.markAsFinished();streams.remove(at:i);continue}
                guard sink.append(sample) else {throw writer.error ?? Problem(L("Encoding failed."))}
                let ratio = sample.presentationTimeStamp.seconds/time.seconds
                let percent = ratio.isFinite ? Int(min(1,max(0,ratio))*100) : 0
                if percent > last { progress(Double(percent)/100);last=percent }
            }
            if !advanced { try await Task.sleep(for:.milliseconds(3)) }
        }
        guard reader.status == .completed else {throw reader.error ?? Problem(L("Reading did not finish."))}
        await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Problem(L("Output failed."))}
        let check = try await Clip(out)
        guard check.size == size,check.hdr == first.hdr,(!audio || check.audio != nil),abs(check.duration.seconds-time.seconds)<0.2 else {throw Problem(L("Output verification failed. Originals were preserved."))}
        let generator = AVAssetImageGenerator(asset:check.asset)
        _ = try await generator.image(at:.zero)
        try Task.checkCancellation()
        let result = Render(sources:urls,output:out,hdr:first.hdr,originalBytes:try urls.map(Render.bytes).reduce(0,+),bytes:try Render.bytes(out),size:size,originalDate:originalDate,inputDates:dates)
        done = true
        progress(1)
        return result
    }
}
