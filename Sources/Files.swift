import Foundation
import UniformTypeIdentifiers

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
        let keys: Set<URLResourceKey> = [.isDirectoryKey,.isPackageKey,.contentModificationDateKey,.fileSizeKey]
        var types: [String: (Bool, Bool)] = [:]
        let urls = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles)
        return try urls.map { url in
            try Task.checkCancellation()
            let v = try? url.resourceValues(forKeys:keys)
            let ext = url.pathExtension.lowercased()
            let folder = v?.isDirectory == true && v?.isPackage != true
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
    static func target(_ dir:URL, _ name:String) throws -> URL {
        guard !name.isEmpty, ![".",".."].contains(name), !name.contains("/"), !name.contains("\0") else { throw Problem("文件名无效") }
        let url = dir.appendingPathComponent(name)
        guard !fm.fileExists(atPath:url.path) else { throw Problem("已存在同名文件：\(name)，未覆盖。") }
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
        throw Problem("没有可用的文件名")
    }
    static func move(_ source:URL, to dest:URL) throws {
        let root = source.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        guard !dest.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(dest.lastPathComponent).standardizedFileURL.path.hasPrefix(root) else { throw Problem("无法移入自身") }
        try fm.moveItem(at:source,to:dest)
    }
    static func trash(_ url:URL) throws -> URL {
        var result:NSURL?
        try fm.trashItem(at:url,resultingItemURL:&result)
        guard let result else { throw Problem("废纸篓无法提供恢复路径") }
        return result as URL
    }
}

struct Change {
    let current:URL
    let original:URL?
    private let inode: NSNumber?
    init(_ url:URL,_ old:URL?) {
        current = url
        original = old
        inode = (try? Files.fm.attributesOfItem(atPath:url.path)[.systemFileNumber]) as? NSNumber
    }
    func undo() throws {
        let info = try Files.fm.attributesOfItem(atPath:current.path)
        guard let inode, info[.systemFileNumber] as? NSNumber == inode else { throw Problem("文件身份已变化，无法撤销") }
        if let original { try Files.move(current,to:original) }
        else {
            if info[.type] as? FileAttributeType == .typeDirectory, !(try Files.fm.contentsOfDirectory(atPath:current.path)).isEmpty { throw Problem("文件夹非空，已保留") }
            _ = try Files.trash(current)
        }
    }
}
