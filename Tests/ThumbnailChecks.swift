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
        for i in 0..<8 { try Data([0]).write(to:root.appendingPathComponent("\(i).jpg")) }
        let items = try Item.scan(root)
        var blocked = [CheckedContinuation<Void, Never>]()
        var started = [URL]()
        var release = false
        let limited = ThumbnailCache { url in
            started.append(url)
            if !release { await withCheckedContinuation { blocked.append($0) } }
            return NSImage(size: NSSize(width: 10, height: 10))
        }
        let jobs = items.prefix(4).map { item in Task { await limited.load(item) } }
        while blocked.count < 4 { await Task.yield() }
        let shared = Task { await limited.load(items[0]) }
        let stale = Task { await limited.load(items[4]) }
        let rest = items.dropFirst(5).map { item in Task { await limited.load(item) } }
        await Task.yield()
        jobs[0].cancel()
        stale.cancel()
        let dropped = await stale.value
        let left = await jobs[0].value
        precondition(dropped == nil && left == nil && started.count == 4)
        release = true
        blocked.forEach { $0.resume() }
        for job in jobs.dropFirst() + [shared] + rest {
            let result = await job.value
            precondition(result != nil)
        }
        precondition(started.count == 8 && !started.contains(items[4].url))
        print("PASS four concurrent thumbnails, queued cancellation and shared subscriber")
        print("PASS shared thumbnail request, cache hit and invalidation")
    }
}
