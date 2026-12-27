import SwiftUI

struct FolderSearch: NSViewRepresentable {
    @Binding var text: String
    let focus: FocusState<BrowserFocus?>.Binding
    let submit: () -> Void
    let cancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = L("Search This Folder")
        field.delegate = context.coordinator
        return field
    }
    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.owner = self
        if field.stringValue != text { field.stringValue = text }
        if focus.wrappedValue == .search, field.currentEditor() == nil {
            DispatchQueue.main.async {
                if focus.wrappedValue == .search { field.window?.makeFirstResponder(field) }
            }
        } else if focus.wrappedValue != .search, field.currentEditor() != nil {
            field.window?.makeFirstResponder(nil)
        }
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
