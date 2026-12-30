import AVFoundation
import VideoToolbox

// Compile with swiftc -O so synthetic frame generation fits the timeout. Run separately from regression tests. A capability probe is not a throughput test.
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: root) }

func probe(_ width: Int, _ height: Int, _ fps: Int, _ ten: Bool, _ rate: Int?, requestMultiPass: Bool) throws {
    let url = root.appendingPathComponent(UUID().uuidString + ".mov")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    var properties: [String: Any] = [
        AVVideoProfileLevelKey: ten ? kVTProfileLevel_HEVC_Main10_AutoLevel : kVTProfileLevel_HEVC_Main_AutoLevel,
        AVVideoExpectedSourceFrameRateKey: fps
    ]
    if let rate { properties[AVVideoAverageBitRateKey] = rate }
    else { properties[AVVideoQualityKey] = 0.57 }
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoEncoderSpecificationKey: [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true],
        AVVideoCompressionPropertiesKey: properties
    ]
    guard writer.canApply(outputSettings: settings, forMediaType: .video) else { print("unsupported"); return }
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.performsMultiPassEncodingIfSupported = requestMultiPass
    writer.add(input)
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    guard writer.startWriting() else { print("start failed",writer.error as Any); return }
    let multi = requestMultiPass && input.canPerformMultiplePasses
    print("multipass:",multi,terminator:" ")
    guard CommandLine.arguments.contains("--sample"), width == 1920, fps == 30 else {
        writer.cancelWriting()
        print("probe only")
        return
    }
    writer.startSession(atSourceTime: .zero)
    let done = DispatchSemaphore(value: 0)
    let queue = DispatchQueue(label: "probe")
    let start = Date()
    func feed(_ ranges: [CMTimeRange]?) -> Bool {
        for frame in 0..<180 {
            let time = CMTime(value: Int64(frame),timescale: 30)
            if let ranges, !ranges.contains(where: { $0.containsTime(time) }) { continue }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, Date().timeIntervalSince(start) < 60 else { return false }
                Thread.sleep(forTimeInterval: 0.001)
            }
            var pixel: CVPixelBuffer?
            CVPixelBufferCreate(nil,width,height,kCVPixelFormatType_32BGRA,nil,&pixel)
            guard let buf = pixel else { return false }
            CVPixelBufferLockBaseAddress(buf,[])
            let stride = CVPixelBufferGetBytesPerRow(buf)/4
            let pixels = CVPixelBufferGetBaseAddress(buf)!.assumingMemoryBound(to: UInt32.self)
            for y in 0..<height {
                for x in 0..<width {
                    let v = frame < 60 ? x/8 : ((x+frame*4) ^ (y+frame)) & 255
                    pixels[y*stride+x] = 0xff000000 | UInt32(v)*65793
                }
            }
            CVPixelBufferUnlockBaseAddress(buf,[])
            if !adaptor.append(buf,withPresentationTime:time) { return false }
        }
        return true
    }
    if multi {
        input.respondToEachPassDescription(on: queue) {
            guard let pass = input.currentPassDescription else {
                input.markAsFinished()
                done.signal()
                return
            }
            print("pass",terminator:" ")
            if feed(pass.sourceTimeRanges.map { $0.timeRangeValue }) { input.markCurrentPassAsFinished() }
            else { writer.cancelWriting(); done.signal() }
        }
    } else {
        if feed(nil) { input.markAsFinished() } else { writer.cancelWriting() }
        done.signal()
    }
    guard done.wait(timeout:.now()+65) == .success, writer.status == .writing else {
        writer.cancelWriting(); print("failed",writer.error as Any); return
    }
    writer.finishWriting { done.signal() }
    guard done.wait(timeout:.now()+20) == .success, writer.status == .completed else {
        print("finish failed",writer.error as Any); return
    }
    print("bytes:",try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)

}

for (w,h,ten) in [(1920,1080,false),(3840,2160,false),(3840,2160,true)] {
    for fps in [30,60] {
        let base = w == 1920 ? (fps == 30 ? 5 : 8) : (fps == 30 ? 16 : 25)
        for (label, rate, request) in [("CQ", nil, false), ("ABR-single", base * 1_000_000, false), ("ABR-auto", base * 1_000_000, true)] {
            print(w,h,fps,ten ? "Main10":"Main",label,terminator:" ")
            do { try probe(w,h,fps,ten,rate,requestMultiPass: request) } catch { print(error) }
        }
    }
}
