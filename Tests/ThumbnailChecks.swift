import AppKit

@main struct ThumbnailChecks {
    @MainActor static func main() async throws {
        let root = Files.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Files.fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? Files.fm.removeItem(at:root) }
        let url = root.appendingPathComponent("sample.jpg")
        try Data([0]).write(to:url)
        let item = try Item.scan(root)[0]
        var calls = 0
        let cache = ThumbnailCache { _ in
            calls += 1
            await Task.yield()
            return NSImage(size: NSSize(width: 10, height: 10))
        }
        async let a = cache.load(item)
        async let b = cache.load(item)
        let pair = await (a,b)
        let hit = await cache.load(item)
        precondition(calls == 1 && hit != nil && pair.0 === pair.1 && hit === pair.0)
        try Data([1,2]).write(to:url)
        let changed = try Item.scan(root)[0]
        let fresh = await cache.load(changed)
        precondition(calls == 2 && fresh !== hit)
        print("PASS shared thumbnail request, cache hit and invalidation")
    }
}
