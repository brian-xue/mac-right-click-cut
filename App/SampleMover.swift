import Darwin
import Foundation

/// Only the containing app can perform the move. All names and identities come
/// from this build, never from the requesting URL or a distributed notification.
struct SampleMover {
    let demo: MoveDemo
    private let rootID: String
    private let targetID: String
    private let fileID: String

    init?(bundle: Bundle = .main) {
        guard let demo = MoveDemo(bundle: bundle),
              let root = bundle.object(forInfoDictionaryKey: "DemoRootID") as? String,
              let target = bundle.object(forInfoDictionaryKey: "DemoTargetID") as? String,
              let file = bundle.object(forInfoDictionaryKey: "DemoFileID") as? String else { return nil }
        self.demo = demo
        (rootID, targetID, fileID) = (root, target, file)
    }

    enum Failure: LocalizedError {
        case changed, conflict, unavailable(Int32)

        var errorDescription: String? {
            switch self {
            case .changed:
                return "The original sample or one of its folders has changed. Rebuild to create a fresh test."
            case .conflict:
                return "Destination already contains Move Me.txt. Both items were kept."
            case .unavailable(let code):
                return "Could not move the sample. \(String(cString: strerror(code)))"
            }
        }
    }

    private func matches(_ info: stat, _ expected: String) -> Bool {
        info.st_uid == getuid() && "\(info.st_dev):\(info.st_ino)" == expected
    }

    private func directory(_ fd: Int32, expected: String) throws -> Int32 {
        guard fd >= 0 else { throw Failure.unavailable(errno) }
        var info = stat()
        guard fstat(fd, &info) == 0, matches(info, expected), info.st_mode & 0o077 == 0 else {
            close(fd)
            throw Failure.changed
        }
        return fd
    }

    func move() throws {
        let flags = O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC
        let root = try directory(open(demo.root.path, flags), expected: rootID)
        defer { close(root) }
        let target = try directory(openat(root, MoveDemo.target, flags), expected: targetID)
        defer { close(target) }
        let name = MoveDemo.sample
        let file = openat(root, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw Failure.unavailable(errno) }
        defer { close(file) }
        var info = stat()
        let reader = FileHandle(fileDescriptor: file, closeOnDealloc: false)
        guard fstat(file, &info) == 0, matches(info, fileID), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG, info.st_size == demo.contents.count,
              try reader.read(upToCount: demo.contents.count + 1) == demo.contents,
              fstatat(root, name, &info, AT_SYMLINK_NOFOLLOW) == 0, matches(info, fileID)
        else { throw Failure.changed }

        if renameatx_np(root, name, target, name, UInt32(RENAME_EXCL)) != 0 {
            let code = errno
            throw code == EEXIST ? Failure.conflict : Failure.unavailable(code)
        }
    }
}
