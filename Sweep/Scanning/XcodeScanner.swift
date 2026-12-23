import Foundation

struct XcodeScanner: ItemScanner {
    let category = ItemCategory.xcode

    private struct Folder {
        var name: String
        var path: String
        var risk: Risk
        var reason: String
        var cost: String
        var alwaysTrash = false
    }

    private static let folders: [Folder] = [
        Folder(name: "DerivedData", path: "Library/Developer/Xcode/DerivedData", risk: .safe,
               reason: "Build output and search indexes.", cost: "Your next build starts from scratch."),
        Folder(name: "Archives", path: "Library/Developer/Xcode/Archives", risk: .review,
               reason: "Builds you’ve shipped, with their debug symbols. Xcode can’t recreate them.",
               cost: "These go to the Trash. Without them, old crash reports are hard to read.",
               alwaysTrash: true),
        Folder(name: "iOS device support", path: "Library/Developer/Xcode/iOS DeviceSupport", risk: .safe,
               reason: "Files Xcode copied from your devices.", cost: "Xcode copies them again when you connect a device."),
        Folder(name: "Simulator caches", path: "Library/Developer/CoreSimulator/Caches", risk: .safe,
               reason: "Temporary files used by simulators.", cost: "Your next simulator start takes a little longer."),
    ]

    func scan(_ context: ScanContext) async throws -> ScanResult {
        var items: [Item] = []
        for folder in Self.folders {
            let url = context.home.appendingPathComponent(folder.path, isDirectory: true)
            guard FileProbe.isRealDirectory(url) else { continue }
            let usage = try DiskSizer.measure(url)
            guard usage.bytes > 0 else { continue }
            var action: CleanAction? = .deleteContents(url)
            if (try? context.policy.validate(url)) == nil { action = nil }
            items.append(Item(
                id: "xcode:\(folder.path)", category: category, title: folder.name,
                subtitle: context.abbreviate(url), path: url, size: usage.bytes, modified: usage.newest,
                risk: folder.risk, status: folder.risk == .safe ? "Comes back" : "Can’t be rebuilt",
                reason: folder.reason, cost: folder.cost, action: action, alwaysTrash: folder.alwaysTrash))
        }
        if let simulators = try await unavailableSimulators(context) { items.append(simulators) }
        return ScanResult(items: items)
    }

    /// Device IDs from `simctl list devices unavailable -j`.
    static func unavailableDevices(fromJSON json: String) -> [String] {
        struct Listing: Decodable {
            struct Device: Decodable { let udid: String }
            let devices: [String: [Device]]
        }
        let listing = try? JSONDecoder().decode(Listing.self, from: Data(json.utf8))
        return listing?.devices.values.flatMap { $0.map(\.udid) } ?? []
    }

    private func unavailableSimulators(_ context: ScanContext) async throws -> Item? {
        guard await context.shell.isAvailable("xcrun") else { return nil }
        let result = try await context.shell.run("xcrun", ["simctl", "list", "devices", "unavailable", "-j"], timeout: 60)
        guard result.succeeded else { return nil }
        let devices = Self.unavailableDevices(fromJSON: result.stdout)
        guard !devices.isEmpty else { return nil }
        let base = context.home.appendingPathComponent("Library/Developer/CoreSimulator/Devices")
        var size: Int64 = 0
        for device in devices {
            size += try DiskSizer.measure(base.appendingPathComponent(device)).bytes
        }
        return Item(
            id: "xcode:unavailable-simulators", category: category,
            title: "Unavailable simulators (\(devices.count))", subtitle: "CoreSimulator", path: nil,
            size: size, modified: nil, risk: .safe, status: "Can’t run",
            reason: "Simulators for system versions you no longer have.",
            cost: "Their apps and data are removed. They can’t start anyway.",
            action: .command(tool: "xcrun", arguments: ["simctl", "delete", "unavailable"]))
    }
}
