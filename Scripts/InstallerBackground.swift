import AppKit

let file = URL(fileURLWithPath:CommandLine.arguments[1])
if CommandLine.arguments[2] == "write" {
    let data = try file.bookmarkData(options:[.minimalBookmark,.withoutImplicitSecurityScope])
    FileHandle.standardOutput.write(data)
} else {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    var stale = false
    let target = try URL(resolvingBookmarkData:data,options:[.withoutUI,.withoutMounting],
                         relativeTo:nil,bookmarkDataIsStale:&stale)
    guard !stale, target.standardizedFileURL == file.standardizedFileURL,
          let image = NSImage(contentsOf:target), image.isValid,
          image.representations.contains(where:{ $0.pixelsWide == 660 }),
          image.representations.contains(where:{ $0.pixelsWide == 1320 }) else {
        print("Invalid Finder background",target.lastPathComponent,"stale:",stale)
        exit(1)
    }
}
