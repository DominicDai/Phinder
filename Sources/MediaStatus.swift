import SwiftUI
import AVFoundation

enum MediaTime {
    static func label(_ seconds: Double, hours: Bool = false) -> String? {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return nil }
        let total = Int(seconds)
        let tail = String(format:"%02d:%02d",total / 60 % 60,total % 60)
        return hours || total >= 3600 ? "\(total / 3600):" + tail : tail
    }
}

struct MediaDetails {
    let pixels: CGSize
    let fps: Float?
    var duration: Double? = nil

    static func read(_ item: Item) async -> Self? {
        var attributes = stat()
        guard stat(item.url.path, &attributes) == 0, attributes.st_flags & UInt32(SF_DATALESS) == 0,
              !Task.isCancelled else { return nil }
        if item.photo, let info = PhotoInfo(item.url) {
            return Self(pixels:info.pixels, fps:nil)
        }
        guard item.video else { return nil }
        let asset = AVURLAsset(url:item.url)
        guard let track = try? await asset.loadTracks(withMediaType:.video).first,
              let size = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform),
              !Task.isCancelled else { return nil }
        let pixels = CGRect(origin:.zero,size:size).applying(transform).standardized.size
        return Self(pixels:pixels, fps:try? await track.load(.nominalFrameRate),
                    duration:try? await asset.load(.duration).seconds)
    }

    var resolution: String? {
        guard pixels.width > 0, pixels.height > 0, pixels.width.isFinite, pixels.height.isFinite else { return nil }
        return String(format:"%.0f × %.0f",pixels.width,pixels.height)
    }

    var frameRate: String? {
        guard let fps, fps.isFinite, fps > 0 else { return nil }
        return fps.formatted(.number.precision(.fractionLength(0...2))) + " FPS"
    }
}

struct MediaStatus: View {
    let item: Item
    @State private var details: MediaDetails?

    private static let date: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter
    }()

    var body: some View {
        let size = ByteCountFormatter.string(fromByteCount:Int64(item.size),countStyle:.file)
        let date = item.date == .distantPast ? "" : Self.date.string(from:item.date)
        let separator = "  ·  "
        let prefix = size + separator + L("Modified") + " "
        let summary = date.isEmpty ? size : prefix + date
        ViewThatFits(in:.horizontal) {
            if item.video, let seconds = details?.duration, let time = MediaTime.label(seconds) {
                let specs = [details?.resolution,details?.frameRate,time].compactMap { $0 }.joined(separator:separator)
                Text(verbatim:summary + separator + specs).fixedSize()
                Text(verbatim:size + separator + specs).fixedSize()
                Text(verbatim:specs).fixedSize()
                Text(verbatim:size + separator + time).fixedSize()
                Text(verbatim:time).fixedSize()
            }
            if let pixels = details?.resolution {
                if let fps = details?.frameRate {
                    Text(verbatim:summary + separator + pixels + separator + fps).fixedSize()
                }
                Text(verbatim:summary + separator + pixels).fixedSize()
            }
            if !date.isEmpty {
                Text(verbatim:summary).fixedSize()
                Text(verbatim:prefix + date.prefix(10)).fixedSize()
            }
            Text(verbatim:size).fixedSize()
            Text(" ").hidden()
        }
        .font(.caption).foregroundStyle(.secondary)
        .frame(maxWidth:.infinity,alignment:.leading)
        .task(id:item) {
            do { try await Task.sleep(for:.milliseconds(120)) } catch { return }
            let worker = Task.detached(priority:.utility) { await MediaDetails.read(item) }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            if !Task.isCancelled { details = result }
        }
    }
}
