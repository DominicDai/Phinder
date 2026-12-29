import Foundation

@main struct QueueBenchmark {
    static func main() {
        let clock = ContinuousClock()
        for count in [100,1000] {
            let urls = (0..<count).map { URL(fileURLWithPath:"/tmp/Phinder-queue-\($0).mov") }
            let pending = urls.map { [$0] }
            for _ in 0..<3 {
                let begin = clock.now
                let old = urls.filter { url in pending.contains { $0.contains(url) } }
                let middle = clock.now
                let locked = Set(pending.joined())
                let new = urls.filter { locked.contains($0) }
                let end = clock.now
                precondition(old == new && new.count == count)
                print(count,begin.duration(to:middle),middle.duration(to:end))
            }
        }
    }
}
