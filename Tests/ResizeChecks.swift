import SwiftUI

@main struct ResizeChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        for count in 1...6 {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1400,height:720),
                                  styleMask:[.titled,.resizable],backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: HStack(spacing:0) {
                Color.clear.frame(width:183)
                PaneColumns(count:count) { _ in
                    Color.clear.frame(minWidth:PaneSizing.width,minHeight:PaneSizing.height)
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
            window.close()
            print("PASS resize with \(count) panes")
        }
    }
}
