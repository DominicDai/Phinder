import Foundation
@main struct Checks {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Files.fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? Files.fm.removeItem(at:root) }
        for (old, new, folder) in [("照片.Raw.JPG","照片.raw.jpg",false), ("Album","ALBUM",true)] {
            let source = root.appendingPathComponent(old, isDirectory:folder)
            if folder { try Files.fm.createDirectory(at:source,withIntermediateDirectories:false) }
            else { try Data([1]).write(to:source) }
            let dest = try Files.target(root,new,renaming:source)
            if !Files.fm.fileExists(atPath:dest.path) {
                try Data([2]).write(to:dest)
                do { try Files.move(source,to:dest); fatalError("overwrote case variant") } catch {}
                let bytes = try Data(contentsOf:dest)
                precondition(bytes == Data([2]))
                try Files.fm.removeItem(at:dest)
            }
            try Files.move(source,to:dest)
            let names = try Files.fm.contentsOfDirectory(atPath:root.path)
            precondition(names == [new])
            try Change(dest,source).undo()
            let restored = try Files.fm.contentsOfDirectory(atPath:root.path)
            precondition(restored == [old])
            try Files.fm.removeItem(at:source)
        }
        print("PASS case rename and undo")
        let src = root.appendingPathComponent("input.MOV")
        try Data([1,2,3]).write(to:src)
        let date = Date(timeIntervalSince1970:0)
        let zone = TimeZone(secondsFromGMT:0)!
        let a = try Files.stamped(src,date:date,zone:zone)
        precondition(a.lastPathComponent == "1970.01.01_000000.MOV")
        try Data([4]).write(to:a)
        let b = try Files.stamped(src,date:date,zone:zone)
        precondition(b.lastPathComponent == "1970.01.01_000000_01.MOV")
        try Files.move(src,to:b)
        let change = Change(b,src)
        try Data([8]).write(to:src)
        do { try change.undo(); fatalError("overwrote") } catch {}
        try Files.fm.removeItem(at:src)
        try change.undo()
        let items = try Item.scan(root)
        precondition(items.count == 2 && items.allSatisfy(\.video))
        precondition((try? Files.target(root,"../escape")) == nil)
        print("PASS naming, collision, undo, filtering, path safety")
        let edited = root.appendingPathComponent("edited.mov")
        try Files.fm.copyItem(at:src,to:edited)
        let copy = Change(edited,nil)
        let originalStamp = try FileStamp(edited)
        let handle = try FileHandle(forWritingTo:edited)
        try handle.write(contentsOf:Data([7,8,9]))
        try handle.close()
        try Files.fm.setAttributes([.modificationDate:date],ofItemAtPath:edited.path)
        precondition(originalStamp.sameFile(edited))
        do { try copy.undo(); fatalError("discarded edited copy") }
        catch { precondition(error.localizedDescription.contains(edited.lastPathComponent)) }
        let preserved = try Data(contentsOf:edited)
        precondition(preserved == Data([7,8,9]))

        let old = root.appendingPathComponent("old.mov")
        let moved = Change(edited,old)
        try Data([1,2,3,4]).write(to:edited)
        try Files.fm.setAttributes([.modificationDate:date],ofItemAtPath:edited.path)
        do { try moved.undo(); fatalError("size change ignored") } catch {}
        let replaced = Change(edited,old)
        try Files.fm.moveItem(at:edited,to:root.appendingPathComponent("saved.mov"))
        try Data([4,3,2,1]).write(to:edited)
        try Files.fm.setAttributes([.modificationDate:date],ofItemAtPath:edited.path)
        do { try replaced.undo(); fatalError("moved replacement") } catch {}
        precondition(!Files.fm.fileExists(atPath:old.path))
        let folder = root.appendingPathComponent("folder",isDirectory:true)
        try Files.fm.createDirectory(at:folder,withIntermediateDirectories:false)
        let created = Change(folder,nil)
        let child = folder.appendingPathComponent(".hidden")
        try Data([8]).write(to:child)
        do { try created.undo(); fatalError("discarded nonempty folder") } catch {}
        precondition(Files.fm.fileExists(atPath:child.path))
        print("PASS undo preserves edited copy, resized file, replacement and hidden child")
        if CommandLine.arguments.contains("--trash") {
            try Files.fm.removeItem(at:child)
            try created.undo()
            precondition(!Files.fm.fileExists(atPath:folder.path))
            let trashed = try Files.trash(src)
            try Change(trashed,src).undo()
            let bytes = try Data(contentsOf:src)
            precondition(bytes == Data([1,2,3]))
            print("PASS Trash restore")
        }
    }
}
