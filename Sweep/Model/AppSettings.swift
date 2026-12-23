import Foundation
import Observation

/// Preferences backed by `UserDefaults`.
@Observable @MainActor
final class AppSettings {
    static let thresholds = [14, 30, 60, 90]

    var scanRoots: [URL] {
        didSet { defaults.set(scanRoots.map(\.path), forKey: "scanRoots") }
    }
    var staleDays: Int {
        didSet { defaults.set(staleDays, forKey: "staleDays") }
    }
    var moveToTrash: Bool {
        didSet { defaults.set(moveToTrash, forKey: "moveToTrash") }
    }
    var disabledCategories: Set<ItemCategory> {
        didSet { defaults.set(disabledCategories.map(\.rawValue), forKey: "disabledCategories") }
    }

    var enabledCategories: [ItemCategory] {
        ItemCategory.allCases.filter { !disabledCategories.contains($0) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.defaults = defaults
        if let stored = defaults.stringArray(forKey: "scanRoots") {
            scanRoots = stored.map { URL(fileURLWithPath: $0, isDirectory: true) }
        } else {
            scanRoots = ["projects", "personal_projects"]
                .map { home.appendingPathComponent($0, isDirectory: true) }
                .filter(FileProbe.isRealDirectory)
        }
        let days = defaults.integer(forKey: "staleDays")
        staleDays = days > 0 ? days : 30
        moveToTrash = defaults.bool(forKey: "moveToTrash")
        disabledCategories = Set(
            (defaults.stringArray(forKey: "disabledCategories") ?? []).compactMap(ItemCategory.init))
    }
}
