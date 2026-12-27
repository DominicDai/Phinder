import Foundation

@main struct BrowserBenchmark {
    @MainActor static func main() async throws {
        let dir = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Files.fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? Files.fm.removeItem(at: dir) }
        for n in 0..<10000 {
            let ext = n.isMultiple(of: 2) ? "jpg" : "mov"
            try Data().write(to: dir.appendingPathComponent("IMG_\(n).\(ext)"))
        }
        let w = Workspace()
        let pane = w.pane
        let clock = ContinuousClock()
        let start = clock.now
        pane.open(dir)
        while pane.loading { try await Task.sleep(for: .milliseconds(1)) }
        precondition(pane.visible.count == 10000)
        print("scan + sort", start.duration(to: clock.now))
        let search = clock.now
        for q in ["IMG", "IMG_9", "IMG_99", ""] {
            pane.query = q
            while pane.loading { try await Task.sleep(for: .milliseconds(1)) }
            if q == "IMG_99" { precondition(pane.visible.count == 111) }
        }
        print("four queries", search.duration(to: clock.now))
        pane.selected = [pane.visible[5000].url]
        let step = clock.now
        for i in 1...100 {
            w.step(1)
            precondition(w.current?.url == pane.visible[5000+i].url && w.pick.count == 1)
        }
        print("100 steps", step.duration(to: clock.now))
        pane.selected = [pane.visible[9800].url]
        let nav = clock.now
        for _ in 0..<100 { _ = pane.moveSelection(by:1) }
        precondition(pane.selected == [pane.visible[9900].url])
        print("100 browser steps near end",nav.duration(to:clock.now))
        pane.selected = Set(pane.visible.map(\.url))
        let read = clock.now
        for _ in 0..<100 { precondition(w.pick.count == 10000) }
        print("100 full selection reads",read.duration(to:clock.now))
        var usage = rusage()
        if getrusage(RUSAGE_SELF, &usage) == 0 { print("peak RSS bytes", usage.ru_maxrss) }
    }
}
