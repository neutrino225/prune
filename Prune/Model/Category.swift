import Foundation

/// A group of reclaimable things, one per sidebar row.
enum ItemCategory: String, CaseIterable, Identifiable, Sendable, Codable {
    case worktrees, docker, dependencies, packageCaches, xcode, appCaches, largeFolders

    var id: String { rawValue }

    var title: String {
        switch self {
        case .worktrees: "Git Worktrees"
        case .docker: "Docker"
        case .dependencies: "Dependencies"
        case .packageCaches: "Package Caches"
        case .xcode: "Xcode"
        case .appCaches: "App Caches"
        case .largeFolders: "Large Folders"
        }
    }

    var symbol: String {
        switch self {
        case .worktrees: "arrow.triangle.branch"
        case .docker: "shippingbox"
        case .dependencies: "square.stack.3d.up"
        case .packageCaches: "archivebox"
        case .xcode: "hammer"
        case .appCaches: "app.badge"
        case .largeFolders: "folder"
        }
    }

    /// Heading of the table column that says where an item belongs.
    var contextColumnTitle: String {
        switch self {
        case .worktrees: "Repo"
        case .docker: "Kind"
        case .dependencies: "Project"
        default: "Location"
        }
    }

    static let developer: [ItemCategory] = [.worktrees, .docker, .dependencies, .packageCaches, .xcode]
    static let system: [ItemCategory] = [.appCaches, .largeFolders]
}
