import SwiftUI

@MainActor enum ToolbarSearchChecks {
    static func run(query: () -> String, editing: () -> Bool, open: () -> Bool) async {
        NSApp.activate(ignoringOtherApps:true)
        try? await Task.sleep(for:.seconds(1))
        guard let window = NSApp.keyWindow,
              let item = window.toolbar?.items.first(where:{ $0.label == L("Search") }) else {
            fatalError("Missing browser toolbar")
        }
        for attempt in 0..<3 {
            if attempt == 1 {
                NSApp.sendEvent(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,
                    timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                    context:nil,characters:"f",charactersIgnoringModifiers:"f",isARepeat:false,keyCode:3)!)
            } else {
                guard let button = item.view else { fatalError("Missing search button") }
                let point = button.convert(NSPoint(x:button.bounds.midX,y:button.bounds.midY),to:nil)
                // Push in reverse order because both events go to the front of the queue.
                for kind in [NSEvent.EventType.leftMouseUp,.leftMouseDown] {
                    NSApp.postEvent(NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],
                        timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                        context:nil,eventNumber:1,clickCount:1,pressure:1)!,atStart:true)
                }
            }
            try? await Task.sleep(for:.milliseconds(450))
            guard let editor = window.firstResponder as? NSTextView, editing(), open() else {
                fatalError("Search lost focus on attempt \(attempt)")
            }
            editor.insertText("搜",replacementRange:NSRange(location:0,length:editor.string.utf16.count))
            precondition(query() == "搜")
            editor.doCommand(by:attempt == 0 ? #selector(NSResponder.insertNewline(_:)) : #selector(NSResponder.cancelOperation(_:)))
            try? await Task.sleep(for:.milliseconds(350))
            precondition(!editing() && !(window.firstResponder is NSTextView))
            precondition(attempt == 0 ? open() && query() == "搜" : !open() && query().isEmpty)
        }
        print("PASS browser toolbar click, input, Return, Command-F, Escape and reopen")
        exit(0)
    }
}
