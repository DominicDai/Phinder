import SwiftUI

struct PaneHeader: View {
    @Bindable var p: Pane
    let w: Workspace
    let index: Int
    let activate: () -> Void
    @AppStorage(Preference.counts) private var showCounts = true
    private let titles = ["全部", "照片", "视频"]

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            HStack(spacing: width < 400 ? 5 : 9) {
                if width >= 360 {
                    navigation
                    Divider().frame(height: 15)
                }
                if width >= 550 {
                    PathBar(p:p)
                } else {
                    Menu {
                        ForEach(p.breadcrumbs.reversed(), id: \.self) { url in
                            Button(Files.fm.displayName(atPath:url.path)) {
                                activate()
                                if url != p.dir { p.open(url) }
                            }
                        }
                    } label: {
                        HStack(spacing:4) {
                            Image(systemName:"folder.fill").foregroundStyle(w.active == index ? Color.accentColor : .secondary)
                            Text(Files.fm.displayName(atPath:p.dir.path)).fontWeight(.medium)
                                .lineLimit(1).truncationMode(.middle)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.menuStyle(.borderlessButton).help(p.dir.path)
                }
                if !p.query.isEmpty {
                    Button { activate(); p.query = "" } label: {
                        Image(systemName:"magnifyingglass.circle.fill").foregroundStyle(Color.accentColor)
                    }.help("清除搜索「\(p.query)」")
                }
                if width >= 410 {
                    Picker("筛选",selection:filter) {
                        ForEach(titles.indices,id:\.self) { i in
                            Text(showCounts && width >= 740 ? "\(titles[i]) \(p.counts[i])" : titles[i]).tag(i)
                        }
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                } else {
                    Menu {
                        Picker("筛选",selection:filter) {
                            ForEach(titles.indices,id:\.self) { i in Text(showCounts ? "\(titles[i]) \(p.counts[i])" : titles[i]).tag(i) }
                        }
                    } label: { Text(titles[p.filter]) }
                    .menuStyle(.borderlessButton).fixedSize().help("筛选全部、照片或视频")
                }
                if width >= 300 { viewToggle }
                Menu {
                    if width < 360 { navigation; Divider() }
                    if width < 300 { viewToggle }
                    Picker("排序",selection:$p.sort) {
                        Text("名称").tag(0); Text("修改日期").tag(1); Text("大小").tag(2)
                    }
                    Button("复制文件夹路径") { PathBar.copy(p.dir.path) }
                    Button("在访达中打开") { NSWorkspace.shared.open(p.dir) }
                    Button("刷新") { activate(); p.refresh() }
                    Button("粘贴") { activate(); w.paste() }
                    if w.count > 1 {
                        Divider()
                        Menu("交换面板") {
                            ForEach(0..<w.count,id:\.self) { other in
                                if other != index {
                                    Button("\(other+1) · \(w.panes[other].dir.lastPathComponent)") {
                                        w.swap(index,with:other)
                                    }
                                }
                            }
                        }
                        Button("关闭此面板") { w.closePane(index) }
                    }
                } label: { Image(systemName:"ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("排序、路径与面板管理")
            }
            .buttonStyle(.borderless).controlSize(.small)
            .frame(height:36).padding(.horizontal,9)
        }.frame(height:36)
    }

    private var filter: Binding<Int> {
        Binding(get:{ p.filter },set:{ activate(); p.filter = $0 })
    }

    private var viewToggle: some View {
        Button(p.grid ? "切换到列表" : "切换到图标",systemImage:p.grid ? "list.bullet":"square.grid.2x2") {
            activate(); p.grid.toggle()
        }.labelStyle(.iconOnly).help(p.grid ? "切换到列表" : "切换到图标")
    }

    @ViewBuilder private var navigation: some View {
        Button("后退",systemImage:"chevron.left") {
            activate()
            if let u=p.back.popLast(){p.forward.append(p.dir);p.open(u,history:false)}
        }.disabled(p.back.isEmpty).help("后退").labelStyle(.iconOnly)
        Button("前进",systemImage:"chevron.right") {
            activate()
            if let u=p.forward.popLast(){p.back.append(p.dir);p.open(u,history:false)}
        }.disabled(p.forward.isEmpty).help("前进").labelStyle(.iconOnly)
        Button("前往上级文件夹",systemImage:"arrow.up") {
            activate(); p.open(p.dir.deletingLastPathComponent())
        }.disabled(p.dir.path == "/").help("前往上级文件夹").labelStyle(.iconOnly)
    }
}
