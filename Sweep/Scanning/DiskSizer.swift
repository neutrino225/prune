import Foundation

struct DiskUsage: Sendable, Equatable {
    var bytes: Int64 = 0
    /// Newest modification date, ignoring `.git` and `node_modules`.
    var newest: Date?
}

/// Allocated size on disk. Never follows symlinks; hard links count once per walk.
enum DiskSizer {
    static func measure(_ url: URL, ignoringDatesIn ignored: Set<String> = [".git", "node_modules"]) throws -> DiskUsage {
        try Task.checkCancellation()
        var usage = DiskUsage()
        var root = stat()
        guard lstat(url.path, &root) == 0 else { return usage }
        usage.newest = Date(timeIntervalSince1970: Double(root.st_mtimespec.tv_sec))
        guard (root.st_mode & S_IFMT) == S_IFDIR else {
            usage.bytes = Int64(root.st_blocks) * 512
            return usage
        }

        let walk = BulkWalk(root: url.path, ignored: FileWalk.Names(ignored))
        // The calling thread takes part, so it is the one that notices cancellation.
        DispatchQueue.concurrentPerform(iterations: BulkWalk.workers) { _ in walk.work() }
        try Task.checkCancellation()
        usage.bytes = walk.bytes
        if let newest = walk.newest, newest > (usage.newest ?? .distantPast) { usage.newest = newest }
        return usage
    }

    /// Measures several folders, a few at a time.
    static func measureAll(_ urls: [URL], width: Int = 8) async throws -> [URL: DiskUsage] {
        try await withThrowingTaskGroup(of: (URL, DiskUsage).self) { group in
            var pending = urls.makeIterator()
            var results: [URL: DiskUsage] = [:]
            func addNext() {
                guard let url = pending.next() else { return }
                group.addTask { (url, try measure(url)) }
            }
            for _ in 0..<width { addNext() }
            while let (url, usage) = try await group.next() {
                results[url] = usage
                addNext()
            }
            return results
        }
    }
}

/// Sizes one folder tree. Each directory is read with `getattrlistbulk`, which
/// returns the attributes of many entries per call, and several threads share
/// the list of directories still to read.
private final class BulkWalk: @unchecked Sendable {
    static let workers = min(max(ProcessInfo.processInfo.activeProcessorCount / 2, 2), 6)

    private struct Directory {
        var path: String
        /// Inside a folder whose dates don't count (`.git`, `node_modules`).
        var datesIgnored: Bool
    }

    private struct FileID: Hashable {
        var device: Int32
        var file: UInt64
    }

    private let ignored: FileWalk.Names
    private let condition = NSCondition()
    // Guarded by `condition`.
    private var pending: [Directory]
    private var active = 0
    private var cancelled = false
    private var seenLinks = Set<FileID>()
    private(set) var bytes: Int64 = 0
    private var newestSeconds: Double = 0

    var newest: Date? { newestSeconds > 0 ? Date(timeIntervalSince1970: newestSeconds) : nil }

    init(root: String, ignored: FileWalk.Names) {
        self.ignored = ignored
        pending = [Directory(path: root, datesIgnored: false)]
    }

    func work() {
        let capacity = 256 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 8)
        defer { buffer.deallocate() }

        while true {
            condition.lock()
            while pending.isEmpty, active > 0, !cancelled { condition.wait() }
            guard !cancelled, let directory = pending.popLast() else {
                condition.broadcast()
                condition.unlock()
                return
            }
            active += 1
            condition.unlock()

            var found: [Directory] = []
            var localBytes: Int64 = 0
            var localNewest: Double = 0
            var links: [(FileID, Int64)] = []
            read(directory, buffer, capacity, &found, &localBytes, &localNewest, &links)

            condition.lock()
            for (id, size) in links where seenLinks.insert(id).inserted { localBytes += size }
            bytes += localBytes
            newestSeconds = max(newestSeconds, localNewest)
            pending.append(contentsOf: found)
            active -= 1
            if Task.isCancelled { cancelled = true }
            condition.broadcast()
            condition.unlock()
        }
    }

    private func read(
        _ directory: Directory, _ buffer: UnsafeMutableRawPointer, _ capacity: Int,
        _ found: inout [Directory], _ bytes: inout Int64, _ newest: inout Double, _ links: inout [(FileID, Int64)]
    ) {
        let descriptor = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }

        var request = attrlist()
        request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_NAME)
            | attrgroup_t(ATTR_CMN_DEVID) | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME)
            | attrgroup_t(ATTR_CMN_FILEID) | attrgroup_t(bitPattern: ATTR_CMN_ERROR)
        request.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT) | attrgroup_t(ATTR_FILE_ALLOCSIZE)

        while true {
            let count = getattrlistbulk(descriptor, &request, buffer, capacity, 0)
            guard count > 0 else { return }
            var entry = buffer
            for _ in 0..<count {
                let length = Int(entry.loadUnaligned(as: UInt32.self))
                defer { entry += length }
                var field = entry + 4
                let returned = field.loadUnaligned(as: attribute_set_t.self)
                field += MemoryLayout<attribute_set_t>.size

                // Attributes follow in a fixed order; each is present only if returned.
                if returned.commonattr & attrgroup_t(bitPattern: ATTR_CMN_ERROR) != 0 {
                    let error = field.loadUnaligned(as: UInt32.self)
                    field += 4
                    if error != 0 { continue }
                }
                guard returned.commonattr & attrgroup_t(ATTR_CMN_NAME) != 0 else { continue }
                let reference = field.loadUnaligned(as: attrreference_t.self)
                let name = (field + Int(reference.attr_dataoffset)).assumingMemoryBound(to: CChar.self)
                field += MemoryLayout<attrreference_t>.size

                var device: Int32 = 0
                if returned.commonattr & attrgroup_t(ATTR_CMN_DEVID) != 0 {
                    device = field.loadUnaligned(as: Int32.self)
                    field += 4
                }
                var type: UInt32 = 0
                if returned.commonattr & attrgroup_t(ATTR_CMN_OBJTYPE) != 0 {
                    type = field.loadUnaligned(as: UInt32.self)
                    field += 4
                }
                var modified: Double = 0
                if returned.commonattr & attrgroup_t(ATTR_CMN_MODTIME) != 0 {
                    let time = field.loadUnaligned(as: timespec.self)
                    modified = Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
                    field += MemoryLayout<timespec>.size
                }
                var file: UInt64 = 0
                if returned.commonattr & attrgroup_t(ATTR_CMN_FILEID) != 0 {
                    file = field.loadUnaligned(as: UInt64.self)
                    field += 8
                }
                var linkCount: UInt32 = 1
                if returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 {
                    linkCount = field.loadUnaligned(as: UInt32.self)
                    field += 4
                }
                var allocated: Int64 = 0
                if returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 {
                    allocated = field.loadUnaligned(as: Int64.self)
                }

                let datesIgnored = directory.datesIgnored || ignored.contains(name)
                if !datesIgnored, modified > newest { newest = modified }

                if type == VDIR.rawValue {
                    found.append(Directory(path: directory.path + "/" + String(cString: name), datesIgnored: datesIgnored))
                } else if type == VREG.rawValue, linkCount > 1 {
                    links.append((FileID(device: device, file: file), allocated))
                } else {
                    bytes += allocated
                }
            }
        }
    }
}
