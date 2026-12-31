import AppKit

/// The launch URL contains a random lookup key only. A short-lived named board
/// carries paths locally, separate from the user's general pasteboard. Neither
/// channel authenticates the sender or grants access to any folder.
struct MoveRequest: Codable, Equatable {
    static let limit = 512
    static let completed = Notification.Name("local.rightclickcut.preview.selectionFinished")
    private static let type = NSPasteboard.PasteboardType("local.rightclickcut.request")
    private static let maxBytes = 1024 * 1024
    private static let lifetime: TimeInterval = 60

    enum Action: Codable, Equatable {
        case cut([String], clipboardVersion: Int)
        case paste(selection: UUID, destination: String)
        case cancel(selection: UUID)
    }

    let id: UUID
    let action: Action
    let created: Date

    init(_ action: Action) {
        self.id = UUID()
        self.action = action
        self.created = Date()
    }

    var url: URL { Self.url(for: id) }

    private static func url(for id: UUID) -> URL {
        URL(string: "rightclickcut://request/\(id.uuidString)")!
    }

    static func key(for url: URL) -> UUID? {
        guard let key = UUID(uuidString: url.lastPathComponent),
              url.absoluteString == Self.url(for: key).absoluteString else { return nil }
        return key
    }

    private static func board(_ key: UUID) -> NSPasteboard {
        NSPasteboard(name: .init("local.rightclickcut.request.\(key.uuidString)"))
    }

    func publish() -> Bool {
        guard let data = try? JSONEncoder().encode(self), data.count <= Self.maxBytes else { return false }
        let board = Self.board(id)
        board.prepareForNewContents(with: .currentHostOnly)
        guard board.setData(data, forType: Self.type) else {
            board.releaseGlobally()
            return false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.lifetime) {
            board.releaseGlobally()
        }
        return true
    }

    static func decode(_ data: Data, key: UUID, now: Date = Date()) -> Self? {
        guard data.count <= maxBytes, let message = try? JSONDecoder().decode(Self.self, from: data),
              message.id == key, abs(now.timeIntervalSince(message.created)) <= lifetime else { return nil }
        return message
    }

    static func consume(_ url: URL) -> Self? {
        guard let key = key(for: url) else { return nil }
        let board = board(key)
        defer { board.releaseGlobally() }
        guard let data = board.data(forType: type) else { return nil }
        return decode(data, key: key)
    }
}
