import Foundation

/// Only one Cut is active. A new selection or an access change invalidates any
/// outstanding confirmation, including a sheet that is already on screen.
struct MoveSession {
    private(set) var selection: UUID?
    private var clipboardVersion: Int?
    private var items = [CutItem]()
    let mover: FileMover

    init(allowed: [AllowedFolder]) {
        mover = FileMover(allowed: allowed)
    }

    private mutating func clear() {
        selection = nil
        clipboardVersion = nil
        items = []
    }

    mutating func cut(_ paths: [String], id: UUID, clipboardVersion: Int) throws {
        clear()
        items = try mover.cut(paths)
        selection = id
        self.clipboardVersion = clipboardVersion
    }

    mutating func cancel(_ id: UUID) -> Bool {
        guard selection == id else { return false }
        clear()
        return true
    }

    mutating func expireIfChanged(_ version: Int) -> UUID? {
        guard let selection, clipboardVersion != version else { return nil }
        clear()
        return selection
    }

    func review(selection id: UUID, destination: String) throws -> MoveReview {
        guard selection == id else { throw MoveError.invalidSelection }
        return try mover.review(items, into: destination)
    }

    mutating func confirm(_ review: MoveReview, selection id: UUID, conflicts: ConflictChoice = .skip) throws -> [MoveFailure] {
        guard selection == id, review.items == items else { throw MoveError.invalidSelection }
        let failures = try mover.move(review, conflicts: conflicts)
        items = failures.filter(\.canRetry).map(\.item)
        if items.isEmpty { clear() }
        return failures
    }
}
