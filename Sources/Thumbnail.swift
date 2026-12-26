import SwiftUI
import QuickLookThumbnailing

@MainActor final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private final class Entry {
        let item: Item
        let image: NSImage
        init(_ item: Item, _ image: NSImage) { self.item = item; self.image = image }
    }
    private let cache = NSCache<NSURL, Entry>()
    private var requests = [Item: Task<NSImage?, Never>]()
    private let generate: (URL) async -> NSImage?

    init(generate: @escaping (URL) async -> NSImage? = { url in
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 300, height: 240),
                                                   scale: 1, representationTypes: .all)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }) {
        self.generate = generate
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 256
    }

    func load(_ item: Item) async -> NSImage? {
        let key = item.url as NSURL
        if let saved = cache.object(forKey: key), saved.item == item { return saved.image }
        if let existing = requests[item] { return await existing.value }
        guard !Task.isCancelled else { return nil }
        let task = Task { await generate(item.url) }
        requests[item] = task
        defer { requests[item] = nil }
        guard let image = await task.value else { return nil }
        let cost = image.representations.reduce(0) { $0 + $1.pixelsWide * $1.pixelsHigh * 4 }
        cache.setObject(Entry(item, image), forKey: key, cost: cost)
        return image
    }
}

struct Thumbnail: View {
    let item: Item
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFit() }
            else { Image(systemName: item.folder ? "folder.fill" : "doc").foregroundStyle(.secondary) }
        }
        .task(id: item) {
            image = nil
            let thumbnail = item.folder ? nil : await ThumbnailCache.shared.load(item)
            if !Task.isCancelled { image = thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path) }
        }
    }
}
