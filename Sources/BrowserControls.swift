import SwiftUI

struct LayoutSymbol: Shape {
    let count: Int
    func path(in rect: CGRect) -> Path {
        let columns = (count + 1) / 2
        var path = Path(roundedRect: rect, cornerRadius: 2)
        for col in 0..<columns {
            let x = rect.minX + CGFloat(col) * rect.width / CGFloat(columns)
            if col > 0 {
                path.move(to: CGPoint(x:x,y:rect.minY))
                path.addLine(to: CGPoint(x:x,y:rect.maxY))
            }
            if col > 0 || count.isMultiple(of: 2) {
                path.move(to: CGPoint(x:x,y:rect.midY))
                path.addLine(to: CGPoint(x:x+rect.width/CGFloat(columns),y:rect.midY))
            }
        }
        return path
    }
}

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

struct RenameField: View {
    let item: Item
    let w: Workspace
    @State private var value = ""
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    var body: some View {
        TextField(L("Name"), text:$value, selection:$selection)
            .textFieldStyle(.roundedBorder)
            .onAppear {
                value = item.name
                let stem = item.folder ? value : (value as NSString).deletingPathExtension
                selection = TextSelection(range: value.startIndex..<value.index(value.startIndex,offsetBy:stem.count))
                focused = true
            }
            .onSubmit { w.rename(item, to:value) }
            .onExitCommand { w.renameURL = nil }
            .onChange(of:focused) {
                if !focused && w.message.isEmpty { w.rename(item, to:value) }
            }
            .onChange(of:w.message) { if w.message.isEmpty { focused = true } }
    }
}
