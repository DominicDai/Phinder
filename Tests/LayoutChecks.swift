import SwiftUI

@main struct LayoutChecks {
    @MainActor static func main() async throws {
        let root = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let target = root.appendingPathComponent("out")
        try Files.fm.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? Files.fm.removeItem(at: root) }
        for n in 1...5 { try Data(repeating:UInt8(n),count:n).write(to:root.appendingPathComponent("\(n).jpg")) }

        let home = Files.fm.homeDirectoryForCurrentUser
        precondition(Files.sidebarDirectory("") == home)
        precondition(Files.sidebarDirectory("Documents").lastPathComponent == "Documents")
        let malformed = URL(string: home.absoluteString + "/")!
        let legacy = Workspace()
        legacy.pane.dir = malformed
        let expected = home.standardizedFileURL
        precondition(legacy.pane.breadcrumbs.first?.path == "/" && legacy.pane.breadcrumbs.last == expected)
        let restored = Workspace()
        restored.restore(legacy.layout)
        precondition(restored.pane.dir == expected)
        let mock = URL(fileURLWithPath: root.path, isDirectory: true)
        for _ in 0..<5 {
            restored.pane.open(target)
            restored.pane.open(Files.sidebarDirectory("", home: mock))
        }
        while restored.pane.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(restored.pane.visible.count == 6 && restored.pane.breadcrumbs.last == mock)
        print("PASS Home navigation, malformed saved path and bounded breadcrumbs")

        let w = Workspace()
        w.count = 6
        let p = w.pane
        p.open(root)
        p.filter = 1
        p.grid = false
        p.width = 146
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        let files = p.visible.map(\.url)
        precondition(files.count == 5 && p.breadcrumbs.first?.path == "/" && p.breadcrumbs.last == root)
        precondition(p.counts == [6,5,0])
        p.filter = 2
        precondition(p.visible.map(\.url) == files && p.counts == [6,5,0])
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(p.visible.isEmpty && p.counts == [6,5,0])
        for mode in [0,2,0,1] { p.filter = mode }
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(p.visible.map(\.url) == files && p.counts == [6,5,0])
        print("PASS stable counts and latest filter wins")
        precondition(p.moveSelection(by:1) == files[0])
        precondition(p.moveSelection(by:2) == files[2])
        w.preview()
        precondition(w.quick == files[2])
        w.preview()
        precondition(w.quick == nil)
        precondition(p.moveSelection(by:10) == files[4])
        precondition(p.moveSelection(by:-10) == files[0])
        p.query = "2"
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(p.counts == [1,1,0] && p.selected.isEmpty)
        w.active = 1
        precondition(w.pane.query.isEmpty && w.pane.moveSelection(by:1) == nil)
        w.active = 0
        precondition(w.pane.query == "2")
        p.query = ""
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        print("PASS panel search scope, counts, navigation, preview selection and dismissal")
        p.select(files[3], modifiers: [])
        p.select(files[1], modifiers: .shift)
        precondition(p.selected == Set(files[1...3]))
        precondition(w.pick.map(\.url) == Array(files[1...3]) && p.singleItem == nil)
        p.sort = 2
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(w.pick.map(\.url) == Array(files[1...3].reversed()))
        p.sort = 0
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(w.pick.map(\.url) == Array(files[1...3]))
        print("PASS cached selection order after sort")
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
        let other = root.appendingPathComponent("unrelated")
        try Files.fm.createDirectory(at:other, withIntermediateDirectories:false)
        second.count = 2
        second.panes[0].open(target)
        second.panes[1].open(other)
        while second.panes.prefix(2).contains(where: { $0.loading }) { try await Task.sleep(for:.milliseconds(1)) }
        // A marker created externally will only appear if the unrelated pane is rescanned.
        try Data().write(to:other.appendingPathComponent("marker"))
        var update: Task<Void, Never>?
        let observer = NotificationCenter.default.publisher(for:.changedFiles).sink { note in
            update = Task {
                await w.refreshAffected(note)
                await second.refreshAffected(note)
            }
        }
        func waitForViews() async throws {
            await update?.value
            while p.loading || second.panes[0].loading || second.panes[1].loading {
                try await Task.sleep(for:.milliseconds(1))
            }
        }
        w.perform(.move(target), p.batch(for:files[0]))
        while w.busy {try await Task.sleep(for:.milliseconds(10))}
        let moved = try Item.scan(target)
        precondition(moved.count == 4 && w.message.isEmpty)
        try await waitForViews()
        precondition(p.visible.count == 1 && second.panes[0].visible.count == 4 && second.panes[1].visible.isEmpty)
        w.undo()
        while w.busy { try await Task.sleep(for:.milliseconds(1)) }
        try await waitForViews()
        precondition(p.visible.count == 5 && second.panes[0].visible.isEmpty && second.panes[1].visible.isEmpty)
        let collision = target.appendingPathComponent(files[0].lastPathComponent)
        try Data([99]).write(to:collision)
        w.perform(.move(target), Array(files.prefix(4)))
        while w.busy { try await Task.sleep(for:.milliseconds(1)) }
        try await waitForViews()
        let untouched = try Data(contentsOf:collision)
        precondition(untouched == Data([99]) && !w.message.isEmpty && p.visible.count == 2 && second.panes[0].visible.count == 4)
        w.message = ""
        w.undo()
        while w.busy { try await Task.sleep(for:.milliseconds(1)) }
        try await waitForViews()
        precondition(p.visible.count == 5 && second.panes[0].visible.count == 1)
        observer.cancel()
        try Files.fm.removeItem(at:collision)
        print("PASS two workspaces, scoped refresh, collision and partial undo")
        precondition(files.allSatisfy{Files.fm.fileExists(atPath:$0.path)} && w.message.isEmpty)
        p.open(target)
        p.open(root)
        p.query = "4"
        p.query = "3"
        p.filter = 1
        p.sort = 2
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(p.visible.map(\.name) == ["3.jpg"] && p.media.count == 1)
        p.query = ""
        p.sort = 0
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        p.selected = [files[0]]
        w.review()
        w.step(-1)
        precondition(w.current?.url == files[0])
        w.step(1)
        precondition(w.current?.url == files[1] && w.pane.currentIndex == 1)
        p.refresh()
        p.releaseListing()
        precondition(!p.loading && p.visible.isEmpty && p.dir == root && p.filter == 1)
        p.loadIfNeeded()
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(p.media.count == 5)
        p.open(target)
        while p.loading { try await Task.sleep(for:.milliseconds(1)) }
        precondition(w.media.isEmpty && w.current == nil)
        print("PASS latest navigation, search, sort and indexed review")
        print("PASS selection, batch move/undo, paths, swap, close, layout round-trip")
    }
}
