import Foundation
import Testing
@testable import PaddockCore

/// Adding and removing a volume in a project's own kit file (PAD-173): one capability changes,
/// every other line stays as written.
@Suite("Kit file edit")
struct KitFileEditTests {
    static let volume = KitFileEdit.Volume(path: "/home/agent/cache", size: "536870912", mode: "0700")

    /// The kit Paddock writes for a new project: `capabilities: []` with a comment.
    static var emptyKit: String {
        SandboxFiles.kitFile(.init(name: "app", agent: "claude", workload: "docker.io/sbx/claude:latest"))
    }

    /// Paddock's kit with a network policy: a block list.
    static var listKit: String {
        SandboxFiles.kitFile(.init(name: "app", agent: "claude", workload: "docker.io/sbx/claude:latest", allow: ["api.example.com"]))
    }

    static func capabilities(_ text: String) throws -> [SbxKitDescriptor.Capability] {
        try SbxKitDescriptor.load(from: Data(text.utf8)).capabilities
    }

    @Test func addsToAnEmptyListKeepingTheRest() throws {
        let edited = try KitFileEdit.adding(Self.volume, to: Self.emptyKit)
        #expect(try Self.capabilities(edited) == [KitFileEdit.capability(Self.volume)])
        #expect(KitVolumes.declared(in: try SbxKitDescriptor.load(from: Data(edited.utf8))) == [Self.volume.declared])
        // every line but the list's header is still there
        let kept = Self.emptyKit.components(separatedBy: "\n").filter { !$0.hasPrefix("capabilities:") }
        #expect(kept.allSatisfy(edited.components(separatedBy: "\n").contains))
    }

    @Test func appendsToABlockListInItsIndent() throws {
        let before = try Self.capabilities(Self.listKit)
        let edited = try KitFileEdit.adding(Self.volume, to: Self.listKit)
        #expect(try Self.capabilities(edited) == before + [KitFileEdit.capability(Self.volume)])
        #expect(edited.hasPrefix(Self.listKit.trimmingCharacters(in: .newlines)))
        #expect(edited.contains("\n  - type: com.docker.sandbox/volume@1\n    config:\n      path: \"/home/agent/cache\""))
    }

    @Test func addsTheListWhenThereIsNone() throws {
        let text = "schemaVersion: \"3\"\nkind: mixin\nversion: \"1.0.0\"\nprovides: [app]\n"
        let edited = try KitFileEdit.adding(Self.volume, to: text)
        #expect(try Self.capabilities(edited) == [KitFileEdit.capability(Self.volume)])
    }

    /// Comments and keys after the list stay after it.
    @Test func keepsWhatFollowsTheList() throws {
        let text = Self.listKit + "\n# notes for later\ndescription: after the list\n"
        let edited = try KitFileEdit.adding(Self.volume, to: text)
        #expect(edited.hasSuffix("\n# notes for later\ndescription: after the list\n"))
        #expect(try SbxKitDescriptor.load(from: Data(edited.utf8)).capabilities.count == 2)
    }

    @Test func refusesWhatItCannotEditSafely() {
        let flow = "schemaVersion: \"3\"\nkind: mixin\nversion: \"1.0.0\"\ncapabilities: [{ type: com.docker.sandbox/port@1, config: { port: 3000 } }]\n"
        #expect(throws: KitFileEdit.Problem.self) { try KitFileEdit.adding(Self.volume, to: flow) }
        #expect(throws: KitFileEdit.Problem.self) { try KitFileEdit.adding(Self.volume, to: "kind: [\n") }
    }

    @Test func removesOnlyThatVolume() throws {
        let two = try KitFileEdit.adding(Self.volume, to: Self.listKit)
        #expect(try KitFileEdit.removing(volumeAt: "/home/agent/cache", from: two) == Self.listKit)
        // the last one: back to an empty list
        let one = try KitFileEdit.adding(Self.volume, to: Self.emptyKit)
        let emptied = try KitFileEdit.removing(volumeAt: "/home/agent/cache", from: one)
        #expect(try Self.capabilities(emptied).isEmpty)
        #expect(emptied.contains("\ncapabilities: []\n"))
        #expect(throws: KitFileEdit.Problem.notFound("/home/agent/other")) {
            try KitFileEdit.removing(volumeAt: "/home/agent/other", from: two)
        }
    }

    // MARK: - Validation

    @Test func validatesPathSizeAndMode() throws {
        let volume = try KitFileEdit.validated(path: " /home/agent/.cache ", sizeMiB: "64", mode: "700", taken: [])
        #expect(volume == .init(path: "/home/agent/.cache", size: "67108864", mode: "0700"))
        #expect(try KitFileEdit.validated(path: "/data", sizeMiB: "1", mode: "", taken: []).mode == "")
        #expect(try KitFileEdit.validated(path: "/var/lib/db", sizeMiB: "1024", mode: "0755", taken: []).size == "1073741824")
    }

    @Test(arguments: [
        ("home/agent/x", "64", ""), ("/home/agent", "64", ""), ("/etc/x", "64", ""), ("/", "64", ""),
        ("/home/agent/../x", "64", ""), ("/home/agent/x/", "64", ""), ("/home/agent/a b", "64", ""), ("/home/agent/\"x", "64", ""),
        ("/home/agent/x", "0", ""), ("/home/agent/x", "64Mi", ""), ("/home/agent/x", "2000000", ""),
        ("/home/agent/x", "64", "800"), ("/home/agent/x", "64", "rwx"), ("/home/agent/x", "64", "07777"),
    ])
    func refusesWhatSbxOrTheSandboxShouldNotGet(path: String, size: String, mode: String) {
        #expect(throws: KitFileEdit.Problem.self) { try KitFileEdit.validated(path: path, sizeMiB: size, mode: mode, taken: []) }
    }

    /// Not the same as, inside, or around another volume or a mounted folder.
    @Test func refusesOverlaps() {
        for path in ["/home/agent/cache", "/home/agent/cache/npm", "/home/agent"] {
            #expect(throws: KitFileEdit.Problem.self) {
                try KitFileEdit.validated(path: path == "/home/agent" ? "/home/agent/x" : path, sizeMiB: "64", mode: "",
                                          taken: path == "/home/agent" ? ["/home/agent/x/y"] : ["/home/agent/cache"])
            }
        }
        #expect((try? KitFileEdit.validated(path: "/home/agent/cache2", sizeMiB: "64", mode: "", taken: ["/home/agent/cache"])) != nil)
    }

    // MARK: - Recreate removes what the kit dropped

    @Test func recreateRemovesVolumesNotInTheKitBetweenRmAndCreate() async throws {
        let setup = try KitVolumesTests.setup()
        defer { setup.cleanup() }
        let listed = #"""
        [{"in_use":true,"mode":"","mounted":true,"name":"sandbox-volume-data","path":"/home/agent/data","sandbox_name":"paddock-app","size":"134217728"},
         {"in_use":true,"mode":"","mounted":true,"name":"sandbox-volume-old","path":"/home/agent/old","sandbox_name":"paddock-app","size":""}]
        """#
        setup.runner.respond(to: ["volume", "ls", "--sandbox", "paddock-app", "--json"], with: Data(listed.utf8))
        // after sbx rm, sbx lists them as not in use
        setup.runner.respond(to: ["volume", "ls", "--json"], with: Data(listed.replacingOccurrences(of: "\"in_use\":true", with: "\"in_use\":false").utf8))
        #expect(try await setup.service.undeclaredVolumes(setup.project, app: setup.app).map(\.name) == ["sandbox-volume-old"])

        try await setup.service.apply(.recreate, for: setup.project, app: setup.app, models: setup.models, removingUndeclaredVolumes: true)
        let calls = setup.runner.calls
        let rm = try #require(calls.firstIndex { $0.first == "rm" })
        let volumeRm = try #require(calls.firstIndex { $0.starts(with: ["volume", "rm"]) })
        let create = try #require(calls.firstIndex { $0.starts(with: ["env", "create"]) })
        #expect(rm < volumeRm && volumeRm < create)
        #expect(calls[volumeRm] == ["volume", "rm", "--force", "--json", "sandbox-volume-old"])
    }

    @Test func aPlainRecreateKeepsThem() async throws {
        let setup = try KitVolumesTests.setup()
        defer { setup.cleanup() }
        KitVolumesTests.keep(setup, size: "134217728")
        try await setup.service.apply(.recreate, for: setup.project, app: setup.app, models: setup.models)
        #expect(!setup.runner.calls.contains { $0.starts(with: ["volume", "rm"]) })
    }

    @Test func theKitFileIsTheOnePaddockWrote() throws {
        let setup = try KitVolumesTests.setup()
        defer { setup.cleanup() }
        let environment = try #require(setup.environment)
        #expect(KitFileEdit.kitFile(environment, project: "paddock-app")
            == "\(environment.folder)/\(SandboxFiles.kitPath(for: "paddock-app"))/\(SandboxFiles.kitName(for: "paddock-app")).yaml")
    }
}
