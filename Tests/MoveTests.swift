import Foundation

@main
struct MoveTests {
    struct Failure: Error { let name: String }

    static func check(_ name: String, _ condition: @autoclosure () throws -> Bool) throws {
        guard try condition() else { throw Failure(name: name) }
        print("PASS  \(name)")
    }

    static func rejected(_ name: String, _ action: () throws -> Void) throws {
        do { try action() }
        catch is MoveError { print("PASS  \(name)"); return }
        throw Failure(name: name)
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
        // Foundation shortens /private/var to the /var symlink on macOS.
        func physicalURL(_ path: String) throws -> URL {
            guard let resolved = realpath(path, nil) else { throw Failure(name: "realpath") }
            defer { free(resolved) }
            return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
        }
        let work = try physicalURL(fm.currentDirectoryPath)
        guard work.lastPathComponent.hasPrefix("right-click-cut-tests."),
              work.deletingLastPathComponent().path == (try physicalURL(fm.temporaryDirectory.path)).path else {
            throw Failure(name: "Run via Tests/run.sh in a temporary workspace")
        }
        let app = work.appendingPathComponent("build/Right Click Cut.app", isDirectory: true)
        guard let host = Bundle(url: app), let folder = host.object(forInfoDictionaryKey: "DemoFolder") as? String,
              folder.hasPrefix("Move Test."), !folder.contains("/") else { throw Failure(name: "Demo folder") }
        let root = work.path + "/build/" + folder
        let file = root + "/Move Me.txt"
        let target = root + "/Destination"
        let batch = root + "/Batch"
        let outside = root + "-sibling"
        func exists(_ path: String) -> Bool { fm.fileExists(atPath: path) }
        func read(_ path: String) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: path)) }
        func write(_ path: String, _ value: String) throws { try Data(value.utf8).write(to: URL(fileURLWithPath: path)) }
        func mkdir(_ path: String) throws { try fm.createDirectory(atPath: path, withIntermediateDirectories: false) }
        func inode(_ path: String) throws -> NSNumber? { try fm.attributesOfItem(atPath: path)[.systemFileNumber] as? NSNumber }

        let request = MoveRequest(.cut([file]))
        let id = request.id
        for message in [request, MoveRequest(.paste(selection: id, destination: target))] {
            let data = try JSONEncoder().encode(message)
            try check("Opaque request URL and payload round trip",
                      MoveRequest.key(for: message.url) == message.id && !message.url.absoluteString.contains("Move")
                      && MoveRequest.decode(data, key: message.id) == message)
            try check("Reject mismatched and expired requests",
                      MoveRequest.decode(data, key: UUID()) == nil
                      && MoveRequest.decode(data, key: message.id, now: message.created.addingTimeInterval(61)) == nil)
        }
        for bad in [request.url.absoluteString + "?target=/tmp", request.url.absoluteString + "#override",
                    "rightclickcut://other/\(id)", "file:///tmp/\(id)"] {
            try check("Reject malformed request URL", MoveRequest.key(for: URL(string: bad)!) == nil)
        }

        try mkdir(outside)
        try write(outside + "/other", "keep")
        let grant = try AllowedFolder(root)
        let stored = try JSONEncoder().encode([grant])
        try check("Folder identities survive storage", JSONDecoder().decode([AllowedFolder].self, from: stored) == [grant])
        let mover = FileMover(allowed: [grant])
        try rejected("No implicit access to the sample") { _ = try FileMover(allowed: []).cut([file]) }
        try rejected("Do not move the approved root") { _ = try mover.cut([root]) }
        try rejected("Sibling with the same prefix is outside") { _ = try mover.cut([outside + "/other"]) }
        try rejected("Cannot select a duplicate") { _ = try mover.cut([file, file]) }
        try rejected("Empty selection") { _ = try mover.cut([]) }
        try rejected("Over the selection limit") { _ = try mover.cut((0...MoveRequest.limit).map { root + "/\($0)" }) }
        for path in [root + "/../" + folder + "/Move Me.txt", root + "//Move Me.txt",
                     file + "\0more", root + "/./Move Me.txt", file + "\nextra", "relative"] {
            try rejected("Reject malformed path") { _ = try mover.cut([path]) }
        }
        let link = root + "/Link"
        try fm.createSymbolicLink(atPath: link, withDestinationPath: outside)
        try rejected("Reject a symlink source") { _ = try mover.cut([link]) }
        try rejected("Cannot cut through a symlink") { _ = try mover.cut([link + "/other"]) }
        let original = try read(file)
        let originalID = try inode(file)
        var session = MoveSession(allowed: [grant])
        try session.cut([file], id: id)
        try rejected("Paste outside allowed folders") { _ = try session.review(selection: id, destination: outside) }
        try rejected("Paste through a symlink") { _ = try session.review(selection: id, destination: link) }
        try rejected("Wrong selection ID") { _ = try session.review(selection: UUID(), destination: target) }
        let review = try session.review(selection: id, destination: target)
        let to = target + "/Move Me.txt"
        try check("Cut and canceled review leave the file untouched", read(file) == original && !exists(to))
        try session.cut([file], id: UUID())
        try rejected("New Cut invalidates old confirmation") { _ = try session.confirm(review, selection: id) }
        try session.cut([file], id: id)
        try rejected("Destination access revoked before confirmation") {
            _ = try FileMover(allowed: []).move(review)
        }
        let onlyTarget = try FileMover(allowed: [AllowedFolder(target)])
        try check("Removing source access blocks the move",
                  onlyTarget.move(review).count == 1 && exists(file) && !exists(to))
        try fm.moveItem(atPath: target, toPath: target + ".old")
        try mkdir(target)
        try rejected("Destination replaced before confirmation") { _ = try mover.move(review) }
        try fm.removeItem(atPath: target)
        try fm.createSymbolicLink(atPath: target, withDestinationPath: target + ".old")
        try rejected("Destination replaced by link to original folder") { _ = try mover.move(review) }
        try fm.removeItem(atPath: target)
        try fm.moveItem(atPath: target + ".old", toPath: target)
        try fm.moveItem(atPath: file, toPath: file + ".old")
        try original.write(to: URL(fileURLWithPath: file))
        try check("Reject identical bytes in a replacement file", mover.move(review).count == 1 && !exists(to))
        try fm.removeItem(atPath: file)
        try fm.moveItem(atPath: file + ".old", toPath: file)
        try fm.createSymbolicLink(atPath: to, withDestinationPath: "missing")
        try check("Dangling target link survives", mover.move(review).count == 1
                  && fm.destinationOfSymbolicLink(atPath: to) == "missing" && read(file) == original)
        try fm.removeItem(atPath: to)
        try check("Same parent is a no-op", mover.move(mover.review(review.items, into: root)).count == 1 && exists(file))
        try check("Confirm moves the original once", session.confirm(review, selection: id).isEmpty
                  && !exists(file) && read(to) == original && inode(to) == originalID && session.selection == nil)
        try rejected("Cannot replay completed confirmation") { _ = try session.confirm(review, selection: id) }

        let photos = batch + "/Photos"
        let nested = photos + "/Child"
        try mkdir(nested)
        let directory = try mover.cut([photos])
        for path in [photos, nested] {
            try check("Reject moves into self and descendants",
                      mover.move(mover.review(directory, into: path)).count == 1 && exists(photos))
        }
        let note = batch + "/Notes.txt"
        let taken = target + "/Notes.txt"
        let unicode = "/Résumé ☕.txt"
        let selected = [batch + unicode, note, photos]
        try session.cut(selected, id: id)
        let multi = try session.review(selection: id, destination: target)
        try write(taken, "existing")
        let failures = try session.confirm(multi, selection: id)
        try rejected("Cannot replay a partially completed batch") { _ = try session.confirm(multi, selection: id) }
        try check("Batch moves both neighbors of a late conflict",
                  failures.map(\.item.path) == [note] && !exists(photos) && !exists(batch + unicode)
                  && read(target + unicode) == Data("Unicode sample\n".utf8)
                  && read(target + "/Photos/.hidden") == Data("Hidden sample\n".utf8))
        try check("Conflict preserves both contents",
                  read(taken) == Data("existing".utf8) && read(note) == Data("Batch sample\n".utf8))
        let retry = try session.review(selection: id, destination: root)
        try check("Only failed items remain for retry", retry.items.map(\.path) == [note]
                  && session.confirm(retry, selection: id).isEmpty && exists(root + "/Notes.txt"))
        let separate = try FileMover(allowed: [AllowedFolder(batch), AllowedFolder(target)])
        try write(batch + "/separate", "other")
        let between = try separate.review(separate.cut([batch + "/separate"]), into: target)
        if geteuid() != 0 {
            try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: target)
            defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: target) }
            try check("Read-only destination leaves source intact",
                      separate.move(between).count == 1 && exists(batch + "/separate") && !exists(target + "/separate"))
        }
        try check("Move between separately approved folders", separate.move(between).isEmpty && exists(target + "/separate"))
        try fm.moveItem(atPath: batch, toPath: batch + ".old")
        try mkdir(batch)
        try fm.moveItem(atPath: target + "/separate", toPath: batch + "/separate")
        try check("Moving a file back into a replacement parent cannot replay a move", mover.move(between).count == 1)
        try fm.moveItem(atPath: root, toPath: root + ".old")
        try mkdir(root)
        try write(file, "new")
        try rejected("Replaced allowed folder needs fresh approval") { _ = try mover.cut([file]) }
    }
}
