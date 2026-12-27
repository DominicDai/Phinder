import AVFoundation

@main struct VideoChecks {
    static func main() async throws {
        let root = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Files.fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? Files.fm.removeItem(at:root) }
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
        let item = try Item.scan(root).first!
        let details = await MediaDetails.read(item)
        precondition(details?.resolution == "640 × 360" && details?.frameRate == "30 FPS")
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
        for q in 0...3 {
            let result = try await Encoder.run(q==3 ? [url,url]:[url],quality:q%3){_ in}
            defer {try? Files.fm.removeItem(at:result.output)}
            let clip = try await Clip(result.output)
            precondition(clip.size.width == 640 && clip.size.height == 360 && abs(clip.duration.seconds - (q==3 ? 2:1)) < 0.12)
            let format = try await clip.track.load(.formatDescriptions).first
            precondition(format?.mediaSubType == .hevc)
            let source = try Data(contentsOf:url)
            precondition(source == original)
            print("PASS",q,clip.size,clip.duration.seconds,result.bytes)
        }
    }
}
