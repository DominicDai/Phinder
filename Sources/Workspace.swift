import SwiftUI
import AVFoundation

@MainActor @Observable final class Pane: Identifiable {
    var dir: URL
    var back = [URL](); var forward = [URL]()
    var items = [Item]() { didSet { rebuild() } }
    var selected = Set<URL>()
    var anchor: URL?
    var filter = 0 { didSet { rebuild() } }
    var sort = 0 { didSet { rebuild() } }
    var grid = true; var loading = false
    var width = 116.0
    var query = "" { didSet { rebuild() } }
    var error = ""
    var generation = UUID()
    init(_ url:URL) { dir = url }
    private(set) var visible = [Item]()
    private func rebuild() {
        let subset = items.filter { item in
            (query.isEmpty || item.name.localizedCaseInsensitiveContains(query)) &&
            (filter == 0 || (filter == 1 ? item.photo : item.video))
        }
        visible = subset.sorted { a,b in
            if a.folder != b.folder { return a.folder }
            if sort == 1 && a.date != b.date { return a.date > b.date }
            if sort == 2 && a.size != b.size { return a.size > b.size }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
    func open(_ url:URL, history:Bool = true) {
        if history && dir != url { back.append(dir); forward.removeAll() }
        dir = url; anchor = nil; items = []; selected = []; query = ""; filter = 0
        refresh()
    }
    func refresh() {
        let url = dir, key = UUID()
        generation = key; loading = true
        Task {
            let result = await Task.detached { Result { try Item.scan(url) } }.value
            guard generation == key else { return }
            loading = false
            do {
                items = try result.get()
                selected.formIntersection(items.map(\.url))
                error = ""
            } catch { self.error = error.localizedDescription; items = []; selected = [] }
        }
    }
}

extension Notification.Name { static let changedFiles = Notification.Name("phinder.changed") }
enum Action { case trash, move(URL), copy(URL), rename(String), mkdir(String) }

@MainActor @Observable final class Workspace {
    var panes = (0..<6).map { _ in Pane(FileManager.default.homeDirectoryForCurrentUser) }
    var count = 1; var active = 0
    var pane:Pane { panes[active] }
    var changes = [[Change]]()
    var message = ""
    var reviewing = false; var archive = false; var busy = false
    var quick:URL?
    var cut = [URL]()
    var pick:[Item] { pane.visible.filter { pane.selected.contains($0.url) } }
    var media:[Item] { pane.visible.filter { $0.photo || $0.video } }
    var current:Item? { media.first { pane.selected.contains($0.url) } }
    func step(_ delta:Int) {
        let list = media
        guard let i = list.firstIndex(where:{ pane.selected.contains($0.url) }), list.indices.contains(i+delta) else { return }
        pane.selected = [list[i+delta].url]
    }
    func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        return panel.runModal() == .OK ? panel.url : nil
    }
    func preview() { quick = pick.first?.url }
    func review() {
        if let item = current ?? media.first {
            pane.selected = [item.url]; reviewing = true; archive = false
        }
    }
    func copy(_ cutting:Bool) {
        let urls = pick.map(\.url)
        cut = cutting ? urls : []
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls as [NSURL])
    }
    func paste() {
        guard let urls = NSPasteboard.general.readObjects(forClasses:[NSURL.self]) as? [URL], !urls.isEmpty else { return }
        perform(cut == urls ? .move(pane.dir) : .copy(pane.dir),urls)
        cut = []
    }
    func perform(_ action:Action,_ input:[URL]? = nil) {
        guard !busy else { return }
        let p = pane, list = p.visible
        var urls = input ?? list.filter { p.selected.contains($0.url) }.map(\.url)
        if case .mkdir = action { urls = [p.dir] }
        let candidates = reviewing ? media : list
        let index = candidates.firstIndex { urls.contains($0.url) }
        let remaining = candidates.filter { !urls.contains($0.url) }
        busy = true
        Task {
            let result = await Task.detached { [urls] in
                var changes = [Change](), failures = [String]()
                for src in urls {
                    do {
                        switch action {
                        case .mkdir(let name):
                            let out = try Files.target(src,name)
                            try Files.fm.createDirectory(at:out,withIntermediateDirectories:false)
                            changes.append(Change(out,nil))
                        case .trash:
                            changes.append(Change(try Files.trash(src),src))
                        case .rename(let name):
                            let out = try Files.target(src.deletingLastPathComponent(),name)
                            try Files.move(src,to:out); changes.append(Change(out,src))
                        case .move(let dir), .copy(let dir):
                            let out = try Files.target(dir,src.lastPathComponent)
                            if case .copy = action {
                                guard !out.standardizedFileURL.path.hasPrefix(src.standardizedFileURL.path+"/") else { throw Problem("不能复制到自身") }
                                try Files.fm.copyItem(at:src,to:out); changes.append(Change(out,nil))
                            } else { try Files.move(src,to:out); changes.append(Change(out,src)) }
                        }
                    } catch { failures.append(src.lastPathComponent+" · "+error.localizedDescription) }
                }
                return (changes,failures)
            }.value
            if !result.0.isEmpty {
                changes.append(result.0)
                if remaining.isEmpty && result.1.isEmpty && result.0.first?.original != nil { p.selected = [] }
                if let index, !remaining.isEmpty, result.1.isEmpty, result.0.first?.original != nil {
                    p.selected = [remaining[min(index,remaining.count-1)].url]
                }
            }
            message = result.1.joined(separator:"\n")
            finish()
        }
    }
    func finish() {
        busy = false
        NotificationCenter.default.post(name:.changedFiles,object:nil)
    }
    func stamp() {
        guard !busy else { return }
        let files = pick.filter(\.video)
        busy = true
        Task {
            var batch = [Change]()
            for item in files {
                do {
                    let asset = AVURLAsset(url:item.url)
                    let metadata = try? await asset.load(.creationDate)
                    let recorded = try? await metadata?.load(.dateValue)
                    let fallback = try item.url.resourceValues(forKeys:[.creationDateKey]).creationDate
                    guard let date = recorded ?? fallback else { throw Problem("缺少时间信息") }
                    let dest = try Files.stamped(item.url,date:date)
                    if dest != item.url { try Files.move(item.url,to:dest); batch.append(Change(dest,item.url)) }
                } catch { message = error.localizedDescription; break }
            }
            if !batch.isEmpty { changes.append(batch); pane.selected = Set(batch.map(\.current)) }
            finish()
        }
    }
    func undo() {
        guard !busy, var batch = changes.popLast() else { return }
        while let last = batch.last {
            do { try last.undo(); batch.removeLast(); if let url = last.original { pane.selected = [url] } }
            catch { message = error.localizedDescription; changes.append(batch); break }
        }
        finish()
    }
}
