import SwiftUI

struct RenameField: NSViewRepresentable {
    let item: Item
    let w: Workspace

    final class Editor: NSTextField, NSTextFieldDelegate {
        var owner: RenameField?
        var waitingForAlert = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { focusName() }
        }

        func focusName() {
            // Wait until SwiftUI has finished replacing the file cell and routing Return.
            DispatchQueue.main.async { [weak self] in
                guard let self, let owner, owner.w.renameURL == owner.item.url,
                      let window, window.makeFirstResponder(self),
                      let editor = currentEditor() else { return }
                let name = editor.string as NSString
                let length = owner.item.folder ? name.length : (name.deletingPathExtension as NSString).length
                editor.selectedRange = NSRange(location:0, length:length)
            }
        }

        func control(_ control:NSControl, textView:NSTextView, doCommandBy command:Selector) -> Bool {
            guard let owner else { return false }
            switch command {
            case #selector(NSResponder.insertNewline(_:)):
                owner.w.rename(owner.item, to:textView.string)
            case #selector(NSResponder.cancelOperation(_:)):
                owner.w.renameURL = nil
            default: return false
            }
            return true
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let owner, owner.w.message.isEmpty else { return }
            owner.w.rename(owner.item, to:stringValue)
        }
    }

    func makeNSView(context: Context) -> Editor {
        let field = Editor()
        field.owner = self
        field.stringValue = item.name
        field.isEditable = true
        field.usesSingleLineMode = true
        field.bezelStyle = .roundedBezel
        field.delegate = field
        field.setContentCompressionResistancePriority(.defaultLow, for:.horizontal)
        field.setAccessibilityLabel(L("Name"))
        return field
    }

    func updateNSView(_ field: Editor, context: Context) {
        field.owner = self
        if field.waitingForAlert && w.message.isEmpty { field.focusName() }
        field.waitingForAlert = !w.message.isEmpty
    }
}
