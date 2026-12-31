import Foundation

/// Only one Cut is active. A new selection or an access change invalidates any
/// outstanding confirmation, including a sheet that is already on screen.
struct MoveSession {
    private(set) var selection: UUID?
    private var clipboardVersion: Int?
    private var items = [CutItem]()
    private(set) var undoRecords = [MoveRecord]()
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
        var completed = [MoveRecord]()
        let failures = try mover.move(review, conflicts: conflicts) { completed.append($0) }
        if !completed.isEmpty { undoRecords = completed }
        items = failures.filter(\.canRetry).map(\.item)
        if items.isEmpty { clear() }
        return failures
    }

    /// A failed restore never overwrites a new occupant or discards the moved
    /// item. A partial undo retains only the entries still awaiting restoration.
    mutating func undo(_ reviewed: [MoveRecord]) throws -> [MoveFailure] {
        guard !reviewed.isEmpty, reviewed == undoRecords else { throw MoveError.invalidSelection }
        var remaining = [MoveRecord]()
        var failures = [MoveFailure]()
        for record in reviewed {
            do {
                try mover.restore(record)
            } catch {
                let reason = error as? MoveError ?? .changed
                failures.append(MoveFailure(item: record.current, error: reason))
                if case .copyKept = reason { continue }
                remaining.append(record)
            }
        }
        undoRecords = remaining
        return failures
    }
}
