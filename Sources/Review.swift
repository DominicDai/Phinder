import SwiftUI
import AVKit
struct Review:View {
    @Bindable var w:Workspace
    @State private var player = AVPlayer()
    @State private var preview: (item: Item, stamp: FileStamp)?
    var body:some View {
        HSplitView {
            VStack {
                HStack {
                    Button(L("Back to Browser"),systemImage:"chevron.left"){w.reviewing=false}.keyboardShortcut(.cancelAction)
                    Spacer()
                    Text(w.current?.name ?? L("Nothing to Preview"))
                        .font(.headline).lineLimit(1).truncationMode(.middle)
                        .help(w.current?.url.path ?? "")
                    if let index = w.pane.currentIndex {
                        Text("\(index + 1) / \(w.media.count)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("Move to Trash"),systemImage:"trash",role:.destructive) {
                        guard let preview, preview.item == w.current else { return }
                        player.pause()
                        w.trashPreview(preview.item,stamp:preview.stamp)
                    }
                    .keyboardShortcut(.delete,modifiers:.command)
                    .disabled(w.busy || w.pane.loading || preview == nil || preview?.item != w.current)
                    .help(L("Move to Trash (⌘Delete)\nUndo with ⌘Z."))
                    Button(L("Archive"),systemImage:"sidebar.right"){w.archive.toggle()}
                }.controlSize(.regular).padding(.horizontal,18).padding(.vertical,12)
                Group {
                    if let item = w.current {
                        if item.video { PlaybackView(player:player) }
                        else { PhotoView(item:item) { w.preview() }.id(item) }
                    } else {Text(L("Review Complete"))}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                HStack(spacing:12) {
                    Button(L("Previous"),systemImage:"chevron.left"){w.step(-1)}.keyboardShortcut(.leftArrow,modifiers:[])
                    Button(L("Quick Look")){w.preview()}.keyboardShortcut(.space,modifiers:[])
                    Button(L("Next"),systemImage:"chevron.right"){w.step(1)}.keyboardShortcut(.rightArrow,modifiers:[])
                }
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        LazyHStack {
                            ForEach(w.media){ item in
                                Thumbnail(item:item).frame(width:80,height:60).padding(3)
                                    .overlay(Rectangle().stroke(w.current == item ? Color.accentColor : .clear,lineWidth:2))
                                    .onTapGesture{w.pane.selected=[item.url]}.draggable(item.url).id(item.url)
                            }
                        }
                    }.frame(height:80).onChange(of:w.current?.url,initial:true){if let url=w.current?.url {reader.scrollTo(url,anchor:.center)}}
                }
            }.background(Color(white:0.09)).environment(\.colorScheme,.dark)
            if w.archive {
                VStack(alignment:.leading) {
                    Text(L("Move To")).font(.headline)
                    ForEach(w.panes.prefix(w.count).filter{$0.dir != w.pane.dir}) { dest in
                        Button(dest.dir.lastPathComponent,systemImage:"folder"){w.perform(.move(dest.dir))}
                            .help(dest.dir.path).dropDestination(for:URL.self){ urls,_ in w.perform(.move(dest.dir),urls);return true }
                    }
                    Button(L("Choose Folder…")){if let url=w.choose(){w.perform(.move(url))}}
                    Spacer()
                }.controlSize(.regular).padding(.horizontal,18).padding(.vertical,12).frame(minWidth:160,idealWidth:210)
            }
        }.task(id:w.current){
            preview = nil
            player.pause()
            let video = w.current.flatMap { $0.video ? AVPlayerItem(url:$0.url) : nil }
            player.replaceCurrentItem(with:video)
            guard let item = w.current else { return }
            let stamp = await Task.detached(priority:.userInitiated) { try? FileStamp(item.url) }.value
            guard !Task.isCancelled, w.current == item, let stamp, stamp.size == item.size else { return }
            preview = (item, stamp)
        }.onDisappear{player.pause()}
    }
}
