import SwiftUI

@main struct AboutChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: About())
        let size = host.fittingSize
        precondition(size.width >= 438 && size.width < 700 && size.height < 300)
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let width = ([Architecture.running, Architecture.package([NSNumber(value: CPU_TYPE_ARM64), NSNumber(value: CPU_TYPE_X86_64)])] as [NSString]).map { $0.size(withAttributes:[.font:font]).width }.max()!
        precondition(size.width - 48 - 32 - 24 - 60 >= width)
        print("PASS About size", size, "widest value", width)
    }
}
