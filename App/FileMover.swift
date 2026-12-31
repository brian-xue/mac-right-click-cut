import Darwin
import Foundation

enum MoveError: LocalizedError, Equatable {
    case invalidSelection, invalidPath, unauthorized, changed, unsupported, sameFolder, descendant, conflict, system(Int32)

    var errorDescription: String? {
        switch self {
        case .invalidSelection: "Choose up to \(MoveRequest.limit) files or folders in Finder and try Cut again."
        case .invalidPath: "This path is too long or contains unsupported characters."
        case .unauthorized: "Use Add Folders to allow the source parent and destination, then try again."
        case .changed: "An item or folder changed. Check your allowed folders and choose Cut again."
        case .unsupported: "Choose ordinary local files and folders on the same volume. Links are unsupported."
        case .sameFolder: "This item is already in the destination."
        case .descendant: "A folder cannot move into itself or one of its subfolders."
        case .conflict: "That name is taken. Both items were kept."
        case .system(let code): String(cString: strerror(code))
        }
    }
}

private struct FileID: Codable, Equatable {
    let device: dev_t
    let inode: ino_t

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
    }
}

// POSIX paths have byte boundaries, including when a name starts with a combining mark.
private let separator = UInt8(ascii: "/")

private func validate(_ path: String) throws {
    let controls = CharacterSet.controlCharacters.union(.newlines)
    guard path.utf8.first == separator, path.utf8.count < MAXPATHLEN,
          path.rangeOfCharacter(from: controls) == nil,
          path.utf8.dropFirst().split(separator: separator, omittingEmptySubsequences: false)
            .allSatisfy({ !$0.isEmpty && !$0.elementsEqual(".".utf8) && !$0.elementsEqual("..".utf8) })
    else { throw MoveError.invalidPath }
    let lower = path.lowercased() + "/"
    guard !lower.contains("/library/cloudstorage/"), !lower.contains("/library/mobile documents/")
    else { throw MoveError.unsupported }
}

private final class Directory {
    let fd: Int32
    let id: FileID

    init(_ path: String, relativeTo parent: Directory? = nil) throws {
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC
        let handle = withExtendedLifetime(parent) {
            openat(parent?.fd ?? AT_FDCWD, path, flags)
        }
        guard handle >= 0 else { throw MoveError.system(errno) }
        var info = stat()
        var volume = statfs()
        guard fstat(handle, &info) == 0, fstatfs(handle, &volume) == 0 else {
            let code = errno
            close(handle)
            throw MoveError.system(code)
        }
        guard volume.f_flags & UInt32(MNT_LOCAL) != 0,
              parent == nil || parent?.id.device == info.st_dev else {
            close(handle)
            throw MoveError.unsupported
        }
        fd = handle
        id = FileID(info)
    }

    deinit { close(fd) }

    func item(_ name: String) throws -> FileID {
        var info = stat()
        guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw MoveError.system(errno) }
        let kind = info.st_mode & S_IFMT
        guard (kind == S_IFREG || kind == S_IFDIR), info.st_dev == id.device else {
            throw MoveError.unsupported
        }
        return FileID(info)
    }

    func move(_ name: String, to target: Directory) throws {
        // Keep both descriptors open until errno has been inspected. Never fall
        // back to a replacing rename or to copy-and-delete.
        defer { withExtendedLifetime((self, target)) {} }
        guard renameatx_np(fd, name, target.fd, name, UInt32(RENAME_EXCL)) != 0 else { return }
        switch errno {
        case EEXIST: throw MoveError.conflict
        case EXDEV, ENOTSUP: throw MoveError.unsupported
        case EINVAL: throw MoveError.descendant
        case let code: throw MoveError.system(code)
        }
    }
}

struct AllowedFolder: Codable, Equatable {
    let path: String
    private let id: FileID

    init(_ path: String) throws {
        try validate(path)
        self.path = path
        id = try Directory(path).id
    }

    fileprivate func covers(_ directory: String) -> Bool {
        directory.utf8.elementsEqual(path.utf8) || directory.utf8.starts(with: (path + "/").utf8)
    }

    // Pin the approved directory before walking the relative path. Never follow a link.
    fileprivate func openDirectory(_ path: String) throws -> Directory {
        try validate(self.path)
        let root = try Directory(self.path)
        guard root.id == id else { throw MoveError.changed }
        if path.utf8.elementsEqual(self.path.utf8) { return root }
        let relative = String(decoding: path.utf8.dropFirst(self.path.utf8.count + 1), as: UTF8.self)
        return try Directory(relative, relativeTo: root)
    }
}

struct CutItem: Equatable {
    let path: String
    fileprivate let parent: String
    fileprivate let name: String
    fileprivate let parentID: FileID
    fileprivate let id: FileID
}

struct MoveReview {
    let items: [CutItem]
    let destination: String
    fileprivate let destinationID: FileID
}

struct MoveFailure {
    let item: CutItem
    let reason: String
}

struct FileMover {
    let allowed: [AllowedFolder]

    private func directory(_ path: String) throws -> Directory {
        try validate(path)
        guard let grant = allowed.filter({ $0.covers(path) }).max(by: { $0.path.count < $1.path.count })
        else { throw MoveError.unauthorized }
        return try grant.openDirectory(path)
    }

    func cut(_ paths: [String]) throws -> [CutItem] {
        guard (1...MoveRequest.limit).contains(paths.count), Set(paths).count == paths.count else {
            throw MoveError.invalidSelection
        }
        return try paths.map { path in
            try validate(path)
            guard let slash = path.utf8.lastIndex(of: separator), slash != path.startIndex else {
                throw MoveError.invalidSelection
            }
            let parent = String(decoding: path.utf8[..<slash], as: UTF8.self)
            let name = String(decoding: path.utf8[path.utf8.index(after: slash)...], as: UTF8.self)
            let folder = try directory(parent)
            return try CutItem(path: path, parent: parent, name: name, parentID: folder.id, id: folder.item(name))
        }
    }

    func review(_ items: [CutItem], into destination: String) throws -> MoveReview {
        guard !items.isEmpty else { throw MoveError.invalidSelection }
        let target = try directory(destination)
        return MoveReview(items: items, destination: destination, destinationID: target.id)
    }

    // Reopen the target after the confirmation dialog. A batch can succeed partially.
    func move(_ review: MoveReview) throws -> [MoveFailure] {
        let target = try directory(review.destination)
        guard target.id == review.destinationID else { throw MoveError.changed }
        var failures = [MoveFailure]()
        for item in review.items {
            do {
                let source = try directory(item.parent)
                guard source.id == item.parentID else { throw MoveError.changed }
                guard source.id.device == target.id.device else { throw MoveError.unsupported }
                guard source.id != target.id else { throw MoveError.sameFolder }
                guard item.id != target.id, !review.destination.hasPrefix(item.path + "/")
                else { throw MoveError.descendant }
                guard try source.item(item.name) == item.id else { throw MoveError.changed }
                try source.move(item.name, to: target)
            } catch {
                failures.append(MoveFailure(item: item, reason: error.localizedDescription))
            }
        }
        return failures
    }
}
