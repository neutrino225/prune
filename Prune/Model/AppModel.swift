import Foundation
import Observation

enum ScanState: Equatable {
    case idle, scanning, done
    case unavailable(ScanUnavailable)
}

enum SidebarSelection: Hashable {
    case overview
    case category(ItemCategory)
}

/// Progress and results of one clean, shown in the sheet.
struct CleanRun {
    /// Everything being removed, in the order the cleaner works through it.
    var queue: [Item]
    var outcomes: [CleanOutcome] = []
    var finished = false

    var total: Int { queue.count }
    /// The item being removed right now.
    var current: Item? {
        guard !finished else { return nil }
        let done = Set(outcomes.map(\.id))
        return queue.first { !done.contains($0.id) }
    }
    func outcome(for item: Item) -> CleanOutcome? { outcomes.first { $0.id == item.id } }

    var freed: Int64 { outcomes.filter { !$0.trashed }.reduce(0) { $0 + $1.freed } }
    var trashed: Int64 { outcomes.filter(\.trashed).reduce(0) { $0 + $1.freed } }
    var failures: [CleanOutcome] { outcomes.filter { !$0.succeeded } }
}

struct DiskSpace: Equatable {
    var total: Int64
    var free: Int64
}

@Observable @MainActor
final class AppModel {
    let settings: AppSettings

    private(set) var items: [ItemCategory: [Item]] = [:]
    private(set) var states: [ItemCategory: ScanState] = [:]
    private(set) var notes: [ItemCategory: String] = [:]
    /// Ticked rows.
    private(set) var checked: Set<String> = []
    private(set) var isScanning = false
    private(set) var disk: DiskSpace?
    private(set) var cleanRun: CleanRun?
    /// When the results on screen were gathered; they may come from an earlier launch.
    private(set) var scannedAt: Date?
    private(set) var history = History()

    var sidebar: SidebarSelection? = .overview { didSet { if sidebar != oldValue { highlighted = [] } } }
    /// Selected (highlighted) table rows, which drive the inspector and context menu.
    var highlighted: Set<String> = []
    var searchText = ""
    var showInspector = false
    var showCleanSheet = false

    @ObservationIgnored private let home: URL
    @ObservationIgnored private let shell: any CommandRunning
    @ObservationIgnored private let cleaner: Cleaner
    @ObservationIgnored private let store: Store?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var didScanOnLaunch = false

    init(
        settings: AppSettings = AppSettings(), home: URL = FileManager.default.homeDirectoryForCurrentUser,
        store: Store? = .standard
    ) {
        self.store = store
        self.settings = settings
        self.home = home
        let shell = Shell(home: home)
        self.shell = shell
        Task.detached(priority: .userInitiated) { await shell.warmUp() }
        self.cleaner = Cleaner(policy: SafetyPolicy(home: home), shell: shell)
        refreshDisk()
        restore()
    }

    // MARK: - Remembering

    /// Shows the last scan's results straight away, minus anything that has since gone.
    private func restore() {
        guard let store else { return }
        history = store.loadHistory()
        guard let saved = store.loadScan() else { return }
        for category in settings.enabledCategories {
            guard let found = saved.items[category] else { continue }
            let present = found.filter { item in item.path.map(FileProbe.exists) ?? true }
            items[category] = present
            notes[category] = saved.notes[category]
            states[category] = .done
            checked.formUnion(present.filter { $0.risk == .safe && $0.isRemovable }.map(\.id))
        }
        guard !states.isEmpty else { return }
        scannedAt = saved.date
        let policy = SafetyPolicy(home: home, protectedRoots: settings.scanRoots)
        let restored = items
        Task { [cleaner] in
            await cleaner.update(policy: policy)
            for (category, found) in restored { await cleaner.register(found, for: category) }
        }
    }

    private func remember() {
        guard let store, let scannedAt else { return }
        let done = items.filter { states[$0.key] == .done }
        store.save(SavedScan(date: scannedAt, items: done, notes: notes))
    }

    private func record(_ run: CleanRun) {
        let removed = run.outcomes.filter(\.succeeded)
        guard !removed.isEmpty else { return }
        history.cleans.append(CleanRecord(
            date: .now, freed: run.freed, trashed: run.trashed,
            entries: removed.map {
                .init(title: $0.item.title, subtitle: $0.item.subtitle, category: $0.item.category, freed: $0.freed)
            },
            kept: run.failures.count))
        store?.save(history)
    }

    // MARK: - Derived

    var hasScanned: Bool { !states.isEmpty }
    var isCleaning: Bool { cleanRun.map { !$0.finished } ?? false }
    var allItems: [Item] { ItemCategory.allCases.flatMap { items[$0] ?? [] } }
    var checkedItems: [Item] { allItems.filter { checked.contains($0.id) } }
    var checkedSize: Int64 { checkedItems.dedupedSize }
    /// The items the open confirmation is about: what is ticked, within the screen it was opened from.
    var pendingItems: [Item] {
        guard let cleanScope else { return checkedItems }
        return checkedItems.filter { cleanScope.contains($0.id) }
    }
    /// Ticked items on the screen in view: one category's, or everything on the Overview.
    var checkedInView: [Item] {
        guard let currentCategory else { return checkedItems }
        return (items[currentCategory] ?? []).filter { checked.contains($0.id) }
    }
    var reclaimable: Int64 { allItems.filter(\.isRemovable).dedupedSize }
    /// Limits the open confirmation to these items; `nil` means everything ticked.
    private(set) var cleanScope: Set<String>?
    var canClean: Bool { !checked.isEmpty && !isScanning && !isCleaning }
    var shares: [CategoryShare] { Summary.shares(of: items) }
    var recommendations: [Recommendation] { Summary.recommendations(from: items) }

    var currentCategory: ItemCategory? {
        if case .category(let category) = sidebar { category } else { nil }
    }

    var inspectedItem: Item? {
        guard highlighted.count == 1, let id = highlighted.first else { return nil }
        return allItems.first { $0.id == id }
    }

    func reclaimable(in category: ItemCategory) -> Int64 {
        let all = items[category] ?? []
        // Large folders are read-only; show what they occupy.
        return category == .largeFolders ? all.dedupedSize : all.filter(\.isRemovable).dedupedSize
    }

    func visibleItems(in category: ItemCategory) -> [Item] {
        let all = items[category] ?? []
        guard !searchText.isEmpty else { return all }
        return all.filter {
            [$0.title, $0.subtitle, $0.status, $0.path?.path ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(searchText) }
        }
    }

    // MARK: - Selection

    func setChecked(_ value: Bool, ids: some Sequence<String>) {
        let removable = Set(allItems.filter(\.isRemovable).map(\.id))
        for id in ids where removable.contains(id) {
            if value { checked.insert(id) } else { checked.remove(id) }
        }
    }

    func toggleHighlighted() {
        setChecked(!highlighted.isSubset(of: checked), ids: highlighted)
    }

    // MARK: - Scanning

    /// One scanner's answer. The category travels by name: optimized builds lost it when it
    /// travelled as an enum beside the result, and filed every answer under the first category.
    private struct ScanOutcome: Sendable {
        let category: String
        let result: Result<ScanResult, any Error>
    }

    static func scanner(for category: ItemCategory) -> any ItemScanner {
        switch category {
        case .worktrees: WorktreeScanner()
        case .docker: DockerScanner()
        case .dependencies: DependencyScanner()
        case .packageCaches: PackageCacheScanner()
        case .xcode: XcodeScanner()
        case .appCaches: AppCacheScanner()
        case .largeFolders: LargeFolderScanner()
        }
    }

    /// Scans as soon as the app opens, unless the saved results are only minutes old.
    /// Saved results stay on screen until fresh ones replace them.
    func scanOnLaunch() {
        guard !didScanOnLaunch, !isScanning else { return }
        didScanOnLaunch = true
        if let scannedAt, Date.now.timeIntervalSince(scannedAt) < 15 * 60 { return }
        scan(keepingResults: true)
    }

    func scan(_ categories: [ItemCategory]? = nil, keepingResults: Bool = false) {
        guard !isCleaning else { return }
        let requested = categories ?? settings.enabledCategories
        // A scan that replaces an unfinished one takes over its unfinished categories.
        let interrupted = states.filter { $0.value == .scanning }.map(\.key)
        let targets = ItemCategory.allCases.filter { requested.contains($0) || interrupted.contains($0) }
        cancelScan()
        if categories == nil {
            for category in settings.disabledCategories { discard(category) }
        }
        isScanning = true
        for category in targets {
            if !(keepingResults && items[category] != nil) { discard(category) }
            states[category] = .scanning
        }
        let context = ScanContext(
            home: home, scanRoots: settings.scanRoots, staleDays: settings.staleDays, shell: shell)
        generation += 1
        let current = generation

        scanTask = Task { [cleaner] in
            await cleaner.update(policy: context.policy)
            for category in targets { await cleaner.register([], for: category) }
            await withTaskGroup(of: ScanOutcome.self) { group in
                for category in targets {
                    let scanner = Self.scanner(for: category)
                    group.addTask {
                        do {
                            return ScanOutcome(category: category.rawValue, result: .success(try await scanner.scan(context)))
                        } catch {
                            return ScanOutcome(category: category.rawValue, result: .failure(error))
                        }
                    }
                }
                for await outcome in group {
                    guard current == generation, let category = ItemCategory(rawValue: outcome.category) else { continue }
                    let result = outcome.result
                    if case .success(let scan) = result {
                        await cleaner.register(scan.items, for: category)
                        guard current == generation else { continue }
                    }
                    apply(result, to: category)
                }
            }
            if current == generation {
                isScanning = false
                refreshDisk()
                // A partial scan refreshes some categories; the rest keep their earlier date.
                if categories == nil || scannedAt == nil { scannedAt = .now }
                if categories == nil, let free = disk?.free {
                    history.samples = Array((history.samples + [SpaceSample(date: .now, free: free)]).suffix(400))
                    store?.save(history)
                }
                remember()
            }
        }
    }

    func cancelScan() {
        generation += 1
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        for (category, state) in states where state == .scanning {
            states[category] = .idle
        }
    }

    private func discard(_ category: ItemCategory) {
        let ids = Set((items[category] ?? []).map(\.id))
        checked.subtract(ids)
        highlighted.subtract(ids)
        items[category] = nil
        notes[category] = nil
        states[category] = nil
    }

    private func apply(_ result: Result<ScanResult, any Error>, to category: ItemCategory) {
        switch result {
        case .success(let scan):
            // Results kept on screen during a refresh may list things that are gone now.
            let gone = Set((items[category] ?? []).map(\.id)).subtracting(scan.items.map(\.id))
            checked.subtract(gone)
            highlighted.subtract(gone)
            items[category] = scan.items
            notes[category] = scan.note
            checked.formUnion(scan.items.filter { $0.risk == .safe && $0.isRemovable }.map(\.id))
            states[category] = .done
        case .failure(let error):
            discard(category)
            states[category] = .unavailable(
                error as? ScanUnavailable ?? ScanUnavailable(kind: .failed, message: error.localizedDescription))
        }
    }

    // MARK: - Cleaning

    /// Opens the confirmation for what is ticked on the screen in view. From a category's
    /// list that is only that category's items; ticks elsewhere are left alone.
    func requestClean() {
        open(scope: currentCategory.map { Set((items[$0] ?? []).map(\.id)) })
    }

    /// Opens the confirmation for exactly these items. Other ticks stay as they are.
    func requestClean(only ids: [String]) {
        guard !isScanning, !isCleaning else { return }
        setChecked(true, ids: ids)
        open(scope: Set(ids))
    }

    private func open(scope: Set<String>?) {
        guard !isScanning, !isCleaning else { return }
        cleanScope = scope
        guard !pendingItems.isEmpty else { return }
        cleanRun = nil
        showCleanSheet = true
    }

    /// Shows one project's items in the category that holds most of them.
    func review(project: ProjectTotal) {
        sidebar = .category(project.category)
        searchText = project.name
    }

    /// `confirmed` holds the IDs of Has-work items the user agreed to in the sheet.
    func clean(confirmed: Set<String>) {
        guard !isCleaning else { return }
        let selected = pendingItems
        let ids = selected.filter { $0.risk != .hasWork || confirmed.contains($0.id) }.map(\.id)
        guard !ids.isEmpty else { return }
        let options = CleanOptions(moveToTrash: settings.moveToTrash, confirmedHasWork: confirmed)
        let affected = Set(selected.map(\.category))
        let wanted = Set(ids)
        cleanRun = CleanRun(queue: selected.filter { wanted.contains($0.id) }
            .sorted { ($0.order, $0.id) < ($1.order, $1.id) })

        Task { [cleaner] in
            let outcomes = await cleaner.clean(ids: ids, options: options) { outcome in
                await self.record(outcome)
            }
            cleanRun?.finished = true
            // Worktrees and dependency folders are slow to scan and simply disappear
            // when removed, so drop them from the lists here. Everything else is quick
            // to scan and may only have shrunk, so scan it again.
            let local: Set<ItemCategory> = [.worktrees, .dependencies]
            let removed = outcomes.filter(\.succeeded).map(\.item).filter { local.contains($0.category) }
            for category in local { await forget(removed, in: category) }
            if let cleanRun { record(cleanRun) }
            remember()
            let rescan = affected.subtracting(local)
            if rescan.isEmpty {
                refreshDisk()
            } else {
                scan(ItemCategory.allCases.filter { rescan.contains($0) && !settings.disabledCategories.contains($0) })
            }
        }
    }

    /// Drops removed items from a category, along with anything that was inside
    /// them (a removed worktree takes its dependency folders with it).
    private func forget(_ removed: [Item], in category: ItemCategory) async {
        guard !removed.isEmpty, let current = items[category] else { return }
        let ids = Set(removed.map(\.id))
        let folders = removed.compactMap { $0.path?.path }
        let kept = current.filter { item in
            if ids.contains(item.id) { return false }
            guard let path = item.path?.path else { return true }
            return !folders.contains { path.hasPrefix($0 + "/") }
        }
        let gone = Set(current.map(\.id)).subtracting(kept.map(\.id))
        checked.subtract(gone)
        highlighted.subtract(gone)
        items[category] = kept
        await cleaner.register(kept, for: category)
    }

    private func record(_ outcome: CleanOutcome) {
        cleanRun?.outcomes.append(outcome)
    }

    func dismissCleanSheet() {
        showCleanSheet = false
    }

    private func refreshDisk() {
        let values = try? home.resourceValues(
            forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        if let total = values?.volumeTotalCapacity,
           let free = values?.volumeAvailableCapacityForImportantUsage {
            disk = DiskSpace(total: Int64(total), free: free)
        }
    }
}
