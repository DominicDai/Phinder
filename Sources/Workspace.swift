import SwiftUI
import AVFoundation

private struct Listing {
    var rows = [Item]()
    var media = [Item]()
    var positions = [URL: (row: Int, media: Int?)]()
    var counts = [0, 0, 0]

    init() {}
    init(_ sorted: [Item], filter: Int = 0, query: String = "") throws {
        for item in sorted {
            try Task.checkCancellation()
            if !query.isEmpty && !item.name.localizedCaseInsensitiveContains(query) { continue }
            counts[0] += 1
            if item.photo { counts[1] += 1 }
            if item.video { counts[2] += 1 }
            if filter == 1 && !item.photo || filter == 2 && !item.video { continue }
            positions[item.url] = (rows.count, item.photo || item.video ? media.count : nil)
            rows.append(item)
            if item.photo || item.video {
                media.append(item)
            }
        }
    }
}

@MainActor @Observable final class Pane: Identifiable {
    var dir: URL
    var back = [URL](); var forward = [URL]()
    @ObservationIgnored private var sorted = [Item]()
    @ObservationIgnored private var sortedBy = 0
    @ObservationIgnored private var scan: Task<[Item], Error>?
    @ObservationIgnored private var update: Task<Void, Never>?
    private var listing = Listing() { didSet { cachedSelection = nil } }
    @ObservationIgnored private var cachedSelection: [Item]?
    var selected = Set<URL>() { didSet { cachedSelection = nil } }
    func row(for url: URL) -> Int? { listing.positions[url]?.row }
    var singleItem: Item? {
        guard selected.count == 1, let url = selected.first, let i = row(for:url) else { return nil }
        return listing.rows[i]
    }
    var selectedItems: [Item] {
        let chosen = selected, rows = listing.rows
        if chosen.isEmpty { return [] }
        if chosen.count == 1 { return singleItem.map { [$0] } ?? [] }
        if let cachedSelection { return cachedSelection }
        let result = rows.filter { chosen.contains($0.url) }
        cachedSelection = result
        return result
    }
    var anchor: URL?
    var filter = 0 { didSet { if oldValue != filter { resetFilter() } } }
    var sort = 0 { didSet { if oldValue != sort { rebuild() } } }
    var grid = true; var loading = false
    var width = 116.0
    var query = "" { didSet { if oldValue != query { resetFilter() } } }
    var error = ""
    init(_ url:URL) { dir = url }
    var counts: [Int] { listing.counts }
    var visible: [Item] { listing.rows }
    var media: [Item] { listing.media }
    var currentIndex: Int? {
        if selected.count == 1, let url = selected.first { return listing.positions[url]?.media }
        return selected.compactMap { listing.positions[$0]?.media }.min()
    }

    private func resetFilter() {
        anchor = nil
        selected = []
        // Keep rows and counts stable until the replacement listing is ready.
        rebuild()
    }

    private func rebuild() {
        update?.cancel()
        guard scan == nil else { return }
        let order = sort, mode = filter, text = query
        let source = sorted, needsSort = sortedBy != order
        loading = true
        update = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                var rows = source
                if needsSort {
                    try rows.sort { a, b in
                        try Task.checkCancellation()
                        if a.folder != b.folder { return a.folder }
                        if order == 1 && a.date != b.date { return a.date > b.date }
                        if order == 2 && a.size != b.size { return a.size > b.size }
                        return a.name.localizedStandardCompare(b.name) == .orderedAscending
                    }
                }
                return (rows, try Listing(rows, filter:mode, query:text))
            }
            let result = await withTaskCancellationHandler {
                await worker.result
            } onCancel: { worker.cancel() }
            guard let self, !Task.isCancelled else { return }
            if case let .success((rows, next)) = result {
                self.sorted = rows
                self.sortedBy = order
                self.listing = next
                if !self.selected.isEmpty { self.selected.formIntersection(next.rows.lazy.map(\.url)) }
            }
            self.loading = false
        }
    }

    @ObservationIgnored var onRestoreFailure:(()->Void)?
    func open(_ destination:URL, history:Bool = true) {
        onRestoreFailure = nil
        let url = destination.navigationDirectory
        if history && dir != url { back.append(dir); forward.removeAll() }
        dir = url
        sorted = []
        listing = Listing()
        selected = []
        anchor = nil
        refresh()
        query = ""
        filter = 0
    }

    @ObservationIgnored private var requestedDirectory: URL?
    func loadIfNeeded() {
        if requestedDirectory != dir { refresh() }
    }

    func releaseListing() {
        scan?.cancel()
        update?.cancel()
        scan = nil
        update = nil
        requestedDirectory = nil
        sorted = []
        listing = Listing()
        selected = []
        anchor = nil
        loading = false
    }

    func refresh() {
        requestedDirectory = dir
        scan?.cancel()
        update?.cancel()
        loading = true
        let worker = Task.detached(priority: .userInitiated) { [dir] in
            try Task.checkCancellation()
            return try Item.scan(dir)
        }
        scan = worker
        Task { [weak self] in
            let result = await worker.result
            guard let self, !worker.isCancelled else { return }
            self.scan = nil
            let fallback = self.onRestoreFailure
            self.onRestoreFailure = nil
            switch result {
            case .success(let items):
                self.sorted = items
                self.sortedBy = -1
                self.error = ""
                self.rebuild()
            case .failure(let error):
                if let fallback, self.dir != Files.fm.homeDirectoryForCurrentUser {
                    self.open(Files.fm.homeDirectoryForCurrentUser,history:false)
                    fallback()
                    return
                }
                self.error = error.localizedDescription
                self.sorted = []
                self.listing = Listing()
                self.selected = []
                self.loading = false
            }
        }
    }
}

extension Notification.Name { static let changedFiles = Notification.Name("phinder.changed") }
struct StampReport: Identifiable {
    let id = UUID()
    var changes = [Change]()
    var unchanged = [URL]()
    var failure: (url: URL, reason: String)?
    var pending = [URL]()

    static func run(_ files: [Item]) async -> Self {
        var report = Self()
        for (index, item) in files.enumerated() {
            do {
                let asset = AVURLAsset(url:item.url)
                let metadata = try? await asset.load(.creationDate)
                let recorded = try? await metadata?.load(.dateValue)
                let fallback = try item.url.resourceValues(forKeys:[.creationDateKey]).creationDate
                guard let date = recorded ?? fallback else { throw Problem(L("Missing timestamp.")) }
                let dest = try Files.stamped(item.url,date:date)
                if dest == item.url {
                    report.unchanged.append(item.url)
                } else {
                    try Files.move(item.url,to:dest)
                    report.changes.append(Change(dest,item.url))
                }
            } catch {
                report.failure = (item.url, error.localizedDescription)
                report.pending = files.dropFirst(index + 1).map(\.url)
                break
            }
        }
        return report
    }
}

enum Action { case trash, move(URL), copy(URL), rename(String), mkdir(String) }

@MainActor @Observable final class Workspace {
    var panes = (0..<6).map { _ in Pane(FileManager.default.homeDirectoryForCurrentUser) }
    var count = 1; var active = 0
    var pane:Pane { panes[active] }
    var changes = [[Change]]()
    var stampReport: StampReport?
    var message = ""
    var reviewing = false; var archive = false; var busy = false {
        didSet { if busy != oldValue { Self.busyCount += busy ? 1 : -1 } }
    }
    static private(set) var busyCount = 0
    var quick:URL?
    private static var cut: (board: NSPasteboard.Name, revision: Int, urls: [URL])?
    var renameURL: URL?
    var revealURL: URL?
    var pick: [Item] { pane.selectedItems }
    var media: [Item] { pane.media }
    var current: Item? { pane.currentIndex.map { media[$0] } }
    func step(_ delta:Int) {
        guard let i = pane.currentIndex, media.indices.contains(i+delta) else { return }
        pane.selected = [media[i+delta].url]
    }
    func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        return panel.runModal() == .OK ? panel.url : nil
    }
    func preview() { quick = quick == nil ? pick.first?.url : nil }
    func trashPreview(_ item: Item, stamp: FileStamp) {
        guard reviewing, !busy, !pane.loading, current == item, !item.folder,
              item.photo || item.video else { return }
        perform(.trash, [item.url], verified:[item.url:stamp])
    }

    func review() {
        if let item = current ?? media.first {
            pane.selected = [item.url]; reviewing = true; archive = false
        }
    }
    func copy(_ cutting: Bool, board: NSPasteboard = .general) {
        let urls = pick.map(\.url)
        guard !urls.isEmpty else { return }
        board.clearContents()
        let written = board.writeObjects(urls as [NSURL])
        Self.cut = cutting && written ? (board.name, board.changeCount, urls) : nil
    }
    func paste(board: NSPasteboard = .general) {
        guard !busy, let urls = board.readObjects(forClasses:[NSURL.self]) as? [URL],
              !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return }
        let moving = Self.cut.map { $0.board == board.name && $0.revision == board.changeCount && $0.urls == urls } ?? false
        perform(moving ? .move(pane.dir) : .copy(pane.dir),urls)
        Self.cut = nil
    }
    func rename(_ item: Item, to name: String) {
        guard !busy, renameURL == item.url else { return }
        if name == item.name { renameURL = nil; return }
        do { _ = try Files.target(item.url.deletingLastPathComponent(), name, renaming:item.url) }
        catch { message = error.localizedDescription; return }
        renameURL = nil
        perform(.rename(name), [item.url])
    }
    func perform(_ action:Action,_ input:[URL]? = nil, verified:[URL:FileStamp]? = nil,
                 requiredOutput:(URL,FileStamp)? = nil, completion:((String)->Void)? = nil) {
        guard !busy else { return }
        let p = pane, list = p.visible
        var urls = input ?? pick.map(\.url)
        if case .mkdir = action { urls = [p.dir] }
        let candidates = reviewing ? media : list
        let affected = Set(urls)
        let index = candidates.firstIndex { affected.contains($0.url) }
        let remaining = candidates.filter { !affected.contains($0.url) }
        busy = true
        Task {
            let result = await Task.detached { [urls] in
                var changes = [Change](), failures = [String]()
                for src in urls {
                    if let (output,stamp) = requiredOutput, (try? FileStamp(output)) != stamp {
                        failures.append(L("Saved video changed. Remaining originals were kept."))
                        break
                    }
                    do {
                        switch action {
                        case .mkdir(let name):
                            let out = try Files.target(src,name)
                            try Files.fm.createDirectory(at:out,withIntermediateDirectories:false)
                            changes.append(Change(out,nil))
                        case .trash:
                            if let verified {
                                guard let stamp = verified[src], try FileStamp(src) == stamp else {
                                    throw Problem(L("Original changed and was preserved."))
                                }
                            }
                            changes.append(Change(try Files.trash(src),src))
                        case .rename(let name):
                            let out = try Files.target(src.deletingLastPathComponent(),name, renaming:src)
                            let destination = src.hasDirectoryPath ? URL(fileURLWithPath:out.path, isDirectory:true) : out
                            try Files.move(src,to:destination); changes.append(Change(destination,src))
                        case .move(let dir), .copy(let dir):
                            let out = try Files.target(dir,src.lastPathComponent)
                            if case .copy = action {
                                guard !out.standardizedFileURL.path.hasPrefix(src.standardizedFileURL.path+"/") else { throw Problem(L("Cannot copy a folder into itself.")) }
                                try Files.fm.copyItem(at:src,to:out); changes.append(Change(out,nil))
                            } else { try Files.move(src,to:out); changes.append(Change(out,src)) }
                        }
                    } catch { failures.append(src.lastPathComponent+" · "+error.localizedDescription) }
                }
                return (changes,failures)
            }.value
            if !result.0.isEmpty {
                changes.append(result.0)
                if case .rename = action, let renamed = result.0.first?.current {
                    p.selected = [renamed]
                    p.anchor = renamed
                    revealURL = renamed
                } else if remaining.isEmpty && result.1.isEmpty && result.0.first?.original != nil { p.selected = [] }
                else if let index, !remaining.isEmpty, result.1.isEmpty, result.0.first?.original != nil {
                    p.selected = [remaining[min(index,remaining.count-1)].url]
                }
            }
            // Don't let a second review operation pick a removed neighbour
            // while the cross-window refresh notification is in flight.
            if reviewing, case .trash = action, !result.0.isEmpty { p.refresh() }
            let failure = result.1.joined(separator:"\n")
            if completion == nil { message = failure }
            finish(result.0)
            completion?(failure)
        }
    }
    private func finish(_ completed: [Change]) {
        busy = false
        guard !completed.isEmpty else { return }
        var folders = Set<URL>()
        for change in completed {
            folders.insert(change.current.deletingLastPathComponent())
            if let old = change.original { folders.insert(old.deletingLastPathComponent()) }
        }
        Self.notifyChanges(in: folders)
    }

    static func notifyChanges(in folders: Set<URL>) {
        NotificationCenter.default.post(name: .changedFiles, object: folders)
    }

    func refreshAffected(_ notification: Notification) async {
        let visible = panes.prefix(count)
        guard let folders = notification.object as? Set<URL> else {
            visible.forEach { $0.refresh() }
            return
        }
        let targets = Set(visible.map(\.dir))
        let affected = await Task.detached(priority: .userInitiated) {
            // Compare filesystem identities so aliases and different path spellings agree.
            func identity(_ url: URL) -> NSObject? {
                let fresh = URL(fileURLWithPath: url.path, isDirectory: true).resolvingSymlinksInPath()
                return (try? fresh.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier as? NSObject
            }
            var changed = Set<NSObject>()
            for folder in folders {
                guard let id = identity(folder) else { return targets }
                changed.insert(id)
                if let parent = identity(folder.deletingLastPathComponent()) { changed.insert(parent) }
            }
            return targets.filter { identity($0).map(changed.contains) ?? true }
        }.value
        for panel in panes.prefix(count) where affected.contains(panel.dir) { panel.refresh() }
    }

    func stamp() {
        guard !busy else { return }
        let files = pick.filter(\.video)
        guard !files.isEmpty else { return }
        let source = pane
        let directory = source.dir
        busy = true
        Task {
            let report = await StampReport.run(files)
            if !report.changes.isEmpty {
                changes.append(report.changes)
                if source.dir == directory {
                    source.selected = Set(report.changes.map(\.current))
                    source.anchor = report.changes.first?.current
                }
            }
            finish(report.changes)
            stampReport = report
        }
    }
    func undo() {
        guard !busy, let batch = changes.popLast() else { return }
        busy = true
        let directories = panes.prefix(count).map(\.dir)
        Task {
            let (remaining, failure, selections) = await Task.detached(priority:.userInitiated) {
                var remaining = batch.count
                var failure: String?
                var grouped = [String:[URL]]()
                for change in batch.reversed() {
                    do { try change.undo() }
                    catch { failure = error.localizedDescription; break }
                    remaining -= 1
                    if let original = change.original {
                        let path = original.deletingLastPathComponent().resolvingSymlinksInPath().path
                        grouped[path,default:[]].append(original)
                    }
                }
                let selections = directories.map { grouped[$0.resolvingSymlinksInPath().path] }
                return (remaining, failure, selections)
            }.value
            if let failure {
                changes.append(Array(batch.prefix(remaining)))
                message = failure
            }
            for panel in panes.prefix(count) {
                guard let i = directories.firstIndex(of:panel.dir), let urls = selections[i] else { continue }
                panel.selected = Set(urls)
                panel.anchor = urls.last
            }
            finish(Array(batch.dropFirst(remaining)))
        }
    }
}
