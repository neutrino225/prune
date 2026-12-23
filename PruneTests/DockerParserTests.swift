import Foundation
import Testing
@testable import Prune

struct DockerParserTests {
    /// Shape captured from `docker system df -v --format json`, trimmed.
    static let sample = """
    {"Images":[
      {"Containers":"0","ID":"sha256:111111111111aaaaaaaaaaaa","Repository":"<none>","Tag":"<none>","Size":"1.01GB","SharedSize":"2B","UniqueSize":"1.005GB"},
      {"Containers":"0","ID":"sha256:222222222222bbbbbbbbbbbb","Repository":"example/storage","Tag":"latest","Size":"1.07GB","UniqueSize":"1.07GB"},
      {"Containers":"3","ID":"sha256:333333333333cccccccccccc","Repository":"example/postgres","Tag":"pg17","Size":"656MB","UniqueSize":"655.7MB"}],
     "Containers":[
      {"ID":"d8ab","Names":"db-1","Image":"example/postgres:pg17","State":"running","Size":"2.58MB"},
      {"ID":"9e0d","Names":"spike-1","Image":"example/postgres:pg17","State":"exited","Size":"16.4kB"}],
     "Volumes":[
      {"Name":"used","Links":"1","Size":"2.253GB"},
      {"Name":"orphan","Links":"0","Size":"1.036GB"}],
     "BuildCache":[{"ID":"a","Size":"100MB","InUse":"false"},{"ID":"b","Size":"50MB","InUse":"true"}]}
    """

    @Test func parsesSizes() {
        #expect(DockerParser.bytes("1.01GB") == 1_010_000_000)
        #expect(DockerParser.bytes("16.4kB") == 16_400)
        #expect(DockerParser.bytes("0B") == 0)
        #expect(DockerParser.bytes("2.58MB (virtual 80MB)") == 2_580_000)
        #expect(DockerParser.bytes("N/A") == 0)
    }

    @Test func listsOnlyWhatIsUnused() throws {
        let items = DockerParser.items(from: try DockerParser.parse(Self.sample))
        #expect(items.map(\.title) == ["spike-1", "111111111111", "example/storage:latest", "orphan", "Build cache"])
        #expect(items.map(\.risk) == [.review, .safe, .review, .hasWork, .safe])
        #expect(items.last?.size == 100_000_000)
        #expect(items[2].action == .command(tool: "docker", arguments: ["image", "rm", "example/storage:latest"]))
    }

    @Test func toleratesNullSections() throws {
        let usage = try DockerParser.parse(#"{"Images":null,"Containers":[],"Volumes":null,"BuildCache":[]}"#)
        #expect(DockerParser.items(from: usage).isEmpty)
    }

    @Test func reportsDockerMissing() async throws {
        let home = try TempHome()
        let context = home.context(shell: FakeShell(available: []))
        do {
            _ = try await DockerScanner().scan(context)
            Issue.record("Expected a failure")
        } catch let problem as ScanUnavailable {
            #expect(problem.kind == .toolMissing)
        }
    }

    @Test(arguments: [
        "Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?",
        "failed to connect to the docker API at unix:///Users/dev/.docker/run/docker.sock",
    ])
    func reportsDaemonNotRunning(message: String) async throws {
        let home = try TempHome()
        let context = home.context(shell: FakeShell(status: 1, stderr: message))
        do {
            _ = try await DockerScanner().scan(context)
            Issue.record("Expected a failure")
        } catch let problem as ScanUnavailable {
            #expect(problem.kind == .daemonStopped)
        }
    }
}
