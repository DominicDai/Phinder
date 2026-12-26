import SwiftUI
import UniformTypeIdentifiers

// Only this process may supply a batch. Ordinary file URLs remain interoperable with Finder.
struct FileDrag: Transferable, Codable {
    let urls: [URL]
    static let selectionType = UTType(exportedAs: "app.phinder.desktop.selection", conformingTo: .data)
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: selectionType)
            .visibility(.ownProcess)
        ProxyRepresentation(exporting: { $0.urls[0] }, importing: { FileDrag(urls: [$0]) })
    }
}

struct CellBounds: PreferenceKey {
    static let defaultValue: [URL: CGRect] = [:]
    static func reduce(value: inout [URL: CGRect], nextValue: () -> [URL: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct Marquee: ViewModifier {
    let pane: Pane
    let activate: () -> Void
    @State private var frames: [URL: CGRect] = [:]
    @State private var start: Set<URL>?
    @GestureState private var rect: CGRect?

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { pane.selected = []; pane.anchor = nil; activate() }
                    .gesture(DragGesture(minimumDistance: 4)
                        .updating($rect) { drag, region, _ in
                            region = Self.region(drag)
                        }.onChanged { drag in
                            if start == nil {
                                activate()
                                pane.anchor = nil
                                start = NSEvent.modifierFlags.contains(.command) ? pane.selected : []
                            }
                            let region = Self.region(drag)
                            pane.selected = (start ?? []).union(frames.compactMap { region.intersects($0.value) ? $0.key : nil })
                        }.onEnded { _ in start = nil })
            }
            .onPreferenceChange(CellBounds.self) { frames = $0 }
            .overlay(alignment: .topLeading) {
                if let rect {
                    Rectangle().fill(Color.accentColor.opacity(0.12))
                        .border(Color.accentColor).frame(width:rect.width,height:rect.height)
                        .offset(x:rect.minX,y:rect.minY).allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: ObjectIdentifier(pane))
    }

    static func region(_ drag: DragGesture.Value) -> CGRect {
        CGRect(origin:drag.startLocation, size:drag.translation).standardized
    }
}
