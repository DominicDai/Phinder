import SwiftUI
import QuickLook
import AVKit

@main struct Launcher {
    @MainActor static func main() {
        #if SEARCH_TOOLBAR_CHECK
        DispatchQueue.global().asyncAfter(deadline:.now() + 20) { exit(2) }
        #endif
        Language.select(Language.current)
        Phinder.main()
    }
}

@MainActor final class FileOperationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Workspace.busyCount > 0 || Workshop.shared.saving else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("A file operation is in progress. Please quit again when it finishes.")
        alert.addButton(withTitle:L("OK"))
        alert.runModal()
        return .terminateCancel
    }
}

struct Phinder: App {
    @NSApplicationDelegateAdaptor(FileOperationDelegate.self) private var fileOperations
    var body:some Scene {
        WindowGroup(id:"browser",for:UUID.self) { value in
            Desktop(requested:value.wrappedValue).environment(\.locale, Locale(identifier: Language.current))
                .frame(minWidth:870,minHeight:570)
        }.defaultSize(width:1160,height:750)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.presented)
        .commands {
            NewBrowserCommand()
            CommandGroup(replacing: .appInfo) {
                Button(L("About Phinder")) { About.show() }
            }
            CommandGroup(after:.newItem) {
                Button(L("Video Workshop")) { Workshop.shared.open() }
                    .keyboardShortcut("v",modifiers:[.command,.option])
            }
            CommandGroup(replacing: .undoRedo) {}
        }
        Settings { Preferences(canRestart: RestartCheck.canRestart,saveSession:BrowserSession.shared.flush) }
            .windowResizability(.contentSize)
    }
}

@MainActor enum RestartCheck {
    static func canRestart() -> Bool {
        !Workshop.shared.active && Workspace.busyCount == 0 && !NSApp.windows.contains { $0.attachedSheet != nil }
    }
}

private struct NewBrowserCommand: Commands {
    @Environment(\.openWindow) private var open
    var body:some Commands {
        CommandGroup(replacing:.newItem) {
            Button(L("New Window")) { open(id:"browser",value:UUID()) }.keyboardShortcut("n")
        }
    }
}

struct Desktop:View {
    let requested:UUID?
    @Environment(\.openWindow) private var open
    @State private var sessionID:UUID?

    @FocusState private var focus: BrowserFocus?
    @State private var searchOpen = false
    @State private var requestSearchFocus = false
    private var editing: Bool {
        // A native toolbar editor can own the keyboard while SwiftUI reports no focus.
        let searching = searchOpen && (requestSearchFocus || focus == nil || focus == .search)
        return w.renameURL != nil || searching || !prompt.isEmpty
    }
    private func focusFiles() {
        requestSearchFocus = false
        focus = .files(ObjectIdentifier(w.pane))
        if w.pane.query.isEmpty { searchOpen = false }
    }
    private func closeSearch() {
        w.pane.query = ""
        searchOpen = false
        focusFiles()
    }
    @State private var w = Workspace()
    @AppStorage("favorites") private var favorites = ""
    @State private var prompt = ""; @State private var name = ""
    @State private var cloud = [URL]()
    var body:some View {
        @Bindable var w = w
        browserWindow.sheet(item:$w.stampReport) { report in
            StampResults(report:report)
        }
    }
    private var browserContent: some View {
        @Bindable var w = w
        return Group {
            if let sessionID {
                content.background(BrowserWindowReader { window in
                    BrowserSession.shared.attach(window,id:sessionID,layout:w.layout)
                })
            } else { Color.clear }
        }
        .disabled(w.busy)
        .navigationTitle("Phinder")
        .task { cloud = await Task.detached(priority:.utility) { Files.cloudFolders() }.value }
        .toolbar { tools }
        .background {
            if !w.reviewing && !editing {
                HStack {
                    Button(L("Copy")){w.copy(false)}.keyboardShortcut("c")
                    Button(L("Cut")){w.copy(true)}.keyboardShortcut("x")
                    Button(L("Paste")){w.paste()}.keyboardShortcut("v")
                    Button(L("Select All")){w.pane.selected = Set(w.pane.visible.map(\.url))}.keyboardShortcut("a")
                    Button(L("Refresh")){w.pane.refresh()}.keyboardShortcut("r")
                }.opacity(0).frame(width:0,height:0).clipped()
            }
        }
        .quickLookPreview($w.quick, in: w.quick == nil ? [] : w.pane.visible.map(\.url))
    }
    private var browserWindow: some View {
        browserContent
        .onChange(of:w.quick) { _, url in
            if let url {
                if !w.pane.selected.contains(url) { w.pane.selected = [url] }
            } else if !w.reviewing { focusFiles() }
        }
        .onChange(of:ObjectIdentifier(w.pane)) { _, _ in
            w.renameURL=nil
            searchOpen = !w.pane.query.isEmpty
            focusFiles()
        }
        .onChange(of:w.pane.dir) { w.renameURL=nil; if !w.reviewing { focusFiles() } }
        .onChange(of:w.reviewing) { if !w.reviewing { focusFiles() } }
        .onChange(of:prompt) { if prompt.isEmpty { focusFiles() } }
        .alert(prompt,isPresented:Binding(get:{!prompt.isEmpty},set:{if !$0 {prompt=""}})) {
            TextField(L("Name"),text:$name)
            Button(L("Cancel"),role:.cancel){}
            Button(L("OK")){w.perform(.mkdir(name))}
        }
        .alert(L("Notice"),isPresented:Binding(get:{!w.message.isEmpty},set:{if !$0 {w.message=""}})) { Button(L("OK")){} } message:{Text(w.message)}
        .onAppear {
            guard sessionID == nil else { return }
            let saved = BrowserSession.shared.begin(requested) { id in
                DispatchQueue.main.async { open(id:"browser",value:id) }
            }
            if let saved {
                w.restore(saved.layout)
                for pane in w.panes.prefix(w.count) {
                    pane.onRestoreFailure = { [weak w] in w?.message = L("A folder was unavailable. Opened Home instead.") }
                }
            }
            sessionID = saved?.id ?? requested ?? UUID()
            w.panes.prefix(w.count).forEach { $0.loadIfNeeded() }
            focusFiles()
            #if SEARCH_TOOLBAR_CHECK
            Task { await ToolbarSearchChecks.run(query:{ w.pane.query }, editing:{ editing }, open:{ searchOpen }) }
            #endif
        }
        .onChange(of:w.layout) { _,layout in
            if let sessionID { BrowserSession.shared.update(sessionID,layout) }
        }
        .onReceive(NotificationCenter.default.publisher(for:.changedFiles)) { notification in
            Task { await w.refreshAffected(notification) }
        }
        .onChange(of: w.count) { old, new in
            if new < old { w.panes[new..<old].forEach { $0.releaseListing() } }
            if new > old { w.panes[old..<new].forEach { $0.loadIfNeeded() } }
        }
    }
    private var content: some View {
        Group {
            if w.reviewing { Review(w:w) }
            else {
                NavigationSplitView {
                    List {
                        Section(L("Personal")) {
                            ForEach(["","Desktop","Downloads","Documents","Pictures","Movies"],id:\.self) { key in
                                let dir = Files.sidebarDirectory(key)
                                place(dir,["":"house","Desktop":"desktopcomputer","Downloads":"arrow.down.circle","Documents":"doc","Pictures":"photo","Movies":"film"][key]!, title: L(key.isEmpty ? "Home" : key))
                            }
                        }
                        if !cloud.isEmpty {
                            Section(L("Cloud Storage")) {
                                ForEach(cloud,id: \.self) { place($0,"cloud") }
                            }
                        }
                        Section(L("Favorites")) {
                            ForEach(favorites.components(separatedBy:"\n").filter{ !$0.isEmpty },id:\.self) { path in
                                place(URL(fileURLWithPath:path),"star")
                                    .contextMenu { Button(L("Remove from Favorites")){ favorites = favorites.components(separatedBy:"\n").filter{$0 != path}.joined(separator:"\n") } }
                            }
                            let saved = favorites.components(separatedBy:"\n").contains(w.pane.dir.path)
                            Button {
                                favorites += "\n" + w.pane.dir.path
                            } label: {
                                sidebarLabel(saved ? L("Favorited") : L("Add to Favorites"), saved ? "checkmark.circle" : "plus.circle")
                            }
                            .buttonStyle(.plain)
                            .disabled(saved)
                            .help(saved ? L("Already added. Right-click the favorite to remove it.") : L("Add the current folder to Favorites"))
                        }
                        Section(L("Volumes")) {
                            VolumeList(w:w) { place($0,"externaldrive") }
                        }
                    }.listStyle(.sidebar).navigationSplitViewColumnWidth(min:145,ideal:175,max:250)
                } detail: {
                    PaneColumns(count:w.count) { index in
                        panel(index).id(ObjectIdentifier(w.panes[index]))
                    }
                }
            }
        }
    }
    @ViewBuilder private var tools: some View {
            if !w.reviewing {
                Button(L("Open Folder"),systemImage:"folder"){ if let url = w.choose(){ w.pane.open(url) } }.keyboardShortcut("o")
                    .help(L("Open Folder (⌘O)\nChoose a folder for this pane."))
                Menu {
                    ForEach(1...6,id:\.self) { n in
                        Button(n == 1 ? L("1 Pane") : LF("%d Panes",n)) { w.active = min(w.active,n-1); w.count = n }
                            .keyboardShortcut(KeyEquivalent(Character(String(n))))
                    }
                } label: {
                    Label(w.count == 1 ? L("1 Pane") : LF("%d Panes",w.count),
                          systemImage:"square.grid.2x2").labelStyle(.iconOnly)
                }
                    .help(L("Layout (⌘1–⌘6)\nShow one to six folders in this window."))
                Button(L("Review"),systemImage:"rectangle.on.rectangle.angled"){ w.review() }.disabled(w.media.isEmpty)
                    .help(L("Review\nBrowse photos and videos at full size and move picks to an archive folder."))
                Button(L("Quick Look"),systemImage:"eye"){ focusFiles(); w.preview() }.disabled(w.pick.isEmpty)
                    .help(L("Quick Look (Space)\nPreview selected files."))
                Button(L("New Folder"),systemImage:"folder.badge.plus"){ name=L("New Folder"); prompt=name }.keyboardShortcut("n",modifiers:[.command,.shift])
                    .help(L("New Folder (⇧⌘N)\nCreate and name a folder here."))
            }
            let hasVideo = w.pick.contains(where: \.video)
            Button(L("Compress or Merge Videos"),systemImage:"film.stack"){Workshop.shared.open(w)}
                .help(L("Compress or Merge Videos\nChoose quality and compress individually or reorder and merge."))
            Button(L("Rename by Capture Time"),systemImage:"calendar.badge.clock"){w.stamp()}.disabled(!hasVideo)
                .help(L("Rename by Capture Time\nRename selected videos using capture time or file creation time if unavailable."))
            if !w.reviewing {
                Button(L("Move to Trash"),systemImage:"trash"){w.perform(.trash)}.disabled(editing || w.pick.isEmpty || w.busy).keyboardShortcut(.delete)
                    .help(L("Move to Trash (⌘Delete)\nUndo with ⌘Z."))
            }
            Button(L("Undo"),systemImage:"arrow.uturn.backward"){ w.undo() }.disabled(editing || w.changes.isEmpty).keyboardShortcut("z")
                .help(L("Undo (⌘Z)\nUndo the last reversible file operation in this window."))
            if w.busy { ProgressView().controlSize(.small) }
            if !w.reviewing {
                Button(L("Search"), systemImage:"magnifyingglass") {
                    searchOpen = true
                    requestSearchFocus = true
                }.keyboardShortcut("f").help(L("Search This Folder (⌘F)"))
                if searchOpen {
                    FolderSearch(text:Binding(get:{w.pane.query},set:{w.pane.query=$0}),
                                 focus:$focus, requested:$requestSearchFocus, submit:focusFiles, cancel:closeSearch)
                        .frame(width:180).id(ObjectIdentifier(w.pane)).focused($focus,equals:.search)
                }
            }
        }
    private func sidebarLabel(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }

    func place(_ url:URL,_ icon:String, title: String? = nil)->some View {
        Button { w.pane.open(url); focusFiles() } label:{ sidebarLabel(title ?? Files.fm.displayName(atPath:url.path), icon) }.buttonStyle(.plain)
    }
    func panel(_ i:Int)->some View {
        Browser(p:w.panes[i],w:w,index:i,focus:$focus,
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
    let w:Workspace, index:Int
    var focus: FocusState<BrowserFocus?>.Binding
    let activate: () -> Void
    let closeSearch: () -> Void
    @AppStorage(Preference.hover) private var hoverEnabled = true
    @Environment(\.appearsActive) private var windowActive
    private var focusedPane:Bool { windowActive && w.active == index }
    private var selectionColor:Color { focusedPane ? .accentColor : .gray }
    @State private var over = false
    @State private var info: Item?
    @State private var visibleRows = Set<URL>()
    var body:some View {
        let entries = p.visible
        VStack(spacing:0) {
            PaneHeader(p:p,w:w,index:index,activate:activate)
            Divider()
            GeometryReader { viewport in
                files(viewport.size)
            }.overlay {
                if p.loading { DelayedProgress() }
                else if !p.error.isEmpty { Label(p.error,systemImage:"exclamationmark.triangle").font(.callout).foregroundStyle(.secondary).padding(12) }
                else if entries.isEmpty { Text(L("No Items")).font(.callout).foregroundStyle(.secondary) }
            }
            Divider()
            HStack {
                if let item = p.singleItem, item.photo || item.video {
                    MediaStatus(item:item).id(item)
                } else {
                    Text(entries.count == 1 ? L("1 item") : LF("%d items",entries.count)).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength:0)
                    if !p.selected.isEmpty {
                        Text(LF("%d selected",p.selected.count)).font(.caption).foregroundStyle(selectionColor)
                    }
                }
                if p.grid {Slider(value:$p.width,in:72...188).frame(minWidth:55,idealWidth:75,maxWidth:90).controlSize(.small).layoutPriority(-1)}
            }.lineLimit(1).padding(8)
        }.frame(minWidth:PaneSizing.width,maxWidth:.infinity,minHeight:PaneSizing.height,maxHeight:.infinity)
        .background(Color(nsColor:.textBackgroundColor))
        .overlay {
            if over && !w.busy {
                RoundedRectangle(cornerRadius:10,style:.continuous)
                    .fill(Color.accentColor.opacity(0.08))
                    .strokeBorder(Color.accentColor,style:StrokeStyle(lineWidth:2,dash:[6,4]))
                    .padding(5).allowsHitTesting(false)
            }
        }
        .simultaneousGesture(TapGesture().onEnded{ if w.renameURL == nil { activate() } })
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
                }.scrollTargetLayout().padding(8)
                .frame(maxWidth:.infinity,minHeight:size.height,alignment:.top)
                .modifier(Marquee(pane:p,activate:activate))
            }
            .onScrollTargetVisibilityChange(idType:URL.self,threshold:0.99) { visibleRows = Set($0) }
            .focusable().focusEffectDisabled()
            .focused(focus,equals:.files(ObjectIdentifier(p)))
            .onChange(of:p.selected) {
                if w.active == index, let url = w.renameURL, !p.selected.contains(url) { w.renameURL = nil }
            }
            .onKeyPress(.return) {
                guard w.active == index, p.selected.count == 1, let url = p.selected.first, w.renameURL == nil else { return .ignored }
                if !visibleRows.contains(url) { reader.scrollTo(url) }
                w.renameURL = url
                return .handled
            }
            .onChange(of:w.renameURL) { old, new in
                if old != nil && new == nil && w.active == index { activate() }
            }
            .onChange(of:p.loading) {
                if !p.loading, w.active == index, let url = w.revealURL {
                    w.revealURL = nil
                    if p.selected.contains(url) { reader.scrollTo(url) }
                }
            }
            .onKeyPress(.space) {
                guard w.renameURL == nil, w.active == index, !p.selected.isEmpty else {return .ignored}
                w.preview()
                return .handled
            }
            .onKeyPress(.escape) {
                guard w.active == index else {return .ignored}
                if w.renameURL != nil { w.renameURL = nil } else if w.quick != nil { w.quick = nil } else { closeSearch() }
                return .handled
            }
            .onKeyPress(keys:[.leftArrow,.rightArrow,.upArrow,.downArrow]) { key in
                move(key, width:size.width, reader:reader)
            }
        }
    }

    private func move(_ key: KeyPress, width: CGFloat, reader: ScrollViewProxy) -> KeyPress.Result {
        guard w.renameURL == nil, w.active == index, key.modifiers.intersection([.command,.option,.control]).isEmpty else {return .ignored}
        let columns = p.grid ? max(1,Int((width - 8.0)/(CGFloat(p.width) + 8.0))) : 1
        let delta = (key.key == .leftArrow || key.key == .rightArrow) ? 1 : columns
        let backwards = key.key == .leftArrow || key.key == .upArrow
        if let url = p.moveSelection(by:backwards ? -delta : delta) {
            reader.scrollTo(url)
            if w.quick != nil { w.quick = url }
        }
        return .handled
    }

    private func cell(_ item:Item) -> some View {
        let editing = w.active == index && w.renameURL == item.url
        return fileCell(item,editing:editing)
            .allowsHitTesting(!editing)
            .overlay(alignment:p.grid ? .bottom : .center) {
                if editing {
                    RenameField(item:item,w:w)
                        .frame(height:RenameField.height)
                        .padding(.leading,p.grid ? 2 : 34)
                        .padding(.trailing,2)
                }
            }
    }

    private func fileCell(_ item:Item,editing:Bool) -> some View {
        let layout = p.grid ? AnyLayout(VStackLayout(spacing:8)) : AnyLayout(HStackLayout(spacing:8))
        return layout {
            Group {
                if item.video && p.grid && hoverEnabled { VideoHover(item:item) }
                else { Thumbnail(item:item) }
            }.frame(width:p.grid ? p.width*0.86:24,height:p.grid ? p.width*0.65:24)
            Text(item.name).lineLimit(1).truncationMode(.middle).font(.callout).opacity(editing ? 0 : 1)
            if !p.grid { Spacer(); if !item.folder {Text(ByteCountFormatter.string(fromByteCount:Int64(item.size),countStyle:.file)).foregroundStyle(.secondary).font(.caption).opacity(editing ? 0 : 1)} }
        }.padding(5).frame(maxWidth:.infinity)
        .background(p.selected.contains(item.url) ? selectionColor.opacity(0.23) : Color.clear,in:RoundedRectangle(cornerRadius:7))
        .contentShape(Rectangle())
        .onTapGesture(count:2){ w.active=index; if item.folder{p.open(item.url.resolvingSymlinksInPath())}else{ NSWorkspace.shared.open(item.url) } }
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
            Label(p.selected.count > 1 && p.selected.contains(item.url) ? LF("Move %d items",p.selected.count) : item.name, systemImage:"doc.on.doc")
                .padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
        }
        .contextMenu {
            Button(L("Quick Look")){activate();w.quick=item.url}
            Button(L("Get Info")) { info = item }
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(p.batch(for:item.url)) }
            Button(L("Copy Path")) { PathBar.copy(p.batch(for:item.url).map(\.path).joined(separator:"\n")) }
            if !item.folder {
                Menu(L("Open With")) {
                    OpenWithItems(url:item.url) { w.message = $0.localizedDescription }
                }
            }
            Divider()
            Button(L("Rename")){activate();p.selected=[item.url];DispatchQueue.main.async { w.renameURL=item.url }}
            Button(L("Copy")){w.active=index;p.selected=Set(p.batch(for:item.url));w.copy(false)}
            Button(LF("Move to Trash (%d)",p.batch(for:item.url).count)){w.active=index;w.perform(.trash,p.batch(for:item.url))}
        }
    }
}

// Keep Launch Services queries out of the grid's fileCell construction.
private struct OpenWithItems: View {
    let url: URL
    let report: (Error) -> Void

    var body: some View {
        ForEach(NSWorkspace.shared.urlsForApplications(toOpen: url), id: \.self) { app in
            Button(Files.fm.displayName(atPath: app.path)) {
                NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, error in
                    if let error { Task { @MainActor in report(error) } }
                }
            }
        }
    }
}

private struct StampResults: View {
    let report: StampReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment:.leading, spacing:12) {
            Text(L("Rename by Capture Time")).font(.headline)
            Text(LF("Renamed %d · Unchanged %d · Failed %d · Not processed %d",
                    report.changes.count, report.unchanged.count,
                    report.failure == nil ? 0 : 1, report.pending.count))
                .foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment:.leading, spacing:8) {
                    if let failure = report.failure {
                        Label(failure.url.lastPathComponent, systemImage:"exclamationmark.triangle")
                            .foregroundStyle(.red)
                        Text(LF("Stopped after this error: %@", failure.reason))
                    }
                    if !report.pending.isEmpty {
                        Text(L("Not processed")).font(.headline)
                        ForEach(report.pending,id: \.self) { Text($0.lastPathComponent) }
                    }
                    if !report.changes.isEmpty {
                        Text(L("Renamed")).font(.headline)
                        ForEach(report.changes,id: \.current) { change in
                            Text((change.original?.lastPathComponent ?? "") + " → " + change.current.lastPathComponent)
                        }
                    }
                    if !report.unchanged.isEmpty {
                        Text(L("Already named correctly")).font(.headline)
                        ForEach(report.unchanged,id: \.self) { Text($0.lastPathComponent) }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
            }
            HStack {
                if !report.changes.isEmpty {
                    Text(L("Press ⌘Z after closing to undo the renames.")).font(.callout)
                }
                Spacer()
                Button(L("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:520,height:340)
    }
}
