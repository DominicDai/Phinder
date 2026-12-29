import AppKit

@main struct InteractionChecks {
    @MainActor static func main() async throws {
        let fm = Files.fm
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? fm.removeItem(at:root) }
        precondition(NSImage(systemSymbolName:"square.grid.2x2", accessibilityDescription:nil) != nil)
        let cloud = root.appendingPathComponent("CloudStorage")
        for name in ["iCloud云盘-1", "iCloud Drive-2", "OneDrive-Personal", "Dropbox"] {
            try fm.createDirectory(at:cloud.appendingPathComponent(name),withIntermediateDirectories:true)
        }
        precondition(Files.cloudFolders(in:cloud).map(\.lastPathComponent) == ["Dropbox","OneDrive-Personal"])
        print("PASS native layout symbol and iCloud sidebar exclusion")
        let out = root.appendingPathComponent("out",isDirectory:true)
        try fm.createDirectory(at:out,withIntermediateDirectories:true)
        let link = root.appendingPathComponent("cloud")
        try fm.createSymbolicLink(at:link,withDestinationURL:out)
        let entries = try Item.scan(root)
        precondition(entries.contains { $0.name == "cloud" && $0.folder })
        let trash = try Files.trash(link)
        precondition(fm.fileExists(atPath:out.path) && !fm.fileExists(atPath:link.path))
        try Change(trash,link).undo()
        let src = root.appendingPathComponent("sample.jpg")
        try Data([42]).write(to:src)
        let first = Workspace(), second = Workspace()
        first.count = 2
        first.pane.open(root)
        first.panes[1].open(out)
        second.pane.open(out)
        func wait() async throws {
            while first.busy || second.busy || first.panes.prefix(2).contains(where:{$0.loading}) || second.pane.loading {
                try await Task.sleep(for:.milliseconds(2))
            }
        }
        try await wait()
        let item = first.pane.visible.first { $0.name == "sample.jpg" }!
        first.pane.selected = [item.url]
        first.renameURL = item.url
        first.rename(item,to:"out")
        precondition(!first.message.isEmpty && first.renameURL == item.url)
        first.message = ""
        first.rename(item,to:"renamed.jpg")
        try await wait()
        first.pane.refresh()
        try await wait()
        precondition(first.pick.first?.name == "renamed.jpg")
        first.active = 1
        first.undo()
        try await wait()
        precondition(first.panes[0].selected == [item.url] && first.pane.selected.isEmpty)
        first.active = 0
        first.pane.refresh()
        try await wait()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        first.copy(true,board:board)
        second.paste(board:board)
        try await wait()
        precondition(!fm.fileExists(atPath:src.path) && fm.fileExists(atPath:out.appendingPathComponent("sample.jpg").path))
        second.undo()
        try await wait()
        first.copy(true,board:board)
        board.clearContents()
        board.writeObjects([src as NSURL])
        second.paste(board:board)
        try await wait()
        precondition(fm.fileExists(atPath:src.path) && fm.fileExists(atPath:out.appendingPathComponent("sample.jpg").path))
        let videos = root.appendingPathComponent("videos", isDirectory:true)
        try fm.createDirectory(at:videos,withIntermediateDirectories:false)
        let clips = ["a.mov","b.mov","c.mov"].map { videos.appendingPathComponent($0) }
        for clip in clips { try Data([1]).write(to:clip) }
        let workspace = Workspace()
        workspace.pane.open(videos)
        while workspace.pane.loading { try await Task.sleep(for:.milliseconds(2)) }
        workspace.pane.selected = Set(workspace.pane.visible.map(\.url))
        let ordered = workspace.pick.map(\.url)
        precondition(ordered.count == 3)
        try fm.removeItem(at:ordered[1])
        workspace.stamp()
        workspace.stamp()
        while workspace.busy { try await Task.sleep(for:.milliseconds(2)) }
        let report = workspace.stampReport!
        precondition(report.changes.count == 1 && workspace.changes.count == 1)
        precondition(report.changes.first?.original == ordered[0])
        precondition(report.failure?.url == ordered[1] && report.pending == [ordered[2]])
        precondition(fm.fileExists(atPath:ordered[2].path))
        let renamed = report.changes[0].current
        let items = try Item.scan(videos).filter { $0.url == renamed }
        let repeatReport = await StampReport.run(items)
        precondition(repeatReport.unchanged == [renamed] && repeatReport.changes.isEmpty)
        workspace.stampReport = nil
        workspace.undo()
        while workspace.busy { try await Task.sleep(for:.milliseconds(2)) }
        precondition(fm.fileExists(atPath:ordered[0].path) && workspace.changes.isEmpty)
        let partial = Workspace()
        let changed = root.appendingPathComponent("changed.txt")
        let untouched = root.appendingPathComponent("untouched.txt")
        let restored = root.appendingPathComponent("restored.txt")
        try Data([1]).write(to:changed)
        try Data([2]).write(to:untouched)
        partial.changes = [[Change(changed,nil), Change(untouched,restored)]]
        try Data([3,4]).write(to:changed)
        partial.undo()
        precondition(partial.busy && Workspace.busyCount == 1)
        partial.undo()
        partial.perform(.trash,[restored])
        while partial.busy { try await Task.sleep(for:.milliseconds(2)) }
        precondition(Workspace.busyCount == 0)
        precondition(partial.message.contains("changed.txt") && partial.changes.last?.count == 1)
        precondition(fm.fileExists(atPath:restored.path) && fm.fileExists(atPath:changed.path))
        print("PASS partial undo retains blocked item and restores unchanged item")
        print("PASS capture time rename, partial failure, unprocessed, unchanged and undo")
        print("PASS link trash and restore, rename conflict, undo selection, cross-window cut and stale clipboard")
    }
}
