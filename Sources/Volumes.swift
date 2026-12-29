import AppKit
import SwiftUI

struct RemovableVolume: Equatable {
    let url: URL
    let device: dev_t

    init?(_ url: URL) {
        guard url.isFileURL, url.path != "/", url.deletingLastPathComponent().path == "/Volumes",
              let values = try? url.resourceValues(forKeys:[.isVolumeKey,.volumeIsLocalKey,.volumeIsEjectableKey,.volumeIsRemovableKey]),
              values.isVolume == true, values.volumeIsLocal == true,
              values.volumeIsEjectable == true || values.volumeIsRemovable == true,
              let id = try? FileManager.default.attributesOfFileSystem(forPath:url.path)[.systemNumber] as? NSNumber
        else { return nil }
        self.url = url
        device = id.int32Value
    }

    func eject() throws {
        guard RemovableVolume(URL(fileURLWithPath:url.path,isDirectory:true)) == self else {
            throw CocoaError(.fileNoSuchFile)
        }
        try NSWorkspace.shared.unmountAndEjectDevice(at:url)
    }
}

struct VolumeList<Row:View>: View {
    let w: Workspace
    let row: (URL) -> Row
    @State private var disks = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:nil,options:.skipHiddenVolumes) ?? []
    @State private var ejecting: URL?
    private let center = NSWorkspace.shared.notificationCenter

    private func reload() {
        disks = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:nil,options:.skipHiddenVolumes) ?? []
    }

    var body: some View {
        ForEach(disks,id:\.self) { url in
            row(url).contextMenu {
                if let disk = RemovableVolume(url) {
                    Button(LF("Eject “%@”",url.lastPathComponent),systemImage:"eject") {
                        guard ejecting == nil else { return }
                        ejecting = url
                        Task {
                            defer { ejecting = nil; reload() }
                            do { try await Task.detached { try disk.eject() }.value }
                            catch { w.message = LF("Could not eject “%@”. %@",url.lastPathComponent,error.localizedDescription) }
                        }
                    }.disabled(ejecting != nil || w.busy)
                }
            }
        }
        .onReceive(center.publisher(for:NSWorkspace.didMountNotification)) { _ in reload() }
        .onReceive(center.publisher(for:NSWorkspace.didUnmountNotification)) { _ in reload() }
        .onReceive(center.publisher(for:NSWorkspace.didRenameVolumeNotification)) { _ in reload() }
    }
}
