import SwiftUI

struct PaneSettings: Codable, Equatable {
    let dir: URL
    let grid: Bool
    let width: Double
    let sort: Int
    let filter: Int

    @MainActor init(_ pane: Pane) {
        dir = pane.dir
        grid = pane.grid
        width = pane.width
        sort = pane.sort
        filter = pane.filter
    }
}

struct Layout: Codable, Equatable {
    let count: Int
    let active: Int
    let panes: [PaneSettings]
}

extension Workspace {
    var layout: Layout {
        Layout(count: count, active: active, panes: panes.map { PaneSettings($0) })
    }

    func restore(_ saved: Layout) {
        count = min(6, max(1, saved.count))
        active = min(count - 1, max(0, saved.active))
        for (pane, state) in zip(panes, saved.panes) where state.dir.isFileURL {
            pane.dir = state.dir.navigationDirectory
            pane.grid = state.grid
            pane.width = min(188, max(72, state.width))
            pane.sort = (0...2).contains(state.sort) ? state.sort : 0
            pane.filter = (0...2).contains(state.filter) ? state.filter : 0
        }
    }

    func closePane(_ index: Int) {
        guard count > 1, (0..<count).contains(index) else { return }
        // Keep the closed folder available when expanding the layout again.
        let hidden = panes.remove(at: index)
        count -= 1
        panes.insert(hidden, at: count)
        if active > index { active -= 1 }
        active = min(active, count - 1)
    }

    func swap(_ index: Int, with other: Int) {
        guard (0..<count).contains(index), (0..<count).contains(other) else { return }
        let focused = pane
        panes.swapAt(index, other)
        active = panes.firstIndex { $0 === focused } ?? 0
    }
}

extension Pane {
    func moveSelection(by delta: Int) -> URL? {
        guard !visible.isEmpty else { return nil }
        let current = selected.compactMap { row(for:$0) }.min()
        let next = current.map { min(visible.count - 1, max(0, $0 + delta)) } ?? 0
        let url = visible[next].url
        select(url, modifiers: [])
        return url
    }

    func select(_ url: URL, modifiers: NSEvent.ModifierFlags) {
        let additive = modifiers.contains(.command)
        if modifiers.contains(.shift), let anchor,
           let start = row(for:anchor),
           let end = row(for:url) {
            let range = Set(visible[min(start,end)...max(start,end)].map(\.url))
            selected = additive ? selected.union(range) : range
        } else {
            anchor = url
            if additive { selected.formSymmetricDifference([url]) }
            else { selected = [url] }
        }
    }

    var breadcrumbs: [URL] {
        var result = [dir.navigationDirectory]
        while let url = result.last, url.path != "/" {
            let parent = url.deletingLastPathComponent()
            // Some malformed file URLs grow by "../" instead of reaching root.
            guard parent.path.utf8.count < url.path.utf8.count else { break }
            result.append(parent)
        }
        return result.reversed()
    }

    func batch(for url: URL) -> [URL] {
        guard selected.count > 1, selected.contains(url) else { return [url] }
        return visible.compactMap { selected.contains($0.url) ? $0.url : nil }
    }
}

// Keep a previously dragged split's ideal size out of NavigationSplitView's
// minimum size calculation. Reserve space for every sibling, even on restore.
struct PaneColumns<Panel: View>: View {
    let count: Int
    @ViewBuilder let panel: (Int) -> Panel
    private var columns: Int { (count + 1) / 2 }

    @State private var heldSize: CGSize?

    var body: some View {
        Color(nsColor:.textBackgroundColor)
            .overlay(alignment:.topLeading) {
                panes.frame(width:heldSize?.width,height:heldSize?.height)
            }
            .clipped()
            .background(ZoomObserver { heldSize = $0 })
            .frame(minWidth:PaneSizing.reserved(columns) - (count == 1 ? 1 : 0),
                   minHeight:count == 1 ? PaneSizing.height : 2 * PaneSizing.height + 2)
    }

    @ViewBuilder private var panes: some View {
        if count == 1 {
            panel(0)
        } else {
            // A new arrangement needs fresh divider positions.
            split.id(count)
        }
    }

    private var split: some View {
        GeometryReader { area in
            HSplitView {
                ForEach(0..<columns, id: \.self) { col in
                    VSplitView {
                        let first = max(0, col * 2 - count % 2)
                        panel(first)
                        if count.isMultiple(of: 2) || col > 0 { panel(first + 1) }
                    }
                    .frame(minWidth: PaneSizing.width,
                           maxWidth: .infinity)
                }
            }
            // Native split views extend under adjacent window chrome when flush
            // with the safe area. Separate only those edges by one point.
            .padding(.leading, area.safeAreaInsets.leading > 0 ? 1 : 0)
            .padding(.top, area.safeAreaInsets.top > 0 ? 1 : 0)
            .frame(width: area.size.width, height: area.size.height)
        }
        .frame(minWidth: PaneSizing.reserved(columns) - 1)
    }
}

enum PaneSizing {
    static let width: CGFloat = 218
    static let height: CGFloat = 185
    static func reserved(_ columns: Int) -> CGFloat { CGFloat(columns) * (width + 1) }
}

// AppKit brackets the whole native zoom with live-resize callbacks.
// Keep the existing view hierarchy (scroll position, focus and selection)
// and give it the final bounds once, without delaying mouse-driven resizing.
private struct ZoomObserver: NSViewRepresentable {
    let update: (CGSize?) -> Void
    final class Observer: NSView {
        var update: ((CGSize?) -> Void)?
        override func viewWillStartLiveResize() {
            super.viewWillStartLiveResize()
            if NSEvent.pressedMouseButtons == 0 && bounds.width > 0 && bounds.height > 0 {
                update?(bounds.size)
            }
        }
        override func viewDidEndLiveResize() {
            super.viewDidEndLiveResize()
            update?(nil)
        }
    }
    func makeNSView(context:Context) -> Observer { Observer() }
    func updateNSView(_ view:Observer, context:Context) { view.update = update }
}
