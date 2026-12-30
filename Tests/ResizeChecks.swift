import SwiftUI

@main struct ResizeChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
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
