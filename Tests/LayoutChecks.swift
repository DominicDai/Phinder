import SwiftUI

@main struct LayoutChecks {
    @MainActor static func main() async throws {
        let root = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let target = root.appendingPathComponent("out")
        try Files.fm.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? Files.fm.removeItem(at: root) }
        for n in 1...5 { try Data([UInt8(n)]).write(to:root.appendingPathComponent("\(n).jpg")) }

        let w = Workspace()
        w.count = 6
        let p = w.pane
        p.dir = root
        p.items = try Item.scan(root)
        p.filter = 1
        p.grid = false
        p.width = 146
        let files = p.visible.map(\.url)
        precondition(files.count == 5 && p.breadcrumbs.first?.path == "/" && p.breadcrumbs.last == root)
        p.select(files[3], modifiers: [])
        p.select(files[1], modifiers: .shift)
        precondition(p.selected == Set(files[1...3]))
        p.select(files[0], modifiers: .command)
        precondition(p.batch(for:files[2]) == Array(files[0...3]))
        precondition(p.batch(for:files[4]) == [files[4]])
        w.swap(0, with:5)
        precondition(w.active == 5 && w.pane === p)
        w.closePane(2)
        precondition(w.active == 4 && w.pane === p && w.count == 5)
        let encoded = try JSONEncoder().encode(w.layout)
        let second = Workspace()
        second.restore(try JSONDecoder().decode(Layout.self, from:encoded))
        precondition(second.layout == w.layout && second.pane.dir == root)
        second.restore(Layout(count:0,active:99,panes:[]))
        precondition(second.active == 0 && second.count == 1)
        second.closePane(0)
        precondition(second.count == 1)
        w.perform(.move(target), p.batch(for:files[0]))
        while w.busy {try await Task.sleep(for:.milliseconds(10))}
        let moved = try Item.scan(target)
        precondition(moved.count == 4 && w.message.isEmpty)
        w.undo()
        precondition(files.allSatisfy{Files.fm.fileExists(atPath:$0.path)} && w.message.isEmpty)
        print("PASS selection, batch move/undo, paths, swap, close, layout round-trip")
    }
}
