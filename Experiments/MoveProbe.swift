// Run with "xcrun swift Experiments/MoveProbe.swift". No input paths are accepted.
// This is a filesystem experiment, independent of the Finder extension.
import Darwin
import Foundation

private enum ProbeError: Error {
    case system(Int32)
    case failed(String)
}

private func check(_ name: String, _ test: @autoclosure () throws -> Bool) throws {
    guard try test() else { throw ProbeError.failed(name) }
    print("PASS  \(name)")
}

private func openDirectory(_ url: URL) throws -> Int32 {
    let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { throw ProbeError.system(errno) }
    return fd
}

private struct Identity: Equatable {
    let device: dev_t
    let inode: ino_t

    init(_ parent: Int32, _ name: String) throws {
        var info = stat()
        guard fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw ProbeError.system(errno)
        }
        device = info.st_dev
        inode = info.st_ino
    }
}

private enum Outcome: Equatable {
    case moved, changed, failed(Int32)
}

// Names are single components from the fixtures below. The identity check catches
// replacement between Cut and Paste, but cannot lock the name until the rename.
private func paste(_ name: String, from source: Int32, to target: Int32, expected: Identity) throws -> Outcome {
    do {
        guard try Identity(source, name) == expected else { return .changed }
    } catch ProbeError.system(let error) {
        return .failed(error)
    }
    if renameatx_np(source, name, target, name, UInt32(RENAME_EXCL)) != 0 {
        return .failed(errno)
    }
    return .moved
}

private func run() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("RightClickCut-\(UUID().uuidString)")
    try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer {
        do { try fm.removeItem(at: root) }
        catch { print("Could not clean up \(root.path): \(error)") }
    }
    let source = root.appendingPathComponent("Source")
    let destination = root.appendingPathComponent("Destination")
    try fm.createDirectory(at: source, withIntermediateDirectories: false)
    try fm.createDirectory(at: destination, withIntermediateDirectories: false)
    let src = try openDirectory(source)
    defer { close(src) }
    let dst = try openDirectory(destination)
    defer { close(dst) }
    let original = Data("new sample".utf8)
    let existing = Data("existing sample".utf8)
    func from(_ name: String) -> URL { source.appendingPathComponent(name) }
    func to(_ name: String) -> URL { destination.appendingPathComponent(name) }

    let file = "notes ☕.txt"
    try original.write(to: from(file))
    let selected = try Identity(src, file)
    try check("Cut leaves the source untouched", Data(contentsOf: from(file)) == original)
    let result = try paste(file, from: src, to: dst, expected: selected)
    try check("Paste preserves file identity and contents",
              result == .moved && !fm.fileExists(atPath: from(file).path)
              && Identity(dst, file) == selected && Data(contentsOf: to(file)) == original)
    try check("Repeated paste reports a missing source",
              paste(file, from: src, to: dst, expected: selected) == .failed(ENOENT))

    let batch = ["first", "second", "third"]
    for name in batch { try original.write(to: from(name)) }
    let pending = try batch.map { ($0, try Identity(src, $0)) }
    // A file arrives at the destination after Cut.
    try existing.write(to: to("second"))
    let outcomes = try pending.map { try paste($0, from: src, to: dst, expected: $1) }
    try check("Batch reports partial success", outcomes == [.moved, .failed(EEXIST), .moved])
    try check("Name conflict preserves both files",
              Data(contentsOf: from("second")) == original && Data(contentsOf: to("second")) == existing)

    try original.write(to: from("changed"))
    let old = try Identity(src, "changed")
    try fm.moveItem(at: from("changed"), to: from("saved"))
    try existing.write(to: from("changed"))
    try check("Replacement at the original path is rejected",
              paste("changed", from: src, to: dst, expected: old) == .changed
              && Data(contentsOf: from("changed")) == existing && Identity(src, "saved") == old)

    try fm.createDirectory(at: from("folder/child"), withIntermediateDirectories: true)
    try original.write(to: from("folder/child/.hidden"))
    let folder = try Identity(src, "folder")
    let child = try openDirectory(from("folder/child"))
    defer { close(child) }
    try check("Folder cannot move into its own subtree",
              paste("folder", from: src, to: child, expected: folder) == .failed(EINVAL))
    try check("Folder move preserves nested hidden files",
              paste("folder", from: src, to: dst, expected: folder) == .moved
              && Data(contentsOf: to("folder/child/.hidden")) == original)

    try original.write(to: from("link"))
    try fm.createSymbolicLink(atPath: to("link").path, withDestinationPath: "missing")
    try check("A dangling destination symlink still counts as a conflict",
              paste("link", from: src, to: dst, expected: Identity(src, "link")) == .failed(EEXIST)
              && fm.destinationOfSymbolicLink(atPath: to("link").path) == "missing"
              && Data(contentsOf: from("link")) == original)

    if geteuid() != 0 {
        try original.write(to: from("protected"))
        guard fchmod(dst, 0o500) == 0 else { throw ProbeError.system(errno) }
        defer { fchmod(dst, 0o700) }
        try check("A non-writable destination leaves the source intact",
                  paste("protected", from: src, to: dst, expected: Identity(src, "protected")) == .failed(EACCES)
                  && Data(contentsOf: from("protected")) == original && !fm.fileExists(atPath: to("protected").path))
    }
}

do {
    try run()
} catch {
    print("FAIL  \(error)")
    exit(EXIT_FAILURE)
}
