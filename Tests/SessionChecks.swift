import SwiftUI

@main struct SessionChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let suite = "PhinderSessionTests."+UUID().uuidString
        let store = UserDefaults(suiteName:suite)!
        defer { store.removePersistentDomain(forName:suite) }
        let one = UUID(), six = UUID()
        let w = Workspace()
        func window() -> NSWindow {
            let host = NSWindow(contentRect:CGRect(x:60,y:60,width:900,height:600),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
            host.isReleasedWhenClosed = false
            return host
        }
        let single = w.layout
        w.count = 6; w.active = 4
        w.pane.filter = 2; w.pane.grid = false; w.pane.width = 144
        let session = BrowserSession(defaults:store)
        let a = window(), b = window()
        session.attach(a,id:one,layout:single)
        session.attach(b,id:six,layout:w.layout)
        session.flush()
        precondition(session.saved().map { $0.layout.panes.count } == [1,6])
        for _ in 0..<2 {
            let replay = BrowserSession(defaults:store)
            var requests = [UUID]()
            let first = replay.begin(nil) { requests.append($0) }
            precondition(first?.id == one && requests == [six])
            let second = replay.begin(six) { _ in fatalError() }!
            let restored = Workspace()
            restored.restore(second.layout)
            precondition(restored.active == 4 && restored.count == 6 && restored.pane.filter == 2 && !restored.pane.grid && restored.pane.width == 144)
            precondition(replay.begin(UUID()) { _ in fatalError() } == nil)
        }
        a.close(); precondition(session.saved().map(\.id) == [six])
        b.close(); precondition(session.saved().map(\.id) == [six])
        store.set(false,forKey:Preference.reopen)
        session.flush()
        store.set(true,forKey:Preference.reopen)
        precondition(session.saved().isEmpty)
        store.set(Data([1,2]),forKey:"browser.session.v1")
        precondition(session.saved().isEmpty)
        let missing = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let missingPane = Pane(missing)
        var redirected = false
        missingPane.onRestoreFailure = { redirected = true }
        missingPane.loadIfNeeded()
        while missingPane.loading { try await Task.sleep(for:.milliseconds(5)) }
        precondition(redirected && missingPane.dir == Files.fm.homeDirectoryForCurrentUser)
        let screen = CGRect(x:0,y:0,width:1200,height:800)
        precondition(screen.contains(BrowserSession.fit(CGRect(x:-2000,y:400,width:1100,height:680),in:screen)))
        let view = NSHostingView(rootView:Preferences(canRestart:{true}).defaultAppStorage(store))
        precondition(view.fittingSize.width == 260 && view.fittingSize.height < 560)
        print("PASS session round trips, visible panes, close, disabled, corrupt record, screen bounds and settings size")
    }
}
