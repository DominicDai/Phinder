import SwiftUI
import AVFoundation

struct VideoSampler {
    let generator: AVAssetImageGenerator
    let duration: Double

    init(url: URL) async throws {
        let asset = AVURLAsset(url: url)
        duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw Problem(L("Cannot read duration.")) }
        generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 384, height: 288)
        generator.appliesPreferredTrackTransform = true
        let tolerance = CMTime(seconds: min(0.15, duration / 10), preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
    }

    func sample(at fraction: Double) async throws -> (image: CGImage, actualTime: CMTime) {
        let last = max(0, duration - min(0.05, duration / 2))
        let seconds = min(last, max(0, fraction * duration))
        return try await withTaskCancellationHandler {
            try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 60000))
        } onCancel: {
            generator.cancelAllCGImageGeneration()
        }
    }
}

struct VideoHover: View {
    let item: Item
    @State private var frame: CGImage?
    @State private var seconds = 0
    @State private var position = 0.0
    @State private var input: AsyncStream<Double>.Continuation?
    @State private var work: Task<Void, Never>?

    var body: some View {
        GeometryReader { area in
            ZStack {
                if let frame {
                    Image(decorative: frame, scale: 1).resizable().scaledToFit()
                } else {
                    Thumbnail(item:item)
                }
            }
            .frame(width: area.size.width, height: area.size.height)
            .overlay(alignment:.bottomLeading) {
                if frame != nil {
                    Text(String(format:"%d:%02d", seconds / 60, seconds % 60))
                        .font(.caption2.monospacedDigit()).padding(3)
                        .background(.black.opacity(0.75),in:RoundedRectangle(cornerRadius:4))
                        .foregroundStyle(.white).padding(4)
                }
            }
            .overlay(alignment:.bottomLeading) {
                if frame != nil {
                    Rectangle().fill(Color.accentColor).frame(width: area.size.width * position, height: 2)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    guard area.size.width > 0 else { return }
                    position = min(1, max(0, point.x / area.size.width))
                    if input == nil { begin() }
                    input?.yield(position)
                case .ended: stop()
                }
            }
        }
        .onChange(of:item) { stop() }
        .onDisappear { stop() }
        .help(L("Hover and move horizontally to preview different frames."))
    }

    private func begin() {
        let (stream, continuation) = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(1))
        input = continuation
        work = Task {
            do {
                try await Task.sleep(for: .milliseconds(180))
                let sampler = try await VideoSampler(url: item.url)
                for await fraction in stream {
                    try Task.checkCancellation()
                    let result = try await sampler.sample(at: fraction)
                    try Task.checkCancellation()
                    guard result.actualTime.isNumeric else { continue }
                    seconds = max(0, Int(result.actualTime.seconds))
                    frame = result.image
                    try await Task.sleep(for: .milliseconds(75))
                }
            } catch {
                if !Task.isCancelled { frame = nil }
            }
        }
    }

    private func stop() {
        input?.finish()
        input = nil
        work?.cancel()
        work = nil
        frame = nil
    }
}
