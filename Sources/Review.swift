import SwiftUI
import AVKit
struct Review:View {
    @Bindable var w:Workspace
    @State private var player = AVPlayer()
    @State private var image:NSImage?
    var body:some View {
        HSplitView {
            VStack {
                HStack {
                    Button("返回浏览",systemImage:"chevron.left"){w.reviewing=false}.keyboardShortcut(.cancelAction)
                    Spacer()
                    Text(w.current?.name ?? "没有可预览的项目")
                    if let index = w.pane.currentIndex {
                        Text("\(index + 1) / \(w.media.count)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("归档",systemImage:"sidebar.right"){w.archive.toggle()}
                }.padding()
                Group {
                    if let item = w.current {
                        if item.video { VideoPlayer(player:player) }
                        else if let image { Image(nsImage:image).resizable().scaledToFit() }
                        else {Button("系统快速查看"){w.preview()}}
                    } else {Text("已浏览完毕")}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                HStack {
                    Button("上一项",systemImage:"chevron.left"){w.step(-1)}.keyboardShortcut(.leftArrow,modifiers:[])
                    Button("快速查看"){w.preview()}.keyboardShortcut(.space,modifiers:[])
                    Button("下一项",systemImage:"chevron.right"){w.step(1)}.keyboardShortcut(.rightArrow,modifiers:[])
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
                    Text("移动至").font(.headline)
                    ForEach(w.panes.prefix(w.count).filter{$0.dir != w.pane.dir}) { dest in
                        Button(dest.dir.lastPathComponent,systemImage:"folder"){w.perform(.move(dest.dir))}
                            .help(dest.dir.path).dropDestination(for:URL.self){ urls,_ in w.perform(.move(dest.dir),urls);return true }
                    }
                    Button("选择文件夹…"){if let url=w.choose(){w.perform(.move(url))}}
                    Spacer()
                }.padding().frame(minWidth:160,idealWidth:210)
            }
        }.task(id:w.current?.url){
            player.pause(); player.replaceCurrentItem(with:nil); image=nil
            guard let item=w.current else{return}
            if item.video {player.replaceCurrentItem(with:AVPlayerItem(url:item.url))}
            else {
                let loaded = await Task.detached { NSImage(contentsOf:item.url) }.value
                if !Task.isCancelled {image=loaded}
            }
        }.onDisappear{player.pause()}
    }
}
