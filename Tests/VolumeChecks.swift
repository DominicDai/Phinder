import AppKit

@main struct VolumeChecks {
    static func main() async throws {
        precondition(RemovableVolume(URL(fileURLWithPath:"/")) == nil)
        precondition(RemovableVolume(FileManager.default.temporaryDirectory) == nil)
        guard let name = ProcessInfo.processInfo.environment["PHINDER_TEST_VOLUME"],
              name.hasPrefix("PhinderTest-"), UUID(uuidString:String(name.dropFirst(12))) != nil else { return }
        let url = URL(fileURLWithPath:"/Volumes/"+name,isDirectory:true)
        guard let volume = RemovableVolume(url),
              try String(contentsOf:url.appendingPathComponent("test-marker"),encoding:.utf8) == name
        else { throw CocoaError(.fileReadUnknown) }
        try await Task.detached { try volume.eject() }.value
        for _ in 0..<50 where FileManager.default.fileExists(atPath:url.path) {
            try await Task.sleep(for:.milliseconds(100))
        }
        precondition(!FileManager.default.fileExists(atPath:url.path))
        print("PASS temporary DMG eject")
    }
}
