import Foundation

@main
struct MoveTests {
    struct Failure: Error { let name: String }

    static func check(_ name: String, _ condition: @autoclosure () throws -> Bool) throws {
        guard try condition() else { throw Failure(name: name) }
        print("PASS  \(name)")
    }

    static func main() throws {
        let fm = FileManager.default
        let work = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        guard work.lastPathComponent.hasPrefix("right-click-cut-tests."),
              work.deletingLastPathComponent().resolvingSymlinksInPath().path
                == fm.temporaryDirectory.resolvingSymlinksInPath().path else {
            throw Failure(name: "Run via Tests/run.sh in a temporary workspace")
        }
        let app = work.appendingPathComponent("build/Right Click Cut.app", isDirectory: true)
        let ext = app.appendingPathComponent("Contents/PlugIns/FinderMenus.appex")
        guard let host = Bundle(url: app), let plugin = Bundle(url: ext),
              let mover = SampleMover(bundle: host), let demo = MoveDemo(bundle: plugin)
        else { throw Failure(name: "Demo metadata") }
        let source = demo.source
        let folder = demo.destination
        let target = folder.appendingPathComponent(MoveDemo.sample)
        let backup = demo.root.appendingPathComponent("Backup")
        let other = Data("Keep this file".utf8)
        let receipt = UUID()
        let url = demo.reviewURL(receipt)

        try check("Host and extension agree on the sample", mover.demo.source == source && mover.demo.destination == folder)
        try check("Only the single sample and designated destination match",
                  demo.matches([source], target: folder) && !demo.matches([source, backup], target: folder)
                  && !demo.matches([backup], target: folder) && !demo.matches([source], target: demo.root))
        try check("Review URL round trips without a file path",
                  mover.demo.receipt(for: url) == receipt && !url.absoluteString.contains("Move"))
        for bad in [url.absoluteString + "?target=/tmp", url.absoluteString + "#override",
                    "rightclickcut-demo://review/old/\(receipt)", "file:///tmp/\(receipt)"] {
            try check("Reject malformed or stale request", mover.demo.receipt(for: URL(string: bad)!) == nil)
        }

        func rejected(_ name: String) throws {
            do { try mover.move() }
            catch is SampleMover.Failure { print("PASS  \(name)"); return }
            throw Failure(name: name)
        }

        try other.write(to: target)
        try rejected("Reject occupied destination")
        try check("Preserve both files", Data(contentsOf: source) == demo.contents && Data(contentsOf: target) == other)
        try fm.removeItem(at: target)
        try fm.createSymbolicLink(atPath: target.path, withDestinationPath: "missing")
        try rejected("Reject dangling destination symlink")
        try fm.removeItem(at: target)

        try fm.moveItem(at: folder, to: backup)
        try fm.createSymbolicLink(at: folder, withDestinationURL: backup)
        try rejected("Reject a symlink to the original folder")
        try fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try rejected("Reject replacement folder")
        try fm.removeItem(at: folder)
        try fm.moveItem(at: backup, to: folder)

        try fm.moveItem(at: source, to: backup)
        try demo.contents.write(to: source)
        try rejected("Reject identical bytes in a replacement file")
        try fm.removeItem(at: source)
        try fm.createSymbolicLink(at: source, withDestinationURL: backup)
        try rejected("Reject source symlink")
        try fm.removeItem(at: source)
        try fm.moveItem(at: backup, to: source)
        try other.write(to: source)
        try rejected("Reject edited sample")
        try demo.contents.write(to: source)
        try mover.move()
        try check("Move the original sample exactly once",
                  !fm.fileExists(atPath: source.path) && Data(contentsOf: target) == demo.contents)
        try rejected("Cannot replay a completed move")
    }
}
