import Foundation

struct DockerDiskUsage: Sendable, Decodable {
    struct Image: Sendable, Decodable {
        let ID: String
        let Repository: String
        let Tag: String
        let Containers: String
        let Size: String
        let UniqueSize: String?
    }
    struct Container: Sendable, Decodable {
        let ID: String
        let Names: String
        let Image: String
        let State: String
        let Size: String
    }
    struct Volume: Sendable, Decodable {
        let Name: String
        let Links: String
        let Size: String
    }
    struct Cache: Sendable, Decodable {
        let Size: String
        let InUse: String?
    }

    let Images: [Image]?
    let Containers: [Container]?
    let Volumes: [Volume]?
    let BuildCache: [Cache]?
}

/// Parses `docker system df -v --format json`.
enum DockerParser {
    static func parse(_ json: String) throws -> DockerDiskUsage {
        try JSONDecoder().decode(DockerDiskUsage.self, from: Data(json.utf8))
    }

    /// Docker prints decimal sizes such as "1.01GB", "16.4kB" or "2.58MB (virtual 80MB)".
    static func bytes(_ text: String) -> Int64 {
        let value = text.split(separator: " ").first.map(String.init) ?? ""
        let number = value.prefix { $0.isNumber || $0 == "." }
        guard let amount = Double(number) else { return 0 }
        let scale: Double = switch value.dropFirst(number.count).uppercased() {
        case "KB": 1e3
        case "MB": 1e6
        case "GB": 1e9
        case "TB": 1e12
        default: 1
        }
        return Int64((amount * scale).rounded())
    }

    static func items(from usage: DockerDiskUsage) -> [Item] {
        var items: [Item] = []

        for container in usage.Containers ?? [] where !["running", "paused", "restarting"].contains(container.State) {
            items.append(item(
                "container:\(container.ID)", title: container.Names, kind: "Stopped container",
                size: bytes(container.Size), risk: .review, status: "Stopped",
                reason: "This container from \(container.Image) isn’t running.",
                cost: "Files saved inside the container go with it. Your volumes stay.",
                arguments: ["container", "rm", container.ID], order: 20))
        }

        for image in usage.Images ?? [] where Int(image.Containers) == 0 {
            let dangling = image.Repository == "<none>"
            let tagged = !dangling && image.Tag != "<none>"
            let reference = tagged ? "\(image.Repository):\(image.Tag)" : image.ID
            let shortID = String(image.ID.replacingOccurrences(of: "sha256:", with: "").prefix(12))
            items.append(item(
                "image:\(image.ID):\(reference)",
                title: dangling ? shortID : (tagged ? reference : image.Repository),
                kind: dangling ? "Leftover image" : "Unused image",
                size: bytes(image.UniqueSize ?? image.Size),
                risk: dangling ? .safe : .review, status: dangling ? "Leftover" : "Unused",
                reason: dangling ? "An older build left this behind." : "No container uses this image.",
                cost: dangling ? "Nothing uses it, so you won’t miss it." : "You’ll need to pull or build it again to use it.",
                arguments: ["image", "rm", reference], order: 30))
        }

        for volume in usage.Volumes ?? [] where Int(volume.Links) == 0 {
            items.append(item(
                "volume:\(volume.Name)", title: volume.Name, kind: "Unused volume",
                size: bytes(volume.Size), risk: .hasWork, status: "Holds data",
                reason: "Volumes often hold databases. No container is using this one right now.",
                cost: "The data inside is gone for good.",
                arguments: ["volume", "rm", volume.Name], order: 40))
        }

        let cache = (usage.BuildCache ?? []).filter { $0.InUse != "true" }.reduce(Int64(0)) { $0 + bytes($1.Size) }
        if cache > 0 {
            items.append(item(
                "buildcache", title: "Build cache", kind: "Build cache", size: cache,
                risk: .safe, status: "Rebuilds itself",
                reason: "Saved build steps. Docker may keep some, so you could get back a little less.",
                cost: "Your next build takes longer.",
                arguments: ["builder", "prune", "-f"], order: 50))
        }
        return items
    }

    private static func item(
        _ id: String, title: String, kind: String, size: Int64, risk: Risk, status: String,
        reason: String, cost: String, arguments: [String], order: Int
    ) -> Item {
        Item(id: "docker:\(id)", category: .docker, title: title, subtitle: kind, path: nil,
             size: size, modified: nil, risk: risk, status: status, reason: reason, cost: cost,
             action: .command(tool: "docker", arguments: arguments), order: order)
    }
}
