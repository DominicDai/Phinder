import SwiftUI

private struct SearchHost: View {
    @FocusState var focus: BrowserFocus?
    @Binding var requested: Bool
    @Binding var text: String
    var body: some View {
        FolderSearch(text:$text,focus:$focus,requested:$requested,submit:{ focus = nil },cancel:{ focus = nil })
            .focused($focus,equals:.search)
    }
}

@main struct SearchChecks {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        var requested = true
        var text = ""
        let host = NSHostingView(rootView:SearchHost(requested:Binding(get:{ requested },set:{ requested = $0 }),
                                                    text:Binding(get:{ text },set:{ text = $0 })))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:240,height:60),styleMask:[.titled],backing:.buffered,defer:false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for:.milliseconds(250))
        guard !requested, let editor = window.firstResponder as? NSTextView else { fatalError("Search did not focus") }
        editor.insertText("搜",replacementRange:NSRange(location:0,length:0))
        precondition(text == "搜")
        print("PASS search focus and first character")
    }
}
