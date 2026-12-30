import Foundation
import UniformTypeIdentifiers

struct FileStamp: Equatable {
    let kind:mode_t
    let volume:dev_t
    let inode:ino_t
    let size:Int
    let seconds:Int
    let nanos:Int

    init(_ url:URL) throws {
        var info = stat()
        guard lstat(url.path,&info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            throw Problem(L("Cannot verify file identity."))
        }
        self.init(info)
    }

    // Undo operates on directory entries, including the link itself, never its target.
    fileprivate static func undoStamp(_ url:URL) -> Self? {
        var info = stat()
        guard lstat(url.path,&info) == 0 else { return nil }
        let kind = info.st_mode & S_IFMT
        guard kind == S_IFREG || kind == S_IFDIR || kind == S_IFLNK else { return nil }
        return Self(info)
    }

    private init(_ info:stat) {
        kind = info.st_mode & S_IFMT
        volume = info.st_dev
        inode = info.st_ino
        // Child operations change directory metadata even after they are undone.
        size = kind == S_IFDIR ? 0 : Int(info.st_size)
        seconds = kind == S_IFDIR ? 0 : info.st_mtimespec.tv_sec
        nanos = kind == S_IFDIR ? 0 : info.st_mtimespec.tv_nsec
    }
    func sameFile(_ url:URL) -> Bool {
        guard let current = try? Self(url) else { return false }
        return volume == current.volume && inode == current.inode
    }
}

// Only the short-lived replacement recovery folder is private.
final class ActiveRecoveryFolder {
    private static let lock = NSLock()
    private static var names = Set<String>()
    let url:URL
    init(_ url:URL) {
        self.url = url
        _ = Self.lock.withLock { Self.names.insert(url.standardizedFileURL.path) }
    }
    deinit { _ = Self.lock.withLock { Self.names.remove(url.standardizedFileURL.path) } }
    static func snapshot() -> Set<String> { lock.withLock { names } }
}

struct Item: Identifiable, Hashable {
    let url: URL
    let folder: Bool
    let photo: Bool
    let video: Bool
    let date: Date
    let size: Int
    var id: URL { url }
    let name: String
    static func scan(_ dir: URL) throws -> [Item] {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey,.isDirectoryKey,.isPackageKey,.contentModificationDateKey,.fileSizeKey]
        var types: [String: (Bool, Bool)] = [:]
        let urls = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles)
        let active = ActiveRecoveryFolder.snapshot()
        return try urls.compactMap { url -> Item? in
            if !active.isEmpty && active.contains(url.standardizedFileURL.path) { return nil }
            try Task.checkCancellation()
            let v = try? url.resourceValues(forKeys:keys)
            let ext = url.pathExtension.lowercased()
            let target = v?.isSymbolicLink == true
                ? try? url.resolvingSymlinksInPath().resourceValues(forKeys:[.isDirectoryKey,.isPackageKey]) : v
            let folder = target?.isDirectory == true && target?.isPackage != true
            let kind: (Bool, Bool)
            if folder {
                kind = (false, false)
            } else if let known = types[ext] {
                kind = known
            } else {
                let type = UTType(filenameExtension:ext)
                kind = (type?.conforms(to:.image) == true || ["jpg","jpeg","heic","png","dng"].contains(ext),
                        type?.conforms(to:.movie) == true || ["mov","mp4","m4v","mkv","avi"].contains(ext))
                if !ext.isEmpty { types[ext] = kind }
            }
            var media = kind
            if !folder && !kind.0 && !kind.1 && ext.isEmpty,
               let type = try? url.resourceValues(forKeys:[.contentTypeKey]).contentType {
                media = (type.conforms(to:.image), type.conforms(to:.movie))
            }
            return Item(url:url, folder:folder, photo:media.0, video:media.1,
                        date:v?.contentModificationDate ?? .distantPast, size:v?.fileSize ?? 0,
                        name:url.lastPathComponent)
        }
    }
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text:String) { errorDescription = text }
}

enum Files {
    static let fm = FileManager.default

    static func sidebarDirectory(_ key: String, home: URL = fm.homeDirectoryForCurrentUser) -> URL {
        key.isEmpty ? home : home.appendingPathComponent(key, isDirectory: true)
    }
    static func cloudFolders(in root: URL = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/CloudStorage", isDirectory:true)) -> [URL] {
        let entries = try? fm.contentsOfDirectory(at:root, includingPropertiesForKeys:[.isDirectoryKey], options:.skipsHiddenFiles)
        return (entries ?? []).filter {
            !$0.lastPathComponent.lowercased().hasPrefix("icloud") &&
            (try? $0.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true
        }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func target(_ dir:URL, _ name:String, renaming source:URL? = nil) throws -> URL {
        guard !name.isEmpty, ![".",".."].contains(name), !name.contains("/"), !name.contains("\0") else { throw Problem(L("Invalid filename.")) }
        let url = dir.appendingPathComponent(name)
        if let source, isCaseRename(source, url) { return url }
        guard !fm.fileExists(atPath:url.path) else { throw Problem(LF("“%@” already exists. Nothing was overwritten.",name)) }
        return url
    }
    static func stamped(_ source:URL, date:Date, zone:TimeZone = .current) throws -> URL {
        let format = DateFormatter()
        format.locale = Locale(identifier:"en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "yyyy.MM.dd_HHmmss"
        let stem = format.string(from:date)
        for i in 0...99999 {
            let suffix = i == 0 ? "" : String(format:"_%02d",i)
            let name = stem + suffix + "." + source.pathExtension
            if source.lastPathComponent == name { return source }
            if let result = try? target(source.deletingLastPathComponent(),name) { return result }
        }
        throw Problem(L("No available filename."))
    }
    private static func isCaseRename(_ source:URL, _ dest:URL) -> Bool {
        source.deletingLastPathComponent().path == dest.deletingLastPathComponent().path &&
        source.lastPathComponent != dest.lastPathComponent &&
        source.lastPathComponent.caseInsensitiveCompare(dest.lastPathComponent) == .orderedSame
    }

    static func renameExclusive(_ source:URL, to dest:URL) throws {
        guard renamex_np(source.path, dest.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if code == EEXIST { throw Problem(LF("“%@” already exists. Nothing was overwritten.",dest.lastPathComponent)) }
            throw POSIXError(POSIXErrorCode(rawValue:code) ?? .EIO)
        }
    }

    static func move(_ source:URL, to dest:URL) throws {
        if isCaseRename(source, dest) {
            // Let the filesystem distinguish a spelling change from a separate entry.
            try renameExclusive(source,to:dest)
            return
        }
        let root = source.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        guard !dest.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(dest.lastPathComponent).standardizedFileURL.path.hasPrefix(root) else { throw Problem(L("Cannot move a folder into itself.")) }
        try fm.moveItem(at:source,to:dest)
    }
    static func trash(_ url:URL) throws -> URL {
        var result:NSURL?
        try fm.trashItem(at:url,resultingItemURL:&result)
        guard let result else { throw Problem(L("Trash did not provide a recovery path.")) }
        return result as URL
    }
}

struct Change {
    let current:URL
    let original:URL?
    private let stamp: FileStamp?
    init(_ url:URL,_ old:URL?) {
        current = url
        original = old
        stamp = FileStamp.undoStamp(url)
    }
    func undo() throws {
        guard let stamp, FileStamp.undoStamp(current) == stamp else {
            throw Problem(LF("Cannot undo. “%@” changed or could not be verified.",current.lastPathComponent))
        }
        if let original { try Files.move(current,to:original) }
        else {
            if stamp.kind == S_IFDIR, !(try Files.fm.contentsOfDirectory(atPath:current.path)).isEmpty { throw Problem(L("Folder is not empty and was preserved.")) }
            _ = try Files.trash(current)
        }
    }
}

extension URL {
    // Preserve the exact URL of normal folders, including symlinks and directory flags.
    var navigationDirectory: URL {
        absoluteString.hasSuffix("//") ? standardizedFileURL : self
    }
}
