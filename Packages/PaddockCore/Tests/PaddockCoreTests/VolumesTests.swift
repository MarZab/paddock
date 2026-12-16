import Foundation
import Testing
@testable import PaddockCore

/// sbx 0.57's kit volumes, from `capture:cli volumes` (PAD-172): a probe kit's volume@1 with size and
/// mode, while its sandbox runs, after `sbx rm`, and after `sbx volume rm`.
@Suite("sbx volume")
struct VolumesTests {
    let sbx = URL(fileURLWithPath: "/opt/homebrew/bin/sbx")
    static let probe = "sandbox-volume-407d89648621542d92b9d0e394bbbb22e1dcccb6bfc1e9265dd3e22b3509dc5a"

    @Test func aVolumeWhileItsSandboxRuns() throws {
        let volumes = try Fixture.decode([SbxVolume].self, "sbx", "volume-ls.json")
        #expect(volumes == [SbxVolume(name: Self.probe, sandboxName: "m0-vol", path: "/home/agent/paddock-probe-data",
                                      size: "67108864", mode: "0700", inUse: true, mounted: true)])
        #expect(volumes[0].capacity == Int64(64 * 1024 * 1024))
    }

    @Test func keptAfterItsSandboxWasRemoved() throws {
        let volumes = try Fixture.decode([SbxVolume].self, "sbx", "volume-ls-removed.json")
        #expect(volumes.map(\.name) == [Self.probe])
        #expect(!volumes[0].inUse && !volumes[0].mounted)
    }

    @Test func noneLeftAfterVolumeRm() throws {
        #expect(try Fixture.decode([SbxVolume].self, "sbx", "volume-ls-empty.json").isEmpty)
        let removed = try Fixture.decode([SbxActionResult].self, "sbx", "volume-rm.json")
        #expect(removed == [SbxActionResult(action: "removed", resource: "volume", name: Self.probe)])
    }

    /// A kit that gives no size or mode lists both empty (the first capture's path-only kit).
    @Test func noSizeOrModeIsEmpty() throws {
        let json = #"[{"in_use":false,"mode":"","mounted":false,"name":"sandbox-volume-c79e","path":"/home/agent/x","sandbox_name":"a","size":""}]"#
        let volume = try #require(try JSONCoding.decode([SbxVolume].self, from: Data(json.utf8)).first)
        #expect(volume.size.isEmpty && volume.mode.isEmpty && volume.capacity == nil)
    }

    /// `sbx volume ls` has no byte size; `sbx df` has it by the same name, and other volumes besides.
    @Test func dfSizesItByName() throws {
        let usage = try Fixture.decode(SbxDiskUsage.self, "sbx", "volume-df.json")
        let size = try #require(usage.size(ofVolume: Self.probe))
        #expect(size > 8 * 1024 * 1024)  // the 8 MiB the probe wrote, and the filesystem
        #expect(usage.volumes.first { $0.name == Self.probe }?.links == 0)
        #expect(usage.size(ofVolume: "sandbox-volume-none") == nil)
        #expect(usage.volumes.contains { $0.name.hasSuffix("-docker") })
    }

    @Test func listsWithJSONForOneSandboxOrAll() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["volume", "ls", "--json"], with: try Fixture.data("sbx", "volume-ls.json"))
        runner.respond(to: ["volume", "ls", "--sandbox", "m0-vol", "--json"], with: try Fixture.data("sbx", "volume-ls.json"))
        let service = SbxService(runner: runner, sbx: sbx)
        #expect(try await service.volumes().count == 1)
        #expect(try await service.volumes(sandbox: "m0-vol").first?.sandboxName == "m0-vol")
        #expect(runner.calls == [["volume", "ls", "--json"], ["volume", "ls", "--sandbox", "m0-vol", "--json"]])
    }

    @Test func removesAVolumeNoSandboxHas() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["volume", "ls", "--json"], with: try Fixture.data("sbx", "volume-ls-removed.json"))
        runner.respond(to: ["volume", "rm", "--force", "--json", Self.probe], with: try Fixture.data("sbx", "volume-rm.json"))
        let removed = try await SbxService(runner: runner, sbx: sbx).removeVolumes([Self.probe])
        #expect(removed.map(\.name) == [Self.probe])
        #expect(runner.calls.last == ["volume", "rm", "--force", "--json", Self.probe])
    }

    @Test func neverAsksToRemoveOneInUse() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["volume", "ls", "--json"], with: try Fixture.data("sbx", "volume-ls.json"))
        await #expect(throws: SbxVolumeError.inUse(Self.probe, sandbox: "m0-vol")) {
            try await SbxService(runner: runner, sbx: self.sbx).removeVolumes([Self.probe])
        }
        #expect(!runner.calls.contains { $0.starts(with: ["volume", "rm"]) })
    }

    /// Only names sbx lists reach argv: a flag, or a volume gone meanwhile, is refused first.
    @Test(arguments: ["--all", "sandbox-volume-gone", ""])
    func neverAsksToRemoveOneNotListed(name: String) async throws {
        let runner = FakeRunner()
        runner.respond(to: ["volume", "ls", "--json"], with: try Fixture.data("sbx", "volume-ls-removed.json"))
        await #expect(throws: SbxVolumeError.notListed(name)) {
            try await SbxService(runner: runner, sbx: self.sbx).removeVolumes([Self.probe, name])
        }
        #expect(!runner.calls.contains { $0.starts(with: ["volume", "rm"]) })
    }

    @Test func removingNothingAsksNothing() async throws {
        let runner = FakeRunner()
        #expect(try await SbxService(runner: runner, sbx: sbx).removeVolumes([]).isEmpty)
        #expect(runner.calls.isEmpty)
    }
}
