import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable final class Workshop: NSObject, NSWindowDelegate {
    static let hidePreview = Notification.Name("Phinder.hidePreview")
    static let shared = Workshop()
    var urls = [URL]()
    var active = false
    var saving = false
    var notice = ""
    @ObservationIgnored private(set) var window:NSWindow?
    @ObservationIgnored private(set) var preview:NSWindow?
    @ObservationIgnored private var workspace:Workspace?

    func open(_ source:Workspace? = nil) {
        if window == nil {
            let host = makeWindow(L("Video Workshop"),size:CGSize(width:880,height:650),minimum:CGSize(width:780,height:560))
            host.subtitle = L("HEVC · Original resolution")
            host.contentView = NSHostingView(rootView:Export(queue:self))
            window = host
        }
        if let source {
            if !active { workspace = source }
            add(source.pick.filter(\.video).map(\.url))
        }
        window?.makeKeyAndOrderFront(nil)
    }

    @discardableResult func add(_ files:[URL]) -> Bool {
        guard !files.isEmpty else { return false }
        var seen = Set(urls)
        let incoming = files.map(\.standardizedFileURL).filter { url in
            let ext = url.pathExtension.lowercased()
            return url.isFileURL && !url.hasDirectoryPath &&
                (UTType(filenameExtension:ext)?.conforms(to:.movie) == true || ["mkv","avi"].contains(ext)) &&
                seen.insert(url).inserted
        }
        notice = incoming.count == files.count ? "" : L("Skipped duplicates or unsupported files.")
        urls.append(contentsOf:incoming)
        return !incoming.isEmpty
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie] + ["mkv","avi"].compactMap { UTType(filenameExtension:$0) }
        panel.allowsMultipleSelection = true
        guard let window else { return }
        panel.beginSheetModal(for:window) { [weak self] response in
            if response == .OK { self?.add(panel.urls) }
        }
    }

    func present(_ result:Render, finished:@escaping () -> Void) {
        let screen = window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1280,height:800)
        let size = CGSize(width:min(screen.width * 0.81,1440),height:min(screen.height * 0.78,900))
        let host = makeWindow(result.sources.count > 1 ? L("Merged") : result.sources[0].lastPathComponent,
                              size:size,minimum:CGSize(width:720,height:440))
        let owner = workspace ?? Workspace()
        host.contentView = NSHostingView(rootView:OutputPreview(w:owner,r:result,finished:finished))
        host.setFrameOrigin(NSPoint(x:screen.midX-host.frame.width/2,y:screen.midY-host.frame.height/2))
        preview = host
        host.makeKeyAndOrderFront(nil)
    }

    func finishPreview() {
        preview?.orderOut(nil)
        preview?.contentView = nil
        preview = nil
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow(_ title:String,size:CGSize,minimum:CGSize) -> NSWindow {
        let host = NSWindow(contentRect:NSRect(origin:.zero,size:size),
            styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        host.title = title
        host.isReleasedWhenClosed = false
        host.contentMinSize = minimum
        host.delegate = self
        host.tabbingMode = .disallowed
        host.center()
        return host
    }

    func windowShouldClose(_ sender:NSWindow) -> Bool {
        if sender === preview {
            NotificationCenter.default.post(name:Self.hidePreview,object:sender)
            sender.orderOut(nil)
            window?.makeKeyAndOrderFront(nil)
            return false
        }
        if active { sender.orderOut(nil); return false }
        return true
    }

    func windowWillClose(_ notification:Notification) {
        guard let host = notification.object as? NSWindow, host === window else { return }
        window = nil
        workspace = nil
        urls = []
        notice = ""
    }
}
