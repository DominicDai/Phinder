import SwiftUI
import QuickLook
import AVKit

@main struct Phinder: App {
    var body:some Scene {
        WindowGroup {
            Desktop()
                .frame(minWidth:870,minHeight:570)
        }.defaultSize(width:1160,height:750)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 Phinder") { About.show() }
            }
            CommandGroup(replacing: .undoRedo) {}
        }
        Settings { Preferences() }
    }
}

enum BrowserFocus: Hashable {
    case files(ObjectIdentifier)
    case search
}

struct Desktop:View {
    @FocusState private var focus: BrowserFocus?
    @State private var searchOpen = false
    private var editing: Bool { focus == .search || !prompt.isEmpty }
    private func focusFiles() {
        focus = .files(ObjectIdentifier(w.pane))
        if w.pane.query.isEmpty { searchOpen = false }
    }
    private func closeSearch() {
        w.pane.query = ""
        searchOpen = false
        focusFiles()
    }
    @State private var w = Workspace()
    @AppStorage(Preference.quality) private var defaultQuality = CompressionQuality.balanced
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
                            let saved = favorites.components(separatedBy:"\n").contains(w.pane.dir.path)
                            Button {
                                favorites += "\n" + w.pane.dir.path
                            } label: {
                                sidebarLabel(saved ? "已收藏" : "收藏当前目录", saved ? "checkmark.circle" : "plus.circle")
                            }
                            .buttonStyle(.plain)
                            .disabled(saved)
                            .help(saved ? "当前文件夹已收藏，右键点击收藏项可移除" : "将当前文件夹添加到收藏")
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
                Button("快速查看",systemImage:"eye"){ focusFiles(); w.preview() }.disabled(w.pick.isEmpty)
                    .help("快速查看（空格）\n使用系统快速查看预览选中的文件。")
                Button("新建文件夹",systemImage:"folder.badge.plus"){ ask(true) }.keyboardShortcut("n",modifiers:[.command,.shift])
                    .help("新建文件夹（⇧⌘N）\n在当前目录中创建并命名一个文件夹。")
            }
            Button("视频压缩与合并",systemImage:"film.stack"){exportURLs=w.pick.filter(\.video).map(\.url)}.disabled(!w.pick.contains(where:{$0.video}))
                .help("视频压缩与合并\n选中视频后，选择画质逐段压缩，或调整顺序后合并。")
            Button("按拍摄时间命名",systemImage:"calendar.badge.clock"){w.stamp()}.disabled(!w.pick.contains(where:{$0.video}))
                .help("按拍摄时间命名\n直接按拍摄时间重命名选中的视频，缺失时使用文件创建时间。")
            Button("移入废纸篓",systemImage:"trash"){w.perform(.trash)}.disabled(editing || w.pick.isEmpty || w.busy).keyboardShortcut(.delete)
                .help("移入废纸篓（⌘Delete）\n将选中的项目移到废纸篓，可按 ⌘Z 撤销。")
            Button("撤销",systemImage:"arrow.uturn.backward"){ w.undo() }.disabled(editing || w.changes.isEmpty).keyboardShortcut("z")
                .help("撤销（⌘Z）\n撤销当前窗口中上一次可恢复的文件操作。")
            if w.busy { ProgressView().controlSize(.small) }
            if !w.reviewing {
                Button("搜索", systemImage:"magnifyingglass") {
                    searchOpen = true
                    focus = .search
                }.keyboardShortcut("f").help("搜索当前文件夹（⌘F）")
                if searchOpen {
                    HStack(spacing:4) {
                        TextField("搜索当前文件夹", text:Binding(get:{w.pane.query},set:{w.pane.query=$0}))
                            .textFieldStyle(.roundedBorder).frame(width:165)
                            .focused($focus,equals:.search)
                            .onAppear { focus = .search }
                            .onSubmit { focusFiles() }
                            .onExitCommand { closeSearch() }
                        Button("关闭搜索",systemImage:"xmark.circle.fill") { closeSearch() }
                            .buttonStyle(.plain).labelStyle(.iconOnly).help("清除并关闭搜索（Esc）")
                    }
                }
            }
        }
        .background {
            if !w.reviewing && !editing {
                HStack {
                    Button("复制"){w.copy(false)}.keyboardShortcut("c")
                    Button("剪切"){w.copy(true)}.keyboardShortcut("x")
                    Button("粘贴"){w.paste()}.keyboardShortcut("v")
                    Button("全选"){w.pane.selected = Set(w.pane.visible.map(\.url))}.keyboardShortcut("a")
                    Button("刷新"){w.pane.refresh()}.keyboardShortcut("r")
                }.opacity(0).frame(width:0,height:0).clipped()
            }
        }
        .sheet(isPresented:Binding(get:{!exportURLs.isEmpty},set:{if !$0 {exportURLs=[]}})){Export(w:w,urls:exportURLs,quality:defaultQuality.rawValue)}
        .quickLookPreview($w.quick, in: w.quick == nil ? [] : w.pane.visible.map(\.url))
        .onChange(of:w.quick) { _, url in
            if let url {
                if !w.pane.selected.contains(url) { w.pane.selected = [url] }
            } else if !w.reviewing { focusFiles() }
        }
        .onChange(of:ObjectIdentifier(w.pane)) { _, _ in
            searchOpen = !w.pane.query.isEmpty
            focusFiles()
        }
        .onChange(of:w.pane.dir) { if !w.reviewing { focusFiles() } }
        .onChange(of:w.reviewing) { if !w.reviewing { focusFiles() } }
        .onChange(of:prompt) { if prompt.isEmpty { focusFiles() } }
        .alert(prompt,isPresented:Binding(get:{!prompt.isEmpty},set:{if !$0 {prompt=""}})) {
            TextField("名称",text:$name)
            Button("取消",role:.cancel){}
            Button("好"){w.perform(creating ? .mkdir(name) : .rename(name))}
        }
        .alert("操作提示",isPresented:Binding(get:{!w.message.isEmpty},set:{if !$0 {w.message=""}})) { Button("好"){} } message:{Text(w.message)}
        .onAppear {
            guard !restored else { return }
            restored = true
            defer { w.panes.prefix(w.count).forEach { $0.loadIfNeeded() }; focusFiles() }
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
        .onReceive(NotificationCenter.default.publisher(for:.changedFiles)) { _ in
            w.panes.prefix(w.count).forEach { $0.refresh() }
        }
        .onChange(of: w.count) { old, new in
            if new < old { w.panes[new..<old].forEach { $0.releaseListing() } }
            if new > old { w.panes[old..<new].forEach { $0.loadIfNeeded() } }
        }
    }
    private func sidebarLabel(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }

    func place(_ url:URL,_ icon:String)->some View {
        Button { w.pane.open(url); focusFiles() } label:{ sidebarLabel(Files.fm.displayName(atPath:url.path), icon) }.buttonStyle(.plain)
    }
    func ask(_ create:Bool) { creating=create; name = create ? "新建文件夹" : w.pick.first?.name ?? ""; prompt = create ? "新建文件夹" : "重命名" }
    func panel(_ i:Int)->some View {
        Browser(p:w.panes[i],w:w,index:i,rename:{ask(false)},focus:$focus,
                activate:{ w.active=i; focusFiles() },closeSearch:closeSearch)
    }
}

private struct DelayedProgress: View {
    @State private var visible = false
    var body: some View {
        Color.clear.allowsHitTesting(false)
            .overlay { if visible { ProgressView().controlSize(.small) } }
            .task {
                do { try await Task.sleep(for: .milliseconds(180)); visible = true }
                catch { return }
            }
    }
}

struct Browser:View {
    @Bindable var p:Pane
    let w:Workspace, index:Int, rename:()->Void
    var focus: FocusState<BrowserFocus?>.Binding
    let activate: () -> Void
    let closeSearch: () -> Void
    @AppStorage(Preference.hover) private var hoverEnabled = true
    @State private var over = false
    @State private var info: Item?
    var body:some View {
        let entries = p.visible
        VStack(spacing:0) {
            PaneHeader(p:p,w:w,index:index,activate:activate)
            Divider()
            GeometryReader { viewport in
                files(viewport.size)
            }.overlay {
                if p.loading { DelayedProgress() }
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
        .simultaneousGesture(TapGesture().onEnded{activate()})
        .dropDestination(for:FileDrag.self) { payload, _ in
            let urls = payload.flatMap(\.urls)
            guard !w.busy, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            w.perform(.move(p.dir),urls)
            return true
        } isTargeted:{over=$0}
        .onAppear { p.loadIfNeeded() }
        .sheet(item:$info) { FileDetails(item:$0) }
    }
    private func files(_ size: CGSize) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(columns:p.grid ? [GridItem(.adaptive(minimum:p.width))] : [GridItem(.flexible())],spacing:5) {
                    ForEach(p.visible){ item in cell(item) }
                }.padding(8)
                .frame(maxWidth:.infinity,minHeight:size.height,alignment:.top)
                .modifier(Marquee(pane:p,activate:activate))
            }
            .focusable().focusEffectDisabled()
            .focused(focus,equals:.files(ObjectIdentifier(p)))
            .onKeyPress(.space) {
                guard w.active == index, !p.selected.isEmpty else {return .ignored}
                w.preview()
                return .handled
            }
            .onKeyPress(.escape) {
                guard w.active == index else {return .ignored}
                if w.quick != nil { w.quick = nil } else { closeSearch() }
                return .handled
            }
            .onKeyPress(keys:[.leftArrow,.rightArrow,.upArrow,.downArrow]) { key in
                move(key, width:size.width, reader:reader)
            }
        }
    }

    private func move(_ key: KeyPress, width: CGFloat, reader: ScrollViewProxy) -> KeyPress.Result {
        guard w.active == index, key.modifiers.intersection([.command,.option,.control]).isEmpty else {return .ignored}
        let columns = p.grid ? max(1,Int((width - 8.0)/(CGFloat(p.width) + 8.0))) : 1
        let delta = (key.key == .leftArrow || key.key == .rightArrow) ? 1 : columns
        let backwards = key.key == .leftArrow || key.key == .upArrow
        if let url = p.moveSelection(by:backwards ? -delta : delta) {
            reader.scrollTo(url)
            if w.quick != nil { w.quick = url }
        }
        return .handled
    }

    func cell(_ item:Item)->some View {
        let layout = p.grid ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            Group {
                if item.video && p.grid && hoverEnabled { VideoHover(item:item) }
                else { Thumbnail(item:item) }
            }.frame(width:p.grid ? p.width*0.86:24,height:p.grid ? p.width*0.65:24)
            Text(item.name).lineLimit(1).truncationMode(.middle).font(.callout)
            if !p.grid { Spacer(); if !item.folder {Text(ByteCountFormatter.string(fromByteCount:Int64(item.size),countStyle:.file)).foregroundStyle(.secondary).font(.caption)} }
        }.padding(5).frame(maxWidth:.infinity)
        .background(p.selected.contains(item.url) ? Color.accentColor.opacity(0.23) : Color.clear,in:RoundedRectangle(cornerRadius:7))
        .contentShape(Rectangle())
        .onTapGesture(count:2){ w.active=index; if item.folder{p.open(item.url)}else{ NSWorkspace.shared.open(item.url) } }
        .simultaneousGesture(TapGesture().onEnded {
            activate()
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
            Button("快速查看"){activate();w.quick=item.url}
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
