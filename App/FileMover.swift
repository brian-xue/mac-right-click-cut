import Darwin
import Foundation

enum MoveError: LocalizedError, Equatable {
    case invalidSelection, invalidPath, unauthorized, changed, unsupported, sameFolder, descendant
    case conflict, skipped, nameUnavailable, system(Int32)
    case cloud, unsafeTree, verification, copyKept(String), undoConflict

    var errorDescription: String? {
        switch self {
        case .invalidSelection: "Choose up to \(MoveRequest.limit) files or folders in Finder and try Cut again."
        case .invalidPath: "This path is too long or contains unsupported characters."
        case .unauthorized: "Use Add Folders to allow the source parent and destination, then try again."
        case .changed: "An item or folder changed. Check your allowed folders and choose Cut again."
        case .unsupported: "Choose ordinary files and folders on local volumes. Links are unsupported."
        case .cloud: "Cloud storage and online-only items are unsupported. Use Finder’s built-in move instead."
        case .unsafeTree: "Cross-volume moves require local files and folders without links, special files or nested volumes."
        case .verification: "The copy could not be verified. The original was kept."
        case .copyKept(let path): "The copy was published, but the move could not finish. Check the original and the copy at \(path)."
        case .undoConflict: "The original name is occupied. Free it before retrying Undo."
        case .sameFolder: "This item is already in the destination."
        case .descendant: "A folder cannot move into itself or one of its subfolders."
        case .conflict: "The destination name was taken after review. Both items were kept."
        case .skipped: "Skipped due to a name conflict."
        case .nameUnavailable: "No free name was found. Choose another folder or rename the source."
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

private struct SourceIdentity: Equatable {
    let id: FileID
    let isDirectory: Bool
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
    else { throw MoveError.cloud }
}

private func requireLocal(_ path: String) throws {
    if FileManager.default.isUbiquitousItem(at: URL(fileURLWithPath: path)) { throw MoveError.cloud }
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
        guard info.st_flags & UInt32(SF_DATALESS) == 0 else {
            close(handle)
            throw MoveError.cloud
        }
        fd = handle
        id = FileID(info)
    }

    deinit { close(fd) }

    func item(_ name: String) throws -> SourceIdentity {
        var info = stat()
        guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw MoveError.system(errno) }
        guard info.st_flags & UInt32(SF_DATALESS) == 0 else { throw MoveError.cloud }
        let kind = info.st_mode & S_IFMT
        guard (kind == S_IFREG || kind == S_IFDIR), info.st_dev == id.device else {
            throw MoveError.unsupported
        }
        return SourceIdentity(id: FileID(info), isDirectory: kind == S_IFDIR)
    }

    func contains(_ name: String) throws(MoveError) -> Bool {
        var info = stat()
        if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return true }
        guard errno == ENOENT else { throw MoveError.system(errno) }
        return false
    }

    func move(_ name: String, to target: Directory, as targetName: String) throws {
        // Keep both descriptors open until errno has been inspected. Never fall
        // back to a replacing rename or to copy-and-delete.
        defer { withExtendedLifetime((self, target)) {} }
        guard renameatx_np(fd, name, target.fd, targetName, UInt32(RENAME_EXCL)) != 0 else { return }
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
    private let volumeID: String?

    private static func volumeID(at path: String) throws -> String? {
        guard path.hasPrefix("/Volumes/") else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard let identifier = try url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        else { throw MoveError.unsupported }
        return identifier
    }

    init(_ path: String) throws {
        try validate(path)
        self.path = path
        id = try Directory(path).id
        try requireLocal(path)
        volumeID = try Self.volumeID(at: path)
    }

    fileprivate func covers(_ directory: String) -> Bool {
        directory.utf8.elementsEqual(path.utf8) || directory.utf8.starts(with: (path + "/").utf8)
    }

    // Pin the approved directory before walking the relative path. Never follow a link.
    fileprivate func openDirectory(_ path: String) throws -> Directory {
        try validate(self.path)
        let root = try Directory(self.path)
        guard root.id == id, try Self.volumeID(at: self.path) == volumeID else { throw MoveError.changed }
        let folder: Directory
        if path.utf8.elementsEqual(self.path.utf8) {
            folder = root
        } else {
            let relative = String(decoding: path.utf8.dropFirst(self.path.utf8.count + 1), as: UTF8.self)
            folder = try Directory(relative, relativeTo: root)
        }
        try requireLocal(path)
        return folder
    }
}

struct CutItem: Equatable {
    let path: String
    fileprivate let parent: String
    fileprivate let name: String
    fileprivate let parentID: FileID
    fileprivate let identity: SourceIdentity
}

enum ConflictChoice { case skip, keepBoth }

struct MovePlan {
    enum Action: Equatable {
        case original
        case rename(String)
        case blocked(MoveError)
    }
    let item: CutItem
    let action: Action
}

struct MoveReview {
    let plans: [MovePlan]
    var items: [CutItem] { plans.map(\.item) }
    let destination: String
    fileprivate let destinationID: FileID
    var crossesVolumes: Bool {
        plans.contains { plan in
            if case .blocked = plan.action { return false }
            return plan.item.parentID.device != destinationID.device
        }
    }
}

struct MoveRecord: Equatable {
    let original: CutItem
    let current: CutItem
    var crossesVolumes: Bool { original.parentID.device != current.parentID.device }
}

struct MoveFailure {
    let item: CutItem
    let error: MoveError
    var canRetry: Bool {
        switch error {
        case .changed, .copyKept: false
        default: true
        }
    }
}

// Reserve every original name before proposing alternatives. Otherwise an
// early conflict might steal a later item's original name in the same batch.
private struct DestinationNames {
    let target: Directory
    private let caseSensitive: Bool
    private var reserved: Set<String>
    private var claimed = Set<String>()

    init(target: Directory, items: [CutItem]) {
        self.target = target
        let sensitive = fpathconf(target.fd, _PC_CASE_SENSITIVE) == 1
        caseSensitive = sensitive
        reserved = Set(items.map { sensitive ? $0.name : $0.name.lowercased() })
    }

    mutating func plan(_ item: CutItem) throws(MoveError) -> MovePlan.Action {
        let name = item.name
        let key = caseSensitive ? name : name.lowercased()
        if claimed.insert(key).inserted, try !target.contains(name) { return .original }

        var split = name.endIndex
        if !item.identity.isDirectory, let dot = name.lastIndex(of: "."), dot != name.startIndex {
            split = dot
        }
        for number in 2...1000 {
            let candidate = "\(name[..<split]) (\(number))\(name[split...])"
            let candidateKey = caseSensitive ? candidate : candidate.lowercased()
            guard !reserved.contains(candidateKey), try !target.contains(candidate) else { continue }
            reserved.insert(candidateKey)
            return .rename(candidate)
        }
        return .blocked(.nameUnavailable)
    }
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
            let identity = try folder.item(name)
            try requireLocal(path)
            return CutItem(path: path, parent: parent, name: name, parentID: folder.id, identity: identity)
        }
    }

    func review(_ items: [CutItem], into destination: String) throws -> MoveReview {
        guard !items.isEmpty else { throw MoveError.invalidSelection }
        let target = try directory(destination)
        var names = DestinationNames(target: target, items: items)
        let plans = items.map { item -> MovePlan in
            let action: MovePlan.Action
            if item.parentID == target.id {
                action = .blocked(.sameFolder)
            } else if item.identity.id == target.id || destination.hasPrefix(item.path + "/") {
                action = .blocked(.descendant)
            } else {
                do throws(MoveError) { action = try names.plan(item) }
                catch { action = .blocked(error) }
            }
            return MovePlan(item: item, action: action)
        }
        return MoveReview(plans: plans, destination: destination, destinationID: target.id)
    }

    // Reopen the target after the confirmation dialog. A batch can succeed partially.
    func move(_ review: MoveReview, conflicts: ConflictChoice = .skip,
              onMoved: (MoveRecord) -> Void = { _ in }) throws -> [MoveFailure] {
        let target = try directory(review.destination)
        guard target.id == review.destinationID else { throw MoveError.changed }
        var failures = [MoveFailure]()
        for plan in review.plans {
            let item = plan.item
            do {
                let name: String
                switch plan.action {
                case .original: name = item.name
                case .rename(let proposed):
                    guard conflicts == .keepBoth else { throw MoveError.skipped }
                    name = proposed
                case .blocked(let reason): throw reason
                }
                let current = try transfer(item, into: review.destination, target: target, name: name)
                onMoved(MoveRecord(original: item, current: current))
            } catch {
                let reason = error as? MoveError ?? .changed
                let stale = [MoveError.system(ENOENT), .system(ENOTDIR), .system(ELOOP)].contains(reason)
                failures.append(MoveFailure(item: item, error: stale ? .changed : reason))
            }
        }
        return failures
    }

    func restore(_ record: MoveRecord) throws {
        let original = record.original
        let target = try directory(original.parent)
        guard target.id == original.parentID else { throw MoveError.changed }
        do {
            _ = try transfer(record.current, into: original.parent, target: target, name: original.name)
        } catch MoveError.conflict {
            throw MoveError.undoConflict
        }
    }

    private func transfer(_ item: CutItem, into destination: String, target: Directory, name: String) throws -> CutItem {
        let source = try directory(item.parent)
        guard source.id == item.parentID else { throw MoveError.changed }
        do {
            guard try source.item(item.name) == item.identity else { throw MoveError.changed }
        } catch MoveError.unsupported {
            throw MoveError.changed
        }
        try requireLocal(item.path)
        let path = destination + "/" + name
        try validate(path)
        let identity: SourceIdentity
        if source.id.device == target.id.device {
            try source.move(item.name, to: target, as: name)
            identity = item.identity
        } else {
            let transfer = VolumeTransfer(source: source.fd, target: target.fd,
                                          sourceName: item.name, targetName: name)
            identity = try withExtendedLifetime((source, target)) {
                let published = try transfer.run(sourcePath: item.path, targetPath: path) {
                    guard try directory(item.parent).id == source.id, try directory(destination).id == target.id,
                          try source.item(item.name) == item.identity else { throw MoveError.changed }
                }
                return SourceIdentity(id: FileID(published), isDirectory: item.identity.isDirectory)
            }
        }
        return CutItem(path: path, parent: destination, name: name, parentID: target.id, identity: identity)
    }
}
