import Darwin
import Foundation

/// A cross-volume rename is impossible. Copy into a private directory on the
/// destination volume, verify, publish exclusively, then retire the original.
/// The caller owns both pinned parent descriptors for the entire operation.
struct VolumeTransfer {
    let source: Int32
    let target: Int32
    let sourceName: String
    let targetName: String

    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let directory: Bool
        let size: off_t
        let modified: timespec
        let changed: timespec

        init(_ info: stat) throws {
            let type = info.st_mode & S_IFMT
            guard type == S_IFDIR || (type == S_IFREG && info.st_nlink == 1) else { throw MoveError.unsafeTree }
            guard info.st_flags & UInt32(SF_DATALESS) == 0 else { throw MoveError.cloud }
            device = info.st_dev
            inode = info.st_ino
            directory = type == S_IFDIR
            size = info.st_size
            modified = info.st_mtimespec
            changed = info.st_ctimespec
        }

        static func == (lhs: Stamp, rhs: Stamp) -> Bool {
            lhs.device == rhs.device && lhs.inode == rhs.inode && lhs.directory == rhs.directory
                && lhs.size == rhs.size && lhs.modified.tv_sec == rhs.modified.tv_sec
                && lhs.modified.tv_nsec == rhs.modified.tv_nsec && lhs.changed.tv_sec == rhs.changed.tv_sec
                && lhs.changed.tv_nsec == rhs.changed.tv_nsec
        }
    }

    private struct Node {
        let original: Stamp
        let staged: Stamp
    }

    private func metadata(_ parent: Int32, _ name: String) throws -> stat {
        var info = stat()
        guard fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw MoveError.system(errno) }
        return info
    }

    private func stamp(_ fd: Int32) throws -> Stamp {
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw MoveError.system(errno) }
        return try Stamp(info)
    }

    private func children(_ fd: Int32) throws -> [String] {
        let handle = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard handle >= 0 else { throw MoveError.system(errno) }
        guard let stream = fdopendir(handle) else {
            let code = errno
            close(handle)
            throw MoveError.system(code)
        }
        defer { closedir(stream) }
        var names = [String]()
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                if errno != 0 { throw MoveError.system(errno) }
                return names
            }
            let length = Int(entry.pointee.d_namlen)
            guard let name = withUnsafeBytes(of: entry.pointee.d_name, { bytes in
                String(bytes: bytes.prefix(length), encoding: .utf8)
            }) else { throw MoveError.unsafeTree }
            if name != "." && name != ".." { names.append(name) }
        }
    }

    private func verifyBytes(_ original: Int32, _ copy: Int32, size: off_t) throws {
        let a = FileHandle(fileDescriptor: original, closeOnDealloc: false)
        let b = FileHandle(fileDescriptor: copy, closeOnDealloc: false)
        try a.seek(toOffset: 0)
        try b.seek(toOffset: 0)
        var remaining = size
        while remaining > 0 {
            let chunk = Int(min(remaining, 1024 * 1024))
            guard let bytes = try a.read(upToCount: chunk), bytes.count == chunk,
                  try b.read(upToCount: chunk) == bytes else { throw MoveError.verification }
            remaining -= off_t(chunk)
        }
    }

    private func copy(_ name: String, from parent: Int32, into destination: Int32,
                      device: dev_t, relative: String, snapshot: inout [String: Node]) throws {
        let before = try Stamp(metadata(parent, name))
        guard before.device == device, snapshot[relative] == nil else { throw MoveError.unsafeTree }
        let input = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard input >= 0 else { throw MoveError.system(errno) }
        defer { close(input) }
        guard try stamp(input) == before else { throw MoveError.changed }
        let output: Int32
        if before.directory {
            guard mkdirat(destination, name, 0o700) == 0 else { throw MoveError.system(errno) }
            output = openat(destination, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        } else {
            output = openat(destination, name, O_CREAT | O_EXCL | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        }
        guard output >= 0 else { throw MoveError.system(errno) }
        defer { close(output) }
        if before.directory {
            for child in try children(input) {
                try copy(child, from: input, into: output, device: device,
                         relative: relative + "/" + child, snapshot: &snapshot)
            }
        }
        let flags = before.directory ? COPYFILE_METADATA : COPYFILE_ALL
        guard fcopyfile(input, output, nil, UInt32(flags)) == 0 else { throw MoveError.system(errno) }
        if !before.directory {
            guard fsync(output) == 0 else { throw MoveError.system(errno) }
            guard try stamp(output).size == before.size else { throw MoveError.verification }
            try verifyBytes(input, output, size: before.size)
        }
        guard try stamp(input) == before else { throw MoveError.changed }
        snapshot[relative] = Node(original: before, staged: try stamp(output))
    }

    // A sibling can change after it was copied. Check the entire source tree a
    // second time before sending anything to Trash, including hidden entries.
    private func verify(_ name: String, in parent: Int32, against staged: Int32, relative: String,
                        snapshot: inout [String: Node]) throws {
        let actual = try Stamp(metadata(parent, name))
        guard let node = snapshot.removeValue(forKey: relative), node.original == actual else { throw MoveError.changed }
        guard try Stamp(metadata(staged, name)) == node.staged else { throw MoveError.verification }
        if actual.directory {
            let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw MoveError.system(errno) }
            defer { close(fd) }
            let copy = openat(staged, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard copy >= 0 else { throw MoveError.system(errno) }
            defer { close(copy) }
            let names = try children(fd)
            guard try children(copy).count == names.count else { throw MoveError.verification }
            for child in names {
                try verify(child, in: fd, against: copy, relative: relative + "/" + child, snapshot: &snapshot)
            }
            guard try stamp(fd) == actual, try stamp(copy) == node.staged else { throw MoveError.changed }
        }
    }

    func run(sourcePath: String, targetPath: String, verifyParents: () throws -> Void) throws -> stat {
        let staging = ".right-click-cut-" + UUID().uuidString
        guard mkdirat(target, staging, 0o700) == 0 else { throw MoveError.system(errno) }
        let stage = openat(target, staging, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard stage >= 0 else {
            let code = errno
            _ = unlinkat(target, staging, AT_REMOVEDIR)
            throw MoveError.system(code)
        }
        var published = false
        defer {
            // Only clean up our own staging entry. Published copies are never removed.
            if !published { _ = removefileat(stage, sourceName, nil, UInt32(REMOVEFILE_RECURSIVE)) }
            close(stage)
            _ = unlinkat(target, staging, AT_REMOVEDIR)
        }
        var snapshot = [String: Node]()
        let original = try Stamp(metadata(source, sourceName))
        try copy(sourceName, from: source, into: stage, device: original.device,
                 relative: "", snapshot: &snapshot)
        guard snapshot[""]?.original == original else { throw MoveError.changed }
        try verify(sourceName, in: source, against: stage, relative: "", snapshot: &snapshot)
        guard snapshot.isEmpty else { throw MoveError.changed }
        try verifyParents()
        let staged = try metadata(stage, sourceName)
        guard renameatx_np(stage, sourceName, target, targetName, UInt32(RENAME_EXCL)) == 0 else {
            throw errno == EEXIST ? MoveError.conflict : MoveError.system(errno)
        }
        published = true
        do {
            try verifyParents()
            guard try Stamp(metadata(source, sourceName)) == original else { throw MoveError.changed }
            let final = try metadata(target, targetName)
            guard final.st_dev == staged.st_dev, final.st_ino == staged.st_ino,
                  final.st_size == staged.st_size else { throw MoveError.verification }
            try FileManager.default.trashItem(at: URL(fileURLWithPath: sourcePath), resultingItemURL: nil)
            return final
        } catch {
            throw MoveError.copyKept(targetPath)
        }
    }
}
