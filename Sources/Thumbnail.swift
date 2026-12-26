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
    private typealias Waiter = CheckedContinuation<NSImage?, Never>
    private var waiters = [Item: [UUID: Waiter]]()
    private var pending = [Item]()
    private var running = Set<Item>()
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
        guard !Task.isCancelled else { return nil }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if waiters[item] == nil && !running.contains(item) { pending.append(item) }
                waiters[item, default: [:]][id] = continuation
                schedule()
            }
        } onCancel: {
            Task { @MainActor in self.cancel(item, id) }
        }
    }

    private func cancel(_ item: Item, _ id: UUID) {
        guard let waiter = waiters[item]?.removeValue(forKey: id) else { return }
        waiter.resume(returning: nil)
        if waiters[item]?.isEmpty == true {
            waiters[item] = nil
            if !running.contains(item) { pending.removeAll { $0 == item } }
        }
    }

    private func schedule() {
        while running.count < 4, !pending.isEmpty {
            let item = pending.removeFirst()
            running.insert(item)
            Task {
                let image = await generate(item.url)
                running.remove(item)
                if let image {
                    let cost = image.representations.reduce(0) { $0 + $1.pixelsWide * $1.pixelsHigh * 4 }
                    cache.setObject(Entry(item, image), forKey: item.url as NSURL, cost: cost)
                }
                waiters.removeValue(forKey: item)?.values.forEach { $0.resume(returning: image) }
                schedule()
            }
        }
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
