import Foundation

/// Only one Cut is active. A new selection or an access change invalidates any
/// outstanding confirmation, including a sheet that is already on screen.
struct MoveSession {
    private(set) var selection: UUID?
    private var items = [CutItem]()
    let mover: FileMover

    init(allowed: [AllowedFolder]) {
        mover = FileMover(allowed: allowed)
    }

    private mutating func clear() {
        selection = nil
        items = []
    }

    mutating func cut(_ paths: [String], id: UUID) throws {
        clear()
        items = try mover.cut(paths)
        selection = id
    }

    func review(selection id: UUID, destination: String) throws -> MoveReview {
        guard selection == id else { throw MoveError.invalidSelection }
        return try mover.review(items, into: destination)
    }

    mutating func confirm(_ review: MoveReview, selection id: UUID) throws -> [MoveFailure] {
        guard selection == id, review.items == items else { throw MoveError.invalidSelection }
        let failures = try mover.move(review)
        items = failures.map(\.item)
        if items.isEmpty { clear() }
        return failures
    }
}
