import SwiftUI

@main struct RenameChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let root = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try Files.fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? Files.fm.removeItem(at:root) }
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:240,height:60), styleMask:[.titled], backing:.buffered, defer:false)
        let w = Workspace()
        for folder in [false,true] {
            let name = folder ? "Trip.2026" : "雪山📷.2026.jpg"
            let url = root.appendingPathComponent(name,isDirectory:folder)
            if folder { try Files.fm.createDirectory(at:url,withIntermediateDirectories:false) }
            else { try Data([1]).write(to:url) }
            w.pane.open(root)
            while w.pane.loading { try await Task.sleep(for:.milliseconds(1)) }
            let item = w.pane.visible.first { $0.name == name }!
            w.pane.selected = [item.url]
            w.renameURL = item.url
            let host = NSHostingView(rootView: RenameField(item:item,w:w).frame(height:RenameField.height))
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            for _ in 0..<50 {
                if window.firstResponder is NSTextView { break }
                try await Task.sleep(for:.milliseconds(10))
            }
            guard let editor = window.firstResponder as? NSTextView else { fatalError("no focus") }
            func findField(_ view:NSView) -> RenameField.Editor? {
                if let field = view as? RenameField.Editor { return field }
                return view.subviews.lazy.compactMap { findField($0) }.first
            }
            guard let field = findField(host) else { fatalError("missing rename field") }
            precondition(field.frame.height == RenameField.height)
            let selected = (editor.string as NSString).substring(with:editor.selectedRange())
            precondition(selected == (folder ? name : "雪山📷.2026"))
            editor.insertText("Updated", replacementRange:editor.selectedRange())
            let expected = folder ? "Updated" : "Updated.jpg"
            precondition(editor.string == expected)
            editor.doCommand(by:#selector(NSResponder.insertNewline(_:)))
            while w.busy { try await Task.sleep(for:.milliseconds(1)) }
            w.pane.refresh()
            while w.pane.loading { try await Task.sleep(for:.milliseconds(1)) }
            precondition(w.pick.first?.name == expected)
            window.contentView = nil
        }
        print("PASS inline rename automatic focus, first input, extension, Return and folder selection")
    }
}
