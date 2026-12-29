import SwiftUI

struct BrowserRecord: Codable {
    let id: UUID
    var layout: Layout
    var frame: CGRect
    var splits: [[CGFloat]]
}

@MainActor final class BrowserSession: NSObject {
    static let shared = BrowserSession()
    private let key = "browser.session.v1"
    private let defaults: UserDefaults
    private var enabled: Bool { defaults.object(forKey:Preference.reopen) as? Bool ?? true }
    private var records = [BrowserRecord]()
    private var windows = [UUID:NSWindow]()
    private var restoring = Set<UUID>()
    private var pending: Task<Void,Never>?
    private var quitting = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        let center = NotificationCenter.default
        for event in [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                      NSWindow.didBecomeMainNotification, NSWindow.willCloseNotification,
                      NSSplitView.didResizeSubviewsNotification, NSApplication.willTerminateNotification] {
            center.addObserver(self,selector:#selector(changed(_:)),name:event,object:nil)
        }
    }

    func saved() -> [BrowserRecord] {
        guard enabled, let data = defaults.data(forKey:key),
              let values = try? JSONDecoder().decode([BrowserRecord].self,from:data),
              Set(values.map(\.id)).count == values.count else { return [] }
        return values
    }

    // The system creates one unkeyed window. Additional windows use explicit IDs.
    func begin(_ id:UUID?, open:(UUID)->Void) -> BrowserRecord? {
        guard enabled else { return nil }
        if let id { return records.first { $0.id == id } }
        guard windows.isEmpty, restoring.isEmpty else { return nil }
        records = saved()
        restoring = Set(records.map(\.id))
        let first = records.first
        for record in records.dropFirst() { open(record.id) }
        return first
    }

    func attach(_ window:NSWindow, id:UUID, layout:Layout) {
        guard windows[id] !== window else { return }
        windows[id] = window
        window.tabbingMode = .disallowed
        if let record = records.first(where: { $0.id == id }) {
            let screen = NSScreen.screens.first { $0.visibleFrame.contains(CGPoint(x:record.frame.midX,y:record.frame.midY)) } ?? NSScreen.main
            if let screen, record.frame.width >= 870, record.frame.height >= 570 {
                window.setFrame(Self.fit(record.frame,in:screen.visibleFrame),display:true)
            }
            window.contentView?.layoutSubtreeIfNeeded()
            let views = Self.dividers(window.contentView)
            if views.count == record.splits.count {
                for (view,ratios) in zip(views,record.splits) where ratios.count == view.arrangedSubviews.count-1 {
                    for (index,ratio) in ratios.enumerated() where ratio > 0 && ratio < 1 {
                        let length = view.isVertical ? view.bounds.width : view.bounds.height
                        let low = view.minPossiblePositionOfDivider(at:index)
                        let high = view.maxPossiblePositionOfDivider(at:index)
                        if low <= high {
                            view.setPosition(min(high,max(low,ratio * length)),ofDividerAt:index)
                        }
                    }
                }
            }
        } else {
            records.append(BrowserRecord(id:id,layout:layout,frame:window.frame,splits:[]))
        }
        if restoring.remove(id) != nil && restoring.isEmpty, let last = records.last {
            windows[last.id]?.makeKeyAndOrderFront(nil)
        }
        update(id,layout)
    }

    static func fit(_ frame:CGRect,in bounds:CGRect) -> CGRect {
        let width = min(bounds.width,frame.width), height = min(bounds.height,frame.height)
        return CGRect(x:min(max(frame.minX,bounds.minX),bounds.maxX-width),
                      y:min(max(frame.minY,bounds.minY),bounds.maxY-height),width:width,height:height)
    }

    private static func dividers(_ node:NSView?) -> [NSSplitView] {
        guard let node else { return [] }
        var result = [NSSplitView]()
        if let split = node as? NSSplitView, split.arrangedSubviews.count > 1 { result.append(split) }
        if !(node is NSScrollView) {
            for child in node.subviews { result += dividers(child) }
        }
        return result
    }

    func update(_ id:UUID,_ layout:Layout) {
        guard let i = records.firstIndex(where:{$0.id == id}) else { return }
        records[i].layout = Layout(count:layout.count,active:layout.active,panes:Array(layout.panes.prefix(layout.count)))
        schedule()
    }

    @objc private func changed(_ event:Notification) {
        if event.name == NSApplication.willTerminateNotification {
            flush()
            quitting = true
            return
        }
        guard !quitting, let window = (event.object as? NSWindow) ?? (event.object as? NSSplitView)?.window,
              let id = windows.first(where:{$0.value === window})?.key,
              let index = records.firstIndex(where:{$0.id == id}) else { return }
        if event.name == NSWindow.willCloseNotification {
            capture(index,window)
            windows[id] = nil
            if records.count > 1 { records.remove(at:index) }
            flush()
            if windows.isEmpty { records.removeAll() }
        } else if enabled {
            if event.name == NSWindow.didBecomeMainNotification && restoring.isEmpty {
                let front = records.remove(at:index)
                records.append(front)
            }
            schedule()
        }
    }

    private func capture(_ index:Int,_ window:NSWindow) {
        if !window.styleMask.contains(.fullScreen) { records[index].frame = window.frame }
        let splits = Self.dividers(window.contentView)
        if !splits.isEmpty {
            records[index].splits = splits.map { view in
                view.arrangedSubviews.dropLast().map {
                    view.isVertical ? $0.frame.maxX / max(1,view.bounds.width) : $0.frame.maxY / max(1,view.bounds.height)
                }
            }
        }
    }

    private func schedule() {
        guard enabled, restoring.isEmpty, !quitting else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(350)) } catch { return }
            self?.flush()
        }
    }

    func flush() {
        pending?.cancel()
        guard enabled else { defaults.removeObject(forKey:key); return }
        guard !quitting, !records.isEmpty else { return }
        for i in records.indices {
            if let window = windows[records[i].id] { capture(i,window) }
        }
        if let data = try? JSONEncoder().encode(records) { defaults.set(data,forKey:key) }
    }
}

struct BrowserWindowReader: NSViewRepresentable {
    var attach:(NSWindow)->Void
    final class Reader:NSView {
        var attach:((NSWindow)->Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                if let self, let window = self.window { self.attach?(window) }
            }
        }
    }
    func makeNSView(context:Context) -> Reader { let view = Reader(); view.attach = attach; return view }
    func updateNSView(_ view:Reader,context:Context) { view.attach = attach }
}
