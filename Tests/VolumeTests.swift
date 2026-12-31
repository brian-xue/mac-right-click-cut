import Foundation

@main
struct VolumeTests {
    struct Failure: Error { let message: String }

    static func check(_ label: String, _ test: @autoclosure () throws -> Bool) throws {
        guard try test() else { throw Failure(message: label) }
        print("PASS  \(label)")
    }

    static func main() {
        do { try run() }
        catch {
            print("FAIL  \(error)")
            exit(EXIT_FAILURE)
        }
    }

    static func run() throws {
        let fm = FileManager.default
        let prefix = "/Volumes/" + URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().lastPathComponent
        guard prefix.hasPrefix("/Volumes/rcc-volumes."), CommandLine.arguments.dropFirst() == [prefix + "-source", prefix + "-destination"] else {
            throw Failure(message: "Run via bash Tests/volumes.sh")
        }
        let a = prefix + "-source/From"
        let b = prefix + "-destination/To"
        func mkdir(_ path: String) throws { try fm.createDirectory(atPath: path, withIntermediateDirectories: false) }
        func read(_ path: String) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: path)) }
        func write(_ path: String, _ value: Data) throws { try value.write(to: URL(fileURLWithPath: path), options: .withoutOverwriting) }
        func exists(_ path: String) -> Bool { fm.fileExists(atPath: path) }
        try mkdir(a)
        try mkdir(b)
        let bytes = Data(repeating: 0x42, count: 2_100_019)
        let existing = Data("existing".utf8)
        try write(a + "/Large.txt", bytes)
        try write(b + "/Large.txt", existing)
        try mkdir(a + "/Folder")
        try mkdir(a + "/Folder/子目录")
        try write(a + "/Folder/子目录/.hidden", existing)
        try write(a + "/Folder/empty", Data())
        let id = UUID()
        var session = try MoveSession(allowed: [AllowedFolder(a), AllowedFolder(b)])
        try session.cut([a + "/Large.txt", a + "/Folder"], id: id, clipboardVersion: 1)
        let review = try session.review(selection: id, destination: b)
        try check("Two distinct approved volumes", review.crossesVolumes && review.plans.first?.action == .rename("Large (2).txt"))
        let failures = try session.confirm(review, selection: id, conflicts: .keepBoth)
        if !failures.isEmpty { throw Failure(message: "Transfer failed \(failures)") }
        try check("Verified multi-chunk move with Keep Both",
                  !exists(a + "/Large.txt") && read(b + "/Large (2).txt") == bytes && read(b + "/Large.txt") == existing)
        try check("Folder, hidden file and empty file moved",
                  !exists(a + "/Folder") && read(b + "/Folder/子目录/.hidden") == existing && read(b + "/Folder/empty").isEmpty)
        try check("Cross-volume Undo restores original names",
                  session.undo(session.undoRecords).isEmpty && read(a + "/Large.txt") == bytes
                  && read(a + "/Folder/子目录/.hidden") == existing && read(b + "/Large.txt") == existing
                  && !exists(b + "/Large (2).txt") && !exists(b + "/Folder"))
        try fm.createSymbolicLink(atPath: a + "/Folder/link", withDestinationPath: "empty")
        try session.cut([a + "/Folder"], id: id, clipboardVersion: 1)
        let unsafe = try session.review(selection: id, destination: b)
        try check("Reject a nested link without publishing",
                  session.confirm(unsafe, selection: id).first?.error == .unsafeTree
                  && exists(a + "/Folder/empty") && !exists(b + "/Folder"))
        try write(a + "/Race", bytes)
        try session.cut([a + "/Race"], id: id, clipboardVersion: 1)
        let race = try session.review(selection: id, destination: b)
        try write(b + "/Race", existing)
        try check("Late collision preserves both originals",
                  session.confirm(race, selection: id).first?.error == .conflict
                  && read(a + "/Race") == bytes && read(b + "/Race") == existing)
        let sourceFD = open(a, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY)
        let targetFD = open(b, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY)
        guard sourceFD >= 0, targetFD >= 0 else { throw Failure(message: "Open fixture parents") }
        defer { close(sourceFD); close(targetFD) }
        try write(a + "/Changed", bytes)
        let transfer = VolumeTransfer(source: sourceFD, target: targetFD, sourceName: "Changed", targetName: "Published")
        do {
            _ = try transfer.run(sourcePath: a + "/Changed", targetPath: b + "/Published") {
                // Fail the last parent check after the verified copy was published.
                if exists(b + "/Published") { throw MoveError.changed }
            }
            throw Failure(message: "Expected post-publication failure")
        } catch MoveError.copyKept(let path) {
            try check("Post-publication failure preserves both copies", path == b + "/Published"
                      && read(a + "/Changed") == bytes && read(path) == bytes)
        }
        try check("Staging directories cleaned", ![a, b].flatMap { try fm.contentsOfDirectory(atPath: $0) }
            .contains { $0.hasPrefix(".right-click-cut-") })
    }
}
