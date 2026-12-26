import SwiftUI
import QuickLook
import QuickLookThumbnailing
import AVKit

@main struct Phinder: App {
    var body:some Scene {
        WindowGroup {
            Desktop()
                .frame(minWidth:870,minHeight:570)
        }.defaultSize(width:1160,height:750)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 Phinder") {
                    let style = NSMutableParagraphStyle()
                    style.alignment = .center
                    style.lineSpacing = 5
                    let package = Architecture.package(Bundle.main.executableArchitectures)
                    let info = NSAttributedString(
                        string: "当前运行 · \(Architecture.running)\n安装包 · \(package)",
                        attributes: [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: 12),
                                     .foregroundColor: NSColor.labelColor]
                    )
                    NSApp.orderFrontStandardAboutPanel(options: [.credits: info])
                }
            }
            CommandGroup(replacing: .undoRedo) {}
        }
    }
}

struct Desktop:View {
    @State private var w = Workspace()
    @State private var exportURLs = [URL]()
    @SceneStorage("layout.v2") private var savedLayout: Data?
    @State private var restored = false
    @SceneStorage("paths") private var paths = ""
    @SceneStorage("panels") private var panels = 1
    @AppStorage("favorites") private var favorites = ""
    @State private var prompt = ""; @State private var name = ""
    @State private var creating = false
    var body:some View {
        @Bindable var w = w
        Group {
            if w.reviewing { Review(w:w) }
            else {
                NavigationSplitView {
                    List {
                        Section("个人") {
                            ForEach(["","Desktop","Downloads","Documents","Pictures","Movies"],id:\.self) { key in
                                let dir = Files.fm.homeDirectoryForCurrentUser.appendingPathComponent(key)
                                place(dir,["":"house","Desktop":"desktopcomputer","Downloads":"arrow.down.circle","Documents":"doc","Pictures":"photo","Movies":"film"][key]!)
                            }
                        }
                        Section("收藏") {
                            ForEach(favorites.components(separatedBy:"\n").filter{ !$0.isEmpty },id:\.self) { path in
                                place(URL(fileURLWithPath:path),"star")
                                    .contextMenu { Button("取消收藏"){ favorites = favorites.components(separatedBy:"\n").filter{$0 != path}.joined(separator:"\n") } }
                            }
                            Button("收藏当前目录",systemImage:"star.badge.plus") {
                                if !favorites.components(separatedBy:"\n").contains(w.pane.dir.path) { favorites += "\n"+w.pane.dir.path }
                            }
                        }
                        Section("磁盘") {
                            ForEach(Files.fm.mountedVolumeURLs(includingResourceValuesForKeys:nil,options:.skipHiddenVolumes) ?? [],id:\.self) { place($0,"externaldrive") }
                        }
                    }.listStyle(.sidebar).navigationSplitViewColumnWidth(min:145,ideal:175,max:250)
                } detail: {
                    HSplitView {
                        ForEach(0..<((w.count+1)/2),id:\.self) { col in
                            VSplitView {
                                let first = w.count % 2 == 1 ? max(0,col*2-1) : col*2
                                panel(first).id(ObjectIdentifier(w.panes[first]))
                                if w.count % 2 == 0 || col > 0 { panel(first+1).id(ObjectIdentifier(w.panes[first+1])) }
                            }
                        }
                    }
                }
            }
        }
        .disabled(w.busy)
        .navigationTitle("Phinder")
        .toolbar {
            if !w.reviewing {
                Button("打开文件夹",systemImage:"folder"){ if let url = w.choose(){ w.pane.open(url) } }.keyboardShortcut("o")
                    .help("打开文件夹（⌘O）\n选择一个文件夹，在当前面板中打开。")
                Menu {
                    ForEach(1...6,id:\.self) { n in
                        Button("\(n) 个面板") { w.active = min(w.active,n-1); w.count = n; panels = n }
                            .keyboardShortcut(KeyEquivalent(Character(String(n))))
                    }
                } label:{ Label("\(w.count) 面板",systemImage:"rectangle.split.3x1") }
                    .help("切换布局（⌘1–⌘6）\n在当前窗口中并排查看 1 至 6 个文件夹。")
                Button("选片",systemImage:"rectangle.on.rectangle.angled"){ w.review() }.disabled(w.media.isEmpty)
                    .help("选片\n大图浏览照片和视频，可逐项筛选或移动到归档文件夹。")
                Button("快速查看",systemImage:"eye"){ w.preview() }.keyboardShortcut(.space,modifiers:[])
                    .help("快速查看（空格）\n使用系统快速查看预览选中的文件。")
                Button("新建文件夹",systemImage:"folder.badge.plus"){ ask(true) }.keyboardShortcut("n",modifiers:[.command,.shift])
                    .help("新建文件夹（⇧⌘N）\n在当前目录中创建并命名一个文件夹。")
            }
            Button("视频压缩与合并",systemImage:"film.stack"){exportURLs=w.pick.filter(\.video).map(\.url)}.disabled(!w.pick.contains(where:{$0.video}))
                .help("视频压缩与合并\n选中视频后，选择画质逐段压缩，或调整顺序后合并。")
            Button("按拍摄时间命名",systemImage:"calendar.badge.clock"){w.stamp()}.disabled(!w.pick.contains(where:{$0.video}))
                .help("按拍摄时间命名\n直接按拍摄时间重命名选中的视频，缺失时使用文件创建时间。")
            Button("移入废纸篓",systemImage:"trash"){w.perform(.trash)}.disabled(w.pick.isEmpty || w.busy).keyboardShortcut(.delete)
                .help("移入废纸篓（⌘Delete）\n将选中的项目移到废纸篓，可按 ⌘Z 撤销。")
            Button("撤销",systemImage:"arrow.uturn.backward"){ w.undo() }.disabled(w.changes.isEmpty).keyboardShortcut("z")
                .help("撤销（⌘Z）\n撤销当前窗口中上一次可恢复的文件操作。")
            if w.busy { ProgressView().controlSize(.small) }
        }
        .background {
            if !w.reviewing {
                HStack {
                    Button("复制"){w.copy(false)}.keyboardShortcut("c")
                    Button("剪切"){w.copy(true)}.keyboardShortcut("x")
                    Button("粘贴"){w.paste()}.keyboardShortcut("v")
                    Button("全选"){w.pane.selected = Set(w.pane.visible.map(\.url))}.keyboardShortcut("a")
                    Button("刷新"){w.pane.refresh()}.keyboardShortcut("r")
                }.opacity(0).frame(width:0,height:0).clipped()
            }
        }
        .sheet(isPresented:Binding(get:{!exportURLs.isEmpty},set:{if !$0 {exportURLs=[]}})){Export(w:w,urls:exportURLs)}
        .quickLookPreview($w.quick)
        .alert(prompt,isPresented:Binding(get:{!prompt.isEmpty},set:{if !$0 {prompt=""}})) {
            TextField("名称",text:$name)
            Button("取消",role:.cancel){}
            Button("好"){w.perform(creating ? .mkdir(name) : .rename(name))}
        }
        .alert("操作提示",isPresented:Binding(get:{!w.message.isEmpty},set:{if !$0 {w.message=""}})) { Button("好"){} } message:{Text(w.message)}
        .onAppear {
            guard !restored else { return }
            restored = true
            defer { w.panes.prefix(w.count).forEach { $0.refresh() } }
            if let savedLayout, let layout = try? JSONDecoder().decode(Layout.self, from: savedLayout) {
                w.restore(layout)
                return
            }
            w.count = min(6, max(1, panels))
            for (p,path) in zip(w.panes,paths.components(separatedBy:"\n")) where !path.isEmpty { p.dir = URL(fileURLWithPath:path) }
        }
        .onChange(of: w.layout) { _, layout in
            if restored { savedLayout = try? JSONEncoder().encode(layout) }
        }
        .onReceive(NotificationCenter.default.publisher(for:.changedFiles)){_ in w.panes.prefix(w.count).forEach{$0.refresh()} }
    }
    func place(_ url:URL,_ icon:String)->some View {
        Button { w.pane.open(url) } label:{ Label(Files.fm.displayName(atPath:url.path),systemImage:icon) }.buttonStyle(.plain)
    }
    func ask(_ create:Bool) { creating=create; name = create ? "新建文件夹" : w.pick.first?.name ?? ""; prompt = create ? "新建文件夹" : "重命名" }
    func panel(_ i:Int)->some View {
        Browser(p:w.panes[i],w:w,index:i,rename:{ask(false)})
    }
}

struct Browser:View {
    @Bindable var p:Pane
    let w:Workspace, index:Int, rename:()->Void
    @State private var over = false
    @State private var info: Item?
    var body:some View {
        let entries = p.visible
        VStack(spacing:0) {
            HStack(spacing:8) {
                Button("",systemImage:"chevron.left"){if let u=p.back.popLast(){p.forward.append(p.dir);p.open(u,history:false)}}.disabled(p.back.isEmpty).help("后退")
                Button("",systemImage:"chevron.right"){if let u=p.forward.popLast(){p.back.append(p.dir);p.open(u,history:false)}}.disabled(p.forward.isEmpty).help("前进")
                Button("",systemImage:"arrow.up"){p.open(p.dir.deletingLastPathComponent())}.help("前往上级文件夹")
                Image(systemName: "folder.fill").foregroundStyle(w.active == index ? Color.accentColor : .secondary)
                Text(Files.fm.displayName(atPath:p.dir.path)).fontWeight(.semibold).lineLimit(1).help(p.dir.path)
                Spacer()
                Button("",systemImage:p.grid ? "list.bullet":"square.grid.2x2"){p.grid.toggle()}.help(p.grid ? "切换到列表" : "切换到图标")
                Menu {
                    Picker("排序",selection:$p.sort){Text("名称").tag(0); Text("修改日期").tag(1);Text("大小").tag(2)}
                    Button("复制文件夹路径") { PathBar.copy(p.dir.path) }
                    Button("在访达中打开") { NSWorkspace.shared.open(p.dir) }
                    Button("刷新"){p.refresh()}
                    if w.count > 1 {
                        Menu("交换面板") {
                            ForEach(0..<w.count, id: \.self) { other in
                                if other != index {
                                    Button("\(other+1) · \(w.panes[other].dir.lastPathComponent)") {
                                        w.swap(index, with: other)
                                    }
                                }
                            }
                        }
                        Button("关闭此面板") { w.closePane(index) }
                    }
                    Button("粘贴"){w.active=index;w.paste()}
                } label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).fixedSize().help("排序、路径与面板管理")
            }.buttonStyle(.borderless).padding(10)
            PathBar(p: p).padding(.horizontal, 10).padding(.bottom, 7)
            HStack {
                Picker("",selection:$p.filter){Text("全部").tag(0);Text("照片").tag(1);Text("视频").tag(2)}.pickerStyle(.segmented).fixedSize()
                TextField("搜索",text:$p.query).textFieldStyle(.roundedBorder)
            }.padding(.horizontal,8).padding(.bottom,8)
            Divider()
            GeometryReader { viewport in
                ScrollView {
                    LazyVGrid(columns:p.grid ? [GridItem(.adaptive(minimum:p.width))] : [GridItem(.flexible())],spacing:5) {
                        ForEach(entries){ item in cell(item) }
                    }.padding(8)
                    .frame(maxWidth:.infinity,minHeight:viewport.size.height,alignment:.top)
                    .modifier(Marquee(pane:p) { w.active=index })
                }
            }.overlay {
                if p.loading { ProgressView() }
                else if !p.error.isEmpty { Text(p.error).padding() }
                else if entries.isEmpty { Text("没有项目").foregroundStyle(.secondary) }
            }
            Divider()
            HStack {
                Text("\(entries.count) 项").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !p.selected.isEmpty {
                    Text("选中 \(p.selected.count)").font(.caption).foregroundStyle(Color.accentColor)
                }
                if p.grid {Slider(value:$p.width,in:72...188).frame(width:90).controlSize(.small)}
            }.padding(8)
        }.frame(minWidth:218,maxWidth:.infinity,minHeight:185,maxHeight:.infinity)
        .background(Color(nsColor:.textBackgroundColor))
        .overlay(Rectangle().stroke(Color.accentColor,lineWidth:over ? 5 : (w.active==index ? 2 : 0)).allowsHitTesting(false))
        .simultaneousGesture(TapGesture().onEnded{w.active=index})
        .dropDestination(for:FileDrag.self) { payload, _ in
            let urls = payload.flatMap(\.urls)
            guard !w.busy, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            w.perform(.move(p.dir),urls)
            return true
        } isTargeted:{over=$0}
        .onAppear{if !p.loading {p.refresh()}}
        .sheet(item:$info) { FileDetails(item:$0) }
        .onChange(of:p.filter){p.selected=[];p.anchor=nil}
        .onChange(of:p.query){p.selected=[];p.anchor=nil}
    }
    func cell(_ item:Item)->some View {
        let layout = p.grid ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            Thumbnail(url:item.url).frame(width:p.grid ? p.width*0.86:24,height:p.grid ? p.width*0.65:24)
            Text(item.name).lineLimit(1).truncationMode(.middle).font(.callout)
            if !p.grid { Spacer(); if !item.folder {Text(ByteCountFormatter.string(fromByteCount:Int64(item.size),countStyle:.file)).foregroundStyle(.secondary).font(.caption)} }
        }.padding(5).frame(maxWidth:.infinity)
        .background(p.selected.contains(item.url) ? Color.accentColor.opacity(0.23) : Color.clear,in:RoundedRectangle(cornerRadius:7))
        .contentShape(Rectangle())
        .onTapGesture(count:2){ w.active=index; if item.folder{p.open(item.url)}else{ NSWorkspace.shared.open(item.url) } }
        .simultaneousGesture(TapGesture().onEnded {
            w.active=index
            p.select(item.url, modifiers:NSEvent.modifierFlags)
        })
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key:CellBounds.self, value:[item.url:geometry.frame(in:.named(ObjectIdentifier(p)))])
            }
        }
        .draggable(FileDrag(urls:p.batch(for:item.url))) {
            Label(p.selected.count > 1 && p.selected.contains(item.url) ? "移动 \(p.selected.count) 项" : item.name, systemImage:"doc.on.doc")
                .padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
        }
        .contextMenu {
            Button("快速查看"){w.quick=item.url}
            Button("显示简介") { info = item }
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting(p.batch(for:item.url)) }
            Button("复制路径") { PathBar.copy(p.batch(for:item.url).map(\.path).joined(separator:"\n")) }
            if !item.folder {
                Menu("打开方式") {
                    ForEach(NSWorkspace.shared.urlsForApplications(toOpen:item.url), id: \.self) { app in
                        Button(Files.fm.displayName(atPath:app.path)) {
                            NSWorkspace.shared.open([item.url], withApplicationAt:app, configuration:.init()) { _, error in
                                if let error { Task { @MainActor in w.message = error.localizedDescription } }
                            }
                        }
                    }
                }
            }
            Divider()
            Button("重命名"){w.active=index;p.selected=[item.url];rename()}
            Button("复制"){w.active=index;p.selected=Set(p.batch(for:item.url));w.copy(false)}
            Button("移入废纸篓（\(p.batch(for:item.url).count) 项）"){w.active=index;w.perform(.trash,p.batch(for:item.url))}
        }
    }
}

struct Thumbnail:View {
    let url:URL
    @State private var image:NSImage?
    var body:some View {
        Image(nsImage:image ?? NSWorkspace.shared.icon(forFile:url.path)).resizable().scaledToFit()
            .task(id:url) {
                let request = QLThumbnailGenerator.Request(fileAt:url,size:CGSize(width:300,height:240),scale:1,representationTypes:.all)
                let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:request)
                if !Task.isCancelled {image = result?.nsImage}
            }
    }
}
