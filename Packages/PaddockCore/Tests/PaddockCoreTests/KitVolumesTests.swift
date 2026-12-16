import Foundation
import Testing
@testable import PaddockCore

/// A kit's volumes against the ones sbx keeps for the sandbox name (PAD-174): sbx refuses a create
/// whose kit asks for another size than a kept volume (capture:cli volume-changes, PAD-173).
@Suite("Kit volumes")
struct KitVolumesTests {
    static func kit(_ capabilities: String) throws -> SbxKitDescriptor {
        try SbxKitDescriptor.load(from: Data("""
        schemaVersion: "3"
        kind: mixin
        version: "0.1.0"
        provides: [probe]
        capabilities:
        \(capabilities)
        """.utf8))
    }

    static func kept(_ path: String, size: String = "", mode: String = "", mounted: Bool = false) -> SbxVolume {
        SbxVolume(name: "sandbox-volume-\(path.count)", sandboxName: "app", path: path, size: size, mode: mode, inUse: true, mounted: mounted)
    }

    @Test func readsVolumeCapabilitiesOnly() throws {
        let descriptor = try Self.kit("""
          - type: com.docker.sandbox/volume@1
            config: { path: /home/agent/a, size: "67108864", mode: "0700" }
          - type: com.docker.sandbox/volume@1
            config: { path: /home/agent/b, size: 134217728 }
          - type: com.docker.sandbox/volume@1
            config: { path: /home/agent/c, mode: 0700 }
          - type: com.docker.sandbox/volume@1
            config: { path: "${{ kit.env.DATA }}" }
          - type: com.docker.sandbox/port@1
            config: { port: 3000 }
        """)
        #expect(KitVolumes.declared(in: descriptor) == [
            .init(path: "/home/agent/a", size: "67108864", mode: "0700"),
            // a number in YAML reads as sbx keeps it
            .init(path: "/home/agent/b", size: "134217728", mode: ""),
            // a mode as a YAML number is not compared: its base is not certain
            .init(path: "/home/agent/c", size: "", mode: nil),
        ])
    }

    /// The capture's refusal: the same path, another size.
    @Test func anotherSizeOrModeAtAKeptPathConflicts() {
        let declared = [KitVolumes.Declared(path: "/home/agent/vol-a", size: "134217728", mode: "0700")]
        let conflicts = KitVolumes.conflicts(declared, retained: [Self.kept("/home/agent/vol-a", size: "67108864")])
        #expect(conflicts == [
            .init(path: "/home/agent/vol-a", field: "size", retained: "67108864", requested: "134217728"),
            .init(path: "/home/agent/vol-a", field: "mode", retained: "", requested: "0700"),
        ])
        #expect(conflicts[1].description == "the volume at /home/agent/vol-a is kept with mode none (sbx's default), and a kit now asks for 0700")
    }

    /// The capture's working steps: a new path, the same values, a volume the kit dropped, an
    /// unknown mode.
    @Test func whatSbxAcceptsPasses() {
        let kept = [Self.kept("/home/agent/vol-a", size: "67108864"), Self.kept("/home/agent/vol-b", size: "67108864")]
        #expect(KitVolumes.conflicts([.init(path: "/home/agent/vol-c", size: "1")], retained: kept).isEmpty)
        #expect(KitVolumes.conflicts([.init(path: "/home/agent/vol-a", size: "67108864")], retained: kept).isEmpty)
        #expect(KitVolumes.conflicts([], retained: kept).isEmpty)
        #expect(KitVolumes.conflicts([.init(path: "/home/agent/vol-a", size: "67108864", mode: nil)], retained: kept).isEmpty)
    }

    // MARK: - Recreate and create

    /// A project whose own kit declares a 128 MiB volume at /home/agent/data, confirmed.
    static func setup() throws -> ProjectRunnerTests.Setup {
        var setup = try ProjectRunnerTests.Setup()
        try SandboxFiles.write(SandboxFiles.files(.init(name: "paddock-app", agent: "claude", workload: "docker.io/sbx/claude:latest")),
                               into: setup.project.folder)
        let kit = SandboxFiles.kitName(for: "paddock-app")
        let file = "\(setup.project.folder)/\(SandboxFiles.kitPath(for: "paddock-app"))/\(kit).yaml"
        let text = try String(contentsOfFile: file, encoding: .utf8)
        let volume = "capabilities:\n  - type: com.docker.sandbox/volume@1\n    config:\n      path: /home/agent/data\n      size: \"134217728\"\n"
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasPrefix("capabilities: []") ? volume.dropLast() : $0 }
        try Data(lines.joined(separator: "\n").utf8).write(to: URL(fileURLWithPath: file))
        let environment = try #require(setup.environment)
        #expect(environment.problems.isEmpty)
        setup.project = EnvironmentReview.make(environment, project: setup.project, globalRules: []).approve(setup.project, declined: [])
        return setup
    }

    static func keep(_ setup: ProjectRunnerTests.Setup, size: String) {
        let json = #"[{"in_use":true,"mode":"","mounted":true,"name":"sandbox-volume-1","path":"/home/agent/data","sandbox_name":"paddock-app","size":"\#(size)"}]"#
        setup.runner.respond(to: ["volume", "ls", "--sandbox", "paddock-app", "--json"], with: Data(json.utf8))
    }

    @Test func recreateStopsBeforeRemovingWhenSbxWouldRefuse() async throws {
        let setup = try Self.setup()
        defer { setup.cleanup() }
        Self.keep(setup, size: "67108864")
        await #expect(throws: ProjectRunError.volumeDiffers(sandbox: "paddock-app", [
            .init(path: "/home/agent/data", field: "size", retained: "67108864", requested: "134217728"),
        ])) {
            try await setup.service.apply(.recreate, for: setup.project, app: setup.app, models: setup.models)
        }
        #expect(setup.runner.calls.contains(["volume", "ls", "--sandbox", "paddock-app", "--json"]))
        #expect(!setup.runner.calls.contains { $0.first == "rm" || $0.first == "env" || $0.first == "create" })
    }

    /// A volume left by a removed sandbox stops a create the same way.
    @Test func createStopsToo() async throws {
        let setup = try Self.setup()
        defer { setup.cleanup() }
        Self.keep(setup, size: "")
        await #expect(throws: ProjectRunError.self) {
            try await setup.service.create(setup.project, app: setup.app, models: setup.models)
        }
        #expect(!setup.runner.calls.contains { $0.first == "env" || $0.first == "create" })
    }

    @Test func theSameVolumeRecreates() async throws {
        let setup = try Self.setup()
        defer { setup.cleanup() }
        Self.keep(setup, size: "134217728")
        try await setup.service.apply(.recreate, for: setup.project, app: setup.app, models: setup.models)
        #expect(setup.runner.calls.contains { $0.starts(with: ["rm"]) })
        #expect(setup.runner.calls.contains { $0.starts(with: ["env", "create"]) })
    }

    /// No volume in any kit: sbx is not asked.
    @Test func noVolumeNoCall() async throws {
        let setup = try ProjectRunnerTests.Setup()
        defer { setup.cleanup() }
        try await setup.service.apply(.recreate, for: setup.project, app: setup.app, models: setup.models)
        #expect(!setup.runner.calls.contains { $0.starts(with: ["volume"]) })
        #expect(setup.runner.calls.contains { $0.first == "create" })
    }
}
