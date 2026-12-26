import SwiftUI

struct About: View {
    private static let panel: NSWindow = {
        let view = NSHostingView(rootView: About())
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = L("About Phinder")
        window.contentView = view
        window.center()
        return window
    }()

    static func show() { panel.makeKeyAndOrderFront(nil) }

    var body: some View {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Phinder").font(.system(size: 25, weight: .semibold))
                    Text(LF("Version %@ (Build %@)",version,build)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 13) {
                GridRow {
                    Text(L("Running")).foregroundStyle(.secondary)
                    Text(Architecture.running).fontWeight(.medium)
                }
                Divider()
                GridRow {
                    Text(L("Package")).foregroundStyle(.secondary)
                    Text(Architecture.package(Bundle.main.executableArchitectures))
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(16)
            .frame(minWidth: 390)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        }
        .textSelection(.enabled)
        .padding(24)
        .fixedSize()
    }
}
