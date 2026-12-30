import SwiftUI

@main struct ResizeChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        try await SwitchChecks.run()
        for count in 1...6 {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1400,height:720),
                                  styleMask:[.titled,.resizable],backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            var firstWidth: CGFloat = 0
            let host = NSHostingView(rootView: HStack(spacing:0) {
                Color.clear.frame(width:183)
                PaneColumns(count:count) { index in
                    Color.clear.frame(minWidth:PaneSizing.width,minHeight:PaneSizing.height)
                        .onGeometryChange(for:CGFloat.self) { $0.size.width } action: { width in
                            if index == 0 { firstWidth = width }
                        }
                }
            })
            window.contentView = host

            func all(_ node:NSView) -> [NSSplitView] {
                let current = (node as? NSSplitView).map { [$0] } ?? []
                return current + node.subviews.flatMap { all($0) }
            }
            for width in [1400,870,1100,870] {
                window.setContentSize(NSSize(width:width,height:570))
                try await Task.sleep(for:.milliseconds(80))
                host.layoutSubtreeIfNeeded()
                let views = all(host).filter { $0.isVertical && $0.arrangedSubviews.count > 1 }
                precondition(host.bounds.width == CGFloat(width))
                precondition(views.count == (count >= 3 ? 1 : 0))
                if let inner = views.last {
                    let columns = inner.arrangedSubviews
                    precondition(columns.count == (count+1)/2)
                    precondition(columns.allSatisfy { $0.frame.width >= PaneSizing.width })
                    precondition(abs(columns.last!.frame.maxX - (CGFloat(width)-183)) <= 1)
                }
                let rows = all(host).filter { !$0.isVertical && $0.arrangedSubviews.count == 2 }
                precondition(rows.count == count/2)
                for row in rows {
                    precondition(row.arrangedSubviews.allSatisfy { $0.frame.height >= PaneSizing.height })
                }
                if width == 1400, count >= 3, let inner = views.last {
                    inner.setPosition(820,ofDividerAt:0)
                }
            }
            if count == 1 || count == 3 {
                window.orderBack(nil)
                for _ in 0..<2 {
                    window.zoom(nil)
                    try await Task.sleep(for:.milliseconds(600))
                    host.layoutSubtreeIfNeeded()
                    let room = host.bounds.width - 183
                    if count == 1 { precondition(abs(firstWidth-room) <= 1) }
                    if count == 3 {
                        let columns = all(host).first { $0.isVertical && $0.arrangedSubviews.count == 2 }!
                        precondition(abs(columns.bounds.width-room) <= 1)
                        precondition(abs(columns.arrangedSubviews.last!.frame.maxX-room) <= 1)
                    }
                }
            }
            window.close()
            print("PASS resize with \(count) panes")
        }
    }
}

private final class Marker:NSView { var index = 0 }
private struct Probe:NSViewRepresentable {
    let index:Int
    func makeNSView(context:Context)->Marker { Marker() }
    func updateNSView(_ view:Marker, context:Context) { view.index = index }
}
@Observable private final class StateModel { var count = 1 }
private struct SwitchChecks {
    @MainActor static func run() async throws {
        let model = StateModel()
        let host = NSHostingView(rootView:NavigationSplitView {
            List { Text("Folder") }.navigationSplitViewColumnWidth(min:145,ideal:175,max:250)
        } detail: {
            Detail(model:model)
        }.toolbar { Button("Test") {} })
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1042,height:624),styleMask:[.titled,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        func markers(_ v:NSView)->[Marker] {
            if let m = v as? Marker { return [m] }
            return v.subviews.flatMap { markers($0) }
        }
        for count in [1,2,3,4,5,6,5,4,3,2,1] {
            model.count = count
            try await Task.sleep(for:.milliseconds(300))
            host.layoutSubtreeIfNeeded()
            let probes = markers(host)
            let bounds = probes.first { $0.index == -1 }!
            let detail = bounds.convert(bounds.bounds,to:nil)
            let panels = probes.filter { $0.index >= 0 }
            precondition(Set(panels.map(\.index)) == Set(0..<count))
            for panel in panels {
                let frame = panel.convert(panel.bounds,to:nil)
                precondition(detail.contains(frame), "Pane outside detail: \(frame) vs \(detail)")
                let columns = (count+1)/2
                let rows = count % 2 == 1 && panel.index == 0 ? 1 : 2
                precondition(abs(frame.width - detail.width / CGFloat(columns)) <= 2)
                precondition(abs(frame.height - detail.height / CGFloat(rows)) <= 2)
            }
        }
        print("PASS pane transitions with sidebar and toolbar")
        window.close()
    }
}
private struct Detail:View {
    let model:StateModel
    var body:some View {
        PaneColumns(count:model.count) { i in
            Color.clear.frame(minWidth:PaneSizing.width,minHeight:PaneSizing.height).overlay(Probe(index:i))
        }.overlay(Probe(index:-1))
    }
}
