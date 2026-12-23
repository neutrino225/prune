import Foundation

struct DockerScanner: ItemScanner {
    let category = ItemCategory.docker
    static let diskImagePath = "Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"

    func scan(_ context: ScanContext) async throws -> ScanResult {
        guard await context.shell.isAvailable("docker") else {
            throw ScanUnavailable(kind: .toolMissing, message: "Install Docker to see what it’s storing.")
        }
        let result = try await context.shell.run("docker", ["system", "df", "-v", "--format", "json"], timeout: 90)
        guard result.succeeded else { throw Self.failure(result) }
        let usage: DockerDiskUsage
        do {
            usage = try DockerParser.parse(result.stdout)
        } catch {
            throw ScanUnavailable(kind: .failed, message: "Sweep couldn’t read Docker’s reply. Try scanning again.")
        }

        var note: String?
        let image = context.home.appendingPathComponent(Self.diskImagePath)
        if FileProbe.exists(image) {
            let size = try DiskSizer.measure(image).bytes
            note = "Disk image \(size.byteText), shrinks a while after cleaning"
        }
        return ScanResult(items: DockerParser.items(from: usage), note: note)
    }

    static func failure(_ result: CommandResult) -> ScanUnavailable {
        let text = result.errorText.lowercased()
        let stopped = ["cannot connect to the docker daemon", "failed to connect to the docker api",
                       "is the docker daemon running", "docker.sock"].contains { text.contains($0) }
        return stopped
            ? ScanUnavailable(kind: .daemonStopped, message: "Docker isn’t running.")
            : ScanUnavailable(kind: .failed, message: result.errorText)
    }
}
