import SwiftUI

enum BrowserFocus: Hashable {
    case files(ObjectIdentifier)
    case search
}

struct FolderSearch: NSViewRepresentable {
    @Binding var text: String
    let focus: FocusState<BrowserFocus?>.Binding
    @Binding var requested: Bool
    let submit: () -> Void
    let cancel: () -> Void

    final class Field: NSSearchField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { requestEditing() }
        }

        func requestEditing() {
            // Toolbar insertion can finish after SwiftUI has already resolved focus.
            DispatchQueue.main.async { [weak self] in
                guard let self, let owner = (delegate as? Coordinator)?.owner,
                      owner.requested, let window, window.makeFirstResponder(self),
                      currentEditor() != nil else { return }
                owner.requested = false
                owner.focus.wrappedValue = .search
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = L("Search This Folder")
        field.delegate = context.coordinator
        return field
    }
    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.owner = self
        if field.stringValue != text { field.stringValue = text }
        // Toolbar updates can still report file focus after AppKit installed the editor.
        // Leave resignation to explicit navigation and the window's responder chain.
        if requested { field.requestEditing() }
    }
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var owner: FolderSearch
        init(_ owner: FolderSearch) { self.owner = owner }
        func controlTextDidBeginEditing(_ obj: Notification) { owner.focus.wrappedValue = .search }
        func controlTextDidChange(_ obj: Notification) {
            if let field = obj.object as? NSSearchField { owner.text = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) { owner.cancel(); return true }
            if selector == #selector(NSResponder.insertNewline(_:)) { owner.submit(); return true }
            return false
        }
    }
}
