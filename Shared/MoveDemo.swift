import Foundation

/// Both signed bundles describe the same disposable folder, next to the app.
struct MoveDemo {
    static let sample = "Move Me.txt"
    static let target = "Destination"
    static let completed = Notification.Name("local.rightclickcut.preview.sampleMoved")

    private static let prefix = "Move Test."
    let app: URL
    let folder: String
    var root: URL { app.deletingLastPathComponent().appendingPathComponent(folder, isDirectory: true) }
    var source: URL { root.appendingPathComponent(Self.sample, isDirectory: false) }
    var destination: URL { root.appendingPathComponent(Self.target, isDirectory: true) }
    var contents: Data { Data("Right Click Cut sample for \(folder)\n".utf8) }

    init?(bundle: Bundle = .main) {
        guard let name = bundle.object(forInfoDictionaryKey: "DemoFolder") as? String,
              name.hasPrefix(Self.prefix), name.count == Self.prefix.count + 8,
              name.suffix(8).allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { return nil }
        folder = name
        let url = bundle.bundleURL
        app = url.pathExtension == "appex"
            ? url.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            : url
    }

    func matches(_ selection: [URL], target: URL) -> Bool {
        selection.count == 1 && selection[0].isFileURL && target.isFileURL
            && selection[0].path == source.path && target.path == destination.path
    }

    // The URL carries no filesystem paths. It can only request a confirmation.
    func reviewURL(_ receipt: UUID) -> URL {
        URL(string: "rightclickcut-demo://review/\(folder.suffix(8))/\(receipt.uuidString)")!
    }

    func receipt(for url: URL) -> UUID? {
        guard let id = UUID(uuidString: url.lastPathComponent),
              url.absoluteString == reviewURL(id).absoluteString else { return nil }
        return id
    }
}
