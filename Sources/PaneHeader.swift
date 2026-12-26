import SwiftUI

struct PaneHeader: View {
    @Bindable var p: Pane
    let w: Workspace
    let index: Int
    let activate: () -> Void
    @AppStorage(Preference.counts) private var showCounts = true
    private let titles = [L("All"), L("Photos"), L("Videos")]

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
                    }.help(LF("Clear search for “%@”",p.query))
                }
                if width >= 410 {
                    Picker(L("Filter"),selection:filter) {
                        ForEach(titles.indices,id:\.self) { i in
                            Text(showCounts && width >= 740 ? "\(titles[i]) \(p.counts[i])" : titles[i]).tag(i)
                        }
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                } else {
                    Menu {
                        Picker(L("Filter"),selection:filter) {
                            ForEach(titles.indices,id:\.self) { i in Text(showCounts ? "\(titles[i]) \(p.counts[i])" : titles[i]).tag(i) }
                        }
                    } label: { Text(titles[p.filter]) }
                    .menuStyle(.borderlessButton).fixedSize().help(L("Filter by photos or videos"))
                }
                if width >= 300 { viewToggle }
                Menu {
                    if width < 360 { navigation; Divider() }
                    if width < 300 { viewToggle }
                    Picker(L("Sort"),selection:$p.sort) {
                        Text(L("Name")).tag(0); Text(L("Date Modified")).tag(1); Text(L("Size")).tag(2)
                    }
                    Button(L("Copy Folder Path")) { PathBar.copy(p.dir.path) }
                    Button(L("Open in Finder")) { NSWorkspace.shared.open(p.dir) }
                    Button(L("Refresh")) { activate(); p.refresh() }
                    Button(L("Paste")) { activate(); w.paste() }
                    if w.count > 1 {
                        Divider()
                        Menu(L("Swap Panes")) {
                            ForEach(0..<w.count,id:\.self) { other in
                                if other != index {
                                    Button("\(other+1) · \(w.panes[other].dir.lastPathComponent)") {
                                        w.swap(index,with:other)
                                    }
                                }
                            }
                        }
                        Button(L("Close Pane")) { w.closePane(index) }
                    }
                } label: { Image(systemName:"ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(L("Sort, paths and pane options"))
            }
            .buttonStyle(.borderless).controlSize(.small)
            .frame(height:36).padding(.horizontal,9)
        }.frame(height:36)
    }

    private var filter: Binding<Int> {
        Binding(get:{ p.filter },set:{ activate(); p.filter = $0 })
    }

    private var viewToggle: some View {
        Button(p.grid ? L("List View") : L("Icon View"),systemImage:p.grid ? "list.bullet":"square.grid.2x2") {
            activate(); p.grid.toggle()
        }.labelStyle(.iconOnly).help(p.grid ? L("List View") : L("Icon View"))
    }

    @ViewBuilder private var navigation: some View {
        Button(L("Back"),systemImage:"chevron.left") {
            activate()
            if let u=p.back.popLast(){p.forward.append(p.dir);p.open(u,history:false)}
        }.disabled(p.back.isEmpty).help(L("Back")).labelStyle(.iconOnly)
        Button(L("Forward"),systemImage:"chevron.right") {
            activate()
            if let u=p.forward.popLast(){p.back.append(p.dir);p.open(u,history:false)}
        }.disabled(p.forward.isEmpty).help(L("Forward")).labelStyle(.iconOnly)
        Button(L("Enclosing Folder"),systemImage:"arrow.up") {
            activate(); p.open(p.dir.deletingLastPathComponent())
        }.disabled(p.dir.path == "/").help(L("Enclosing Folder")).labelStyle(.iconOnly)
    }
}
