import Foundation

/// The wording and grouping of the confirmation sheet. Pure, so it is unit tested.
struct CleanConfirmation {
    let regular: [Item]
    let hasWork: [Item]
    let includeHasWork: Bool
    let moveToTrash: Bool

    init(selected: [Item], includeHasWork: Bool, moveToTrash: Bool) {
        let ordered = selected.sorted { $0.size > $1.size }
        regular = ordered.filter { $0.risk != .hasWork }
        hasWork = ordered.filter { $0.risk == .hasWork }
        self.includeHasWork = includeHasWork
        self.moveToTrash = moveToTrash
    }

    var cleaning: [Item] { includeHasWork ? regular + hasWork : regular }
    var size: Int64 { cleaning.dedupedSize }

    private var countText: String { "\(cleaning.count) Item\(cleaning.count == 1 ? "" : "s")" }
    var title: String { "Delete \(countText.lowercased())?" }
    var button: String { "Delete \(countText)" }

    var consequence: String {
        let folders = cleaning.contains { item in
            switch item.action {
            case .delete, .deleteContents: true
            default: false
            }
        }
        let trashing = folders && (moveToTrash || cleaning.contains(where: \.alwaysTrash))
        let gone = trashing
            ? (moveToTrash
               ? "Folders go to the Trash. Worktrees, Docker items and tool caches are removed for good."
               : "These are removed for good, except Xcode archives, which go to the Trash.")
            : "These are removed for good and won’t go to the Trash."
        return "You’ll get back \(self.size.byteText). \(gone) Anything you need again is downloaded or rebuilt."
    }
}
