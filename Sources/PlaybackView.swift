import AVKit
import SwiftUI

// Keep the SwiftUI VideoPlayer bridge out of comparison and review.
struct PlaybackView: NSViewRepresentable {
    let player: AVPlayer
    var sharedControls = false

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = sharedControls ? .none : .floating
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player = nil
    }
}

struct PairedPreview: View {
    let original: AVPlayer
    let output: AVPlayer
    let height: CGFloat
    @State private var position = 0.0
    @State private var duration = 0.0
    @State private var ready = false
    @State private var dragging = false
    @State private var playing = false
    @State private var resume = false
    @State private var observer: Any?

    static func play(_ original: AVPlayer, _ output: AVPlayer, at time: CMTime) {
        let start = CMClockGetTime(CMClockGetHostTimeClock()) + CMTime(value:1,timescale:10)
        original.isMuted = true
        for player in [original,output] {
            player.automaticallyWaitsToMinimizeStalling = false
            player.setRate(1,time:time,atHostTime:start)
        }
    }

    private func pause() {
        original.pause()
        output.pause()
        playing = false
    }

    private func move(play:Bool) {
        guard let duration = output.currentItem?.duration, duration.isNumeric else { return }
        if play && position >= 1 { position = 0 }
        let time = CMTimeMultiplyByFloat64(duration,multiplier:position)
        if play {
            Self.play(original,output,at:time)
            playing = true
        } else {
            for player in [original,output] {
                player.seek(to:time,toleranceBefore:.zero,toleranceAfter:.zero)
            }
        }
    }

    var body: some View {
        VStack {
            HStack(spacing:10) {
                VStack {
                    Text(L("Source video"))
                    PlaybackView(player:original,sharedControls:true).background(.black).clipShape(RoundedRectangle(cornerRadius:10))
                }
                VStack {
                    Text(L("Encoded preview"))
                    PlaybackView(player:output,sharedControls:true).background(.black).clipShape(RoundedRectangle(cornerRadius:10))
                }
            }.font(.callout.weight(.medium)).frame(height:height)
            HStack {
                Button {
                    if playing { pause() } else { move(play:true) }
                } label: {
                    Label(playing ? L("Pause") : L("Play in Sync"),systemImage:playing ? "pause.fill" : "play.fill")
                        .frame(minWidth:105)
                }.keyboardShortcut(.space,modifiers:[])
                Text(MediaTime.label(position * duration, hours:duration >= 3600) ?? "--:--")
                    .foregroundStyle(Color.accentColor)
                    .font(.system(.callout,design:.rounded).weight(.semibold)).monospacedDigit()
                    .padding(.horizontal,8).padding(.vertical,3)
                    .background(Color.accentColor.opacity(0.11),in:Capsule())
                Slider(value:$position,in:0...1,onEditingChanged:{ editing in
                    dragging = editing
                    if editing { resume = playing; pause() }
                    else { move(play:resume) }
                })
                Text(MediaTime.label(duration) ?? "--:--")
                    .font(.system(.callout,design:.rounded)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }.disabled(!ready)
        }
        .task {
            while original.status != .readyToPlay || output.status != .readyToPlay {
                if original.status == .failed || output.status == .failed { return }
                do { try await Task.sleep(for:.milliseconds(100)) } catch { return }
            }
            guard let seconds = try? await output.currentItem?.asset.load(.duration).seconds,
                  seconds.isFinite, seconds > 0, !Task.isCancelled else { return }
            duration = seconds
            ready = true
            observer = output.addPeriodicTimeObserver(forInterval:CMTime(value:1,timescale:10),queue:.main) { time in
                guard !dragging, playing, let duration = output.currentItem?.duration.seconds,
                      duration.isFinite, duration > 0, time.isNumeric else { return }
                position = min(1,max(0,time.seconds/duration))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:AVPlayerItem.didPlayToEndTimeNotification,object:output.currentItem)) { _ in
            pause()
            position = 1
        }
        .onReceive(NotificationCenter.default.publisher(for:Workshop.hidePreview)) { _ in pause() }
        .onDisappear {
            pause()
            if let observer { output.removeTimeObserver(observer); self.observer = nil }
        }
    }
}
