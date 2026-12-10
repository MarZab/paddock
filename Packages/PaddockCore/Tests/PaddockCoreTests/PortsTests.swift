import Foundation
import Testing
@testable import PaddockCore

/// The Ports panel's rules (backlog doc UI, Ports; CLAUDE.md: Docker API and llmman ports never).
@Suite("Ports")
struct PortsTests {
    let app: AppConfig

    init() throws {
        app = try AppConfig.load(from: Fixture.data("config", "paddock-full.yaml")).config  // publishRange 18000-18999
    }

    func port(_ host: Int, _ sandbox: Int) -> SbxPort { SbxPort(hostIP: "127.0.0.1", hostPort: host, sandboxPort: sandbox) }

    @Test func picksTheSameNumberWhenFreeElseTheLowestFree() throws {
        // What sbx publishes is the only record: another sandbox holds 18000.
        let published = ["paddock-other": [port(18000, 3000)]]
        #expect(try Ports.mapping(for: 18500, sandbox: "paddock-app", published: published, app: app) == .init(sandboxPort: 18500, hostPort: 18500))
        #expect(try Ports.mapping(for: 3000, sandbox: "paddock-app", published: published, app: app) == .init(sandboxPort: 3000, hostPort: 18001))
    }

    @Test func aSandboxPortIsPublishedOnce() throws {
        #expect(throws: PortsError.sandboxPortPublished(3000)) {
            try Ports.mapping(for: 3000, sandbox: "paddock-app", published: ["paddock-app": [port(18000, 3000)]], app: app)
        }
    }

    @Test func publishesOnAChosenHostPort() throws {
        let published = ["paddock-other": [port(18010, 1)], "paddock-app": [port(18020, 4000)]]
        func mapping(_ sandbox: Int, _ host: Int) throws(PortsError) -> Project.PortMapping {
            try Ports.mapping(for: sandbox, hostPort: host, sandbox: "paddock-app", published: published, app: app)
        }
        #expect(try mapping(3000, 18500) == .init(sandboxPort: 3000, hostPort: 18500))
        #expect(try mapping(3000, 8123) == .init(sandboxPort: 3000, hostPort: 8123))  // outside publishRange
        #expect(throws: PortsError.hostPortTaken(18010, by: "paddock-other")) { try mapping(3000, 18010) }
        #expect(throws: PortsError.hostPortTaken(18020, by: "paddock-app")) { try mapping(3000, 18020) }
        #expect(throws: PortsError.sandboxPortPublished(4000)) { try mapping(4000, 18500) }
        #expect(throws: PortsError.invalidPort(70000)) { try mapping(3000, 70000) }
    }

    @Test func checksTypedMappings() throws {
        let published = ["paddock-other": [port(18010, 1)]]
        func check(_ host: Int, _ sandbox: Int = 3000) throws(PortsError) {
            try Ports.check(.init(sandboxPort: sandbox, hostPort: host), sandbox: "paddock-app", published: published, app: app)
        }
        try check(8080)  // outside publishRange
        #expect(throws: PortsError.hostPortTaken(18010, by: "paddock-other")) { try check(18010) }
        #expect(throws: PortsError.invalidPort(0)) { try check(18020, 0) }
        try check(18020)
    }

    @Test(arguments: [(17434, PortsError.reserved(17434)), (17480, .reserved(17480)), (17579, .reserved(17579)),
                      (2375, .dockerAPI(2375)), (2376, .dockerAPI(2376))])
    func aChosenHostPortIsNeverPaddocksOrDockers(port: Int, error: PortsError) {
        #expect(throws: error) {
            try Ports.mapping(for: 3000, hostPort: port, sandbox: "paddock-app", published: [:], app: app)
        }
    }

    @Test(arguments: [17434, 17480, 17579, 0, 70000])
    func reservedHostServices(port: Int) {
        #expect(throws: PortsError.self) { try Ports.checkHostService(port, app: app) }
    }

    @Test func hostServicesAreAllowedOtherwise() throws {
        try Ports.checkHostService(5432, app: app)
        try Ports.checkHostService(2375, app: app)  // the Docker API is the operator's call, not a Paddock service
    }

    func snapshot(ports: [SbxPort], rules: String = "") throws -> SandboxSnapshot {
        let sandbox = try JSONCoding.decode(SbxSandbox.self, from: Data(#"{"name":"paddock-app","id":"1","agent":"claude","status":"running","workspaces":["/a"],"created_at":"2026-10-24T10:00:00Z"}"#.utf8))
        let list = try JSONCoding.decode(SbxPolicyList.self, from: Data(#"{"rules":[\#(rules)]}"#.utf8))
        return SandboxSnapshot(sandbox: sandbox, ports: ports, rules: list.rules)
    }

    @Test func hostServicesAreTheSandboxsOwnLoopbackAllows() throws {
        let allow = #"{"id":"a","name":"a","policy_id":"p","scope":"sandbox:paddock-app","applies_to":"sandbox:paddock-app","resource_type":"network","decision":"allow","resources":["localhost:5432"],"origin":"scoped","layer":"local","status":"active","editable":true,"provenance":{"created_via":"added"},"actions":[]}"#
        let sandbox = try snapshot(ports: [port(18000, 3000)], rules: allow)
        #expect(Ports.hostServices(sandbox, app: app) == [5432])
    }

    @Test func specAndURLAreLoopback() {
        let mapping = Project.PortMapping(sandboxPort: 3000, hostPort: 18001)
        #expect(Ports.spec(mapping) == "127.0.0.1:18001:3000")
        #expect(Ports.url(mapping) == "http://localhost:18001")
    }

    @Test func updateReplacesAndStillChecks() throws {
        var list = try ProjectList(validating: [Project(name: "paddock-a", folder: "/a"), Project(name: "paddock-b", folder: "/b", gatewayPort: 17480)])
        var a = try #require(list.project(named: "paddock-a"))
        a.cloneMode = true
        try list.update(a)
        #expect(list.project(named: "paddock-a")?.cloneMode == true)
        a.gatewayPort = 17480
        #expect(throws: ProjectStoreError.duplicateGatewayPort(17480)) { try list.update(a) }
        #expect(list.project(named: "paddock-a")?.gatewayPort == nil)  // unchanged after a failed update
    }
}

@Suite("ProjectRunner ports")
struct ProjectRunnerPortsTests {
    let sbxURL = URL(fileURLWithPath: "/opt/homebrew/bin/sbx")
    let project = Project(name: "paddock-app", folder: "/a")

    func rules(_ json: String) -> Data { Data(#"{"rules":[\#(json)]}"#.utf8) }

    func rule(id: String, decision: String, resources: [String], scope: String = "sandbox:paddock-app", editable: Bool = true) -> String {
        let list = resources.map { "\"\($0)\"" }.joined(separator: ",")
        return #"{"id":"\#(id)","name":"\#(id)","policy_id":"p","scope":"\#(scope)","applies_to":"\#(scope)","resource_type":"network","decision":"\#(decision)","resources":[\#(list)],"origin":"scoped","layer":"local","status":"active","editable":\#(editable),"provenance":{"created_via":"added"},"actions":["net:connect:tcp"]}"#
    }

    func runner(_ policyJSON: String) -> (FakeRunner, ProjectRunner) {
        let fake = FakeRunner()
        fake.succeedByDefault = true
        fake.respond(to: ["policy", "ls", "paddock-app", "--json"], with: rules(policyJSON))
        return (fake, ProjectRunner(sbx: SbxService(runner: fake, sbx: sbxURL), paths: PaddockPaths(configDirectory: "/tmp/paddock")))
    }

    @Test func publishAndUnpublishOnLoopback() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["ports", "paddock-app", "--json"], with: Data("[]".utf8))
        try await runner.publish(.init(sandboxPort: 3000, hostPort: 18001), for: project)
        try await runner.unpublish(hostIP: "127.0.0.1", hostPort: 18001, sandboxPort: 3000, for: project)
        // an sbx whose version is not known (before 0.54 too) is asked the old way
        #expect(fake.calls.filter { $0 != ["version", "--json"] } == [["ports", "paddock-app", "--json"],
                                                                     ["ports", "paddock-app", "--publish", "127.0.0.1:18001:3000"],
                                                                     ["ports", "paddock-app", "--unpublish", "127.0.0.1:18001:3000"]])
    }

    // MARK: - sbx port (sbx 0.54 and later, PAD-163)

    static func version(_ text: String) -> Data {
        Data(#"{"client":{"version":"\#(text)","revision":"x"},"server":{"state":"running","version":"\#(text)","revision":"x","api_version":"0.58.0"}}"#.utf8)
    }

    @Test func sbxWithThePortCommandIsAskedThatWayAndItsVersionOnce() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["version", "--json"], with: Self.version("v0.55.0"))
        fake.respond(to: ["port", "ls", "paddock-app", "--json"], with: Data("[]".utf8))
        try await runner.publish(.init(sandboxPort: 3000, hostPort: 18001), for: project)
        try await runner.unpublish(hostIP: "127.0.0.1", hostPort: 18001, sandboxPort: 3000, for: project)
        try await runner.unpublish(hostIP: "", hostPort: 18473, sandboxPort: 8003, for: project)
        try await runner.unpublish(hostIP: "127.0.0.1", hostPort: nil, sandboxPort: 8004, for: project)
        #expect(fake.calls == [["version", "--json"],
                               ["port", "ls", "paddock-app", "--json"],
                               ["port", "publish", "paddock-app", "127.0.0.1:18001:3000"],
                               ["port", "unpublish", "paddock-app", "127.0.0.1:18001:3000"],
                               ["port", "unpublish", "paddock-app", "18473:8003"],
                               ["port", "unpublish", "paddock-app", "8004"]])
    }

    @Test func anOlderSbxKeepsTheOldCommand() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["version", "--json"], with: Self.version("v0.53.0"))
        fake.respond(to: ["ports", "paddock-app", "--json"], with: Data("[]".utf8))
        try await runner.publish(.init(sandboxPort: 3000, hostPort: 18001), for: project)
        #expect(fake.calls.suffix(2) == [["ports", "paddock-app", "--json"], ["ports", "paddock-app", "--publish", "127.0.0.1:18001:3000"]])
    }

    @Test func aStoppedSandboxKeepsItsPortsInactive() async throws {
        let running = try Fixture.decode(SbxPortList.self, "sbx", "port-ls.json")
        #expect(running.kept.isEmpty && running.active.count == 5)
        #expect(running.active.contains(SbxPort(hostIP: "::1", hostPort: 18473, sandboxPort: 8003, protocol: "tcp")))
        // sbx leaves out what it chooses at the next start: an ephemeral host port, the address of a both-loopbacks port
        let stopped = try Fixture.decode(SbxPortList.self, "sbx", "port-ls-inactive.json")
        #expect(stopped.active.isEmpty)
        #expect(stopped.kept == [SbxKeptPort(hostIP: "127.0.0.1", hostPort: nil, sandboxPort: 8004, protocol: "tcp4"),
                                 SbxKeptPort(hostIP: "127.0.0.1", hostPort: 18471, sandboxPort: 8001, protocol: "tcp4"),
                                 SbxKeptPort(hostIP: "127.0.0.1", hostPort: 18472, sandboxPort: 8002, protocol: "tcp4"),
                                 SbxKeptPort(hostIP: nil, hostPort: 18473, sandboxPort: 8003, protocol: "tcp")])
    }

    @Test func aSnapshotOfAStoppedSandboxHasItsKeptPortsAndTheTableShowsThemInactive() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["version", "--json"], with: Self.version("v0.55.0"))
        fake.respond(to: ["port", "ls", "paddock-app", "--json"], with: try Fixture.data("sbx", "port-ls-inactive.json"))
        let sandbox = SbxSandbox(name: "paddock-app", id: "1", agent: "claude", status: "stopped", lastUsedAt: nil, workspaces: ["/a"], createdAt: nil)
        let snapshot = try await runner.snapshot(of: sandbox)
        #expect(snapshot.ports.isEmpty && snapshot.keptPorts.count == 4)
        // the ones with a host port hold it for the next start
        #expect(snapshot.heldPorts.map(\.hostPort) == [18471, 18472, 18473])
        let rows = PortsTable.rows(projects: [project], snapshots: ["paddock-app": snapshot], sandboxes: ["paddock-app"], globalRules: [], app: AppConfig())
            .filter { $0.kind == .published }
        #expect(rows.count == 4 && rows.allSatisfy { $0.state == .inactive && $0.url == nil })
        #expect(rows.map(\.hostIP) == ["127.0.0.1", "127.0.0.1", "127.0.0.1", ""])
        #expect(Set(rows.map(\.id)).count == 4)
        #expect(rows.map { Ports.unpublishSpec(hostIP: $0.hostIP, hostPort: $0.hostPort, sandboxPort: $0.sandboxPort ?? 0) }
                == ["8004", "127.0.0.1:18471:8001", "127.0.0.1:18472:8002", "18473:8003"])
    }

    @Test func aHostPortAStoppedSandboxKeepsNamesIt() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["version", "--json"], with: Self.version("v0.55.0"))
        fake.respond(to: ["port", "ls", "paddock-app", "--json"], with: Data("[]".utf8))
        fake.respond(to: ["port", "publish", "paddock-app", "127.0.0.1:18473:3000"], with: Data(), exitCode: 1,
                     stderr: "error: request[0]: port 127.0.0.1:18473/tcp4 is already published to sandbox port 8003")
        fake.respond(to: ["ls", "--json"], with: try Fixture.data("sbx", "ls.json"))
        for name in ["project-a", "project-c", "project-d", "project-e"] {
            fake.respond(to: ["port", "ls", name, "--json"], with: Data("[]".utf8))
        }
        fake.respond(to: ["port", "ls", "project-b", "--json"], with: try Fixture.data("sbx", "port-ls-inactive.json"))
        await #expect(throws: PortsError.hostPortTaken(18473, by: "project-b")) {
            try await runner.publish(.init(sandboxPort: 3000, hostPort: 18473), for: project)
        }
    }

    // MARK: - sbx policy check (PAD-167)

    @Test func aPolicyCheckSaysWhichRuleAllowsAHostOrWhyItIsDenied() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["policy", "check", "network", "--json", "api.anthropic.com"], with: try Fixture.data("sbx", "policy-check-allowed.json"))
        let allowed = try await runner.checkNetwork(" api.anthropic.com ", sandbox: nil)
        #expect(allowed.allowed && allowed.rule == "default-ai-services" && allowed.target == "api.anthropic.com:443")
        #expect(allowed.context == "global" && allowed.sandbox == nil && allowed.reason == nil)
        // a denied check exits 1 with its report on stdout
        fake.respond(to: ["policy", "check", "network", "--sandbox", "project-c", "--json", "example.com:443"],
                     with: try Fixture.data("sbx", "policy-check-sandbox-denied.json"), exitCode: 1)
        let denied = try await runner.checkNetwork("example.com:443", sandbox: "project-c")
        #expect(!denied.allowed && denied.rule == nil && denied.denyKind == "implicit")
        #expect(denied.reason == "No matching allow rule (default deny)" && denied.sandbox == "project-c")
    }

    @Test func aPolicyCheckThatFailsWithoutAReportIsAnError() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["policy", "check", "network", "--json", "example.com"], with: Data(), exitCode: 1, stderr: "error: daemon not running")
        await #expect(throws: SbxError.self) { try await runner.checkNetwork("example.com", sandbox: nil) }
    }

    @Test(arguments: [("", PolicyCheckTarget.Problem.empty), ("  ", .empty), ("a b.example", .notOneWord), ("--sandbox", .looksLikeAFlag),
                      ("-h", .looksLikeAFlag), ("a\u{0}b", .notOneWord), (String(repeating: "a", count: 2049), .tooLong)])
    func aTargetThatIsNotOneHostNeverReachesSbx(text: String, problem: PolicyCheckTarget.Problem) async throws {
        let (fake, runner) = runner("")
        await #expect(throws: problem) { try await runner.checkNetwork(text, sandbox: nil) }
        #expect(fake.calls.isEmpty)
    }

    @Test func removingASandboxSbxNoLongerHasIsDone() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["rm", "--force", "--json", "paddock-app"], with: Data(), exitCode: 1,
                     stderr: "error: sandbox 'paddock-app' not found\n  try: sbx ls")
        try await runner.remove(project)
        fake.respond(to: ["rm", "--force", "--json", "paddock-app"], with: Data(), exitCode: 1, stderr: "error: daemon not running")
        await #expect(throws: SbxError.self) { try await runner.remove(project) }
    }

    @Test func publishingWhatSbxAlreadyPublishesIsDone() async throws {
        // Otherwise sbx answers 409 Conflict: port 127.0.0.1:18000/tcp4 is already published
        let (fake, runner) = runner("")
        fake.respond(to: ["ports", "paddock-app", "--json"], with: try Fixture.data("sbx", "ports.json"))  // 127.0.0.1:18000 -> 8000
        try await runner.publish(.init(sandboxPort: 8000, hostPort: 18000), for: project)
        #expect(fake.calls.filter { $0 != ["version", "--json"] } == [["ports", "paddock-app", "--json"]])
    }

    @Test func aHostPortAnotherSandboxPublishesNamesIt() async throws {
        let (fake, runner) = runner("")
        fake.respond(to: ["ports", "paddock-app", "--json"], with: Data("[]".utf8))
        fake.respond(to: ["ports", "paddock-app", "--publish", "127.0.0.1:18000:3000"], with: Data(), exitCode: 1,
                     stderr: "error: publish ports: request failed: 409 Conflict")
        fake.respond(to: ["ls", "--json"], with: try Fixture.data("sbx", "ls.json"))
        for name in ["project-a", "project-c", "project-d", "project-e"] {
            fake.respond(to: ["ports", name, "--json"], with: Data("[]".utf8))
        }
        fake.respond(to: ["ports", "project-b", "--json"], with: try Fixture.data("sbx", "ports.json"))  // holds 18000
        await #expect(throws: PortsError.hostPortTaken(18000, by: "project-b")) {
            try await runner.publish(.init(sandboxPort: 3000, hostPort: 18000), for: project)
        }
    }

    @Test func allowingAHostServiceRemovesOnlyItsOwnDenies() async throws {
        let json = [
            rule(id: "d1", decision: "deny", resources: ["localhost:5432"]),
            rule(id: "d2", decision: "deny", resources: ["localhost:5432", "github.com:443"]),  // would remove more
            rule(id: "d3", decision: "deny", resources: ["localhost:5432"], scope: "global"),
            rule(id: "d4", decision: "deny", resources: ["localhost:6379"]),
        ].joined(separator: ",")
        let (fake, runner) = runner(json)
        try await runner.allowHostService(5432, for: project)
        #expect(fake.calls.filter { $0.starts(with: ["policy", "rm"]) } == [["policy", "rm", "network", "--id", "d1", "--sandbox", "paddock-app", "--force"]])
        #expect(fake.calls.last == ["policy", "allow", "network", "--sandbox", "paddock-app", "localhost:5432"])
    }

    @Test func removingAHostServiceDeniesItAgain() async throws {
        let (fake, runner) = runner(rule(id: "a1", decision: "allow", resources: ["localhost:5432"]))
        try await runner.removeHostService(5432, for: project)
        #expect(fake.calls.contains(["policy", "rm", "network", "--id", "a1", "--sandbox", "paddock-app", "--force"]))
        #expect(fake.calls.last == ["policy", "deny", "network", "--sandbox", "paddock-app", "localhost:5432,host.docker.internal:5432"])
    }

    @Test func createPublishesApprovedPortsOnLoopback() throws {
        let launch = AgentLaunchPlanner(paths: PaddockPaths(configDirectory: "/tmp/paddock"))
            .create(name: "paddock-app", agent: .claudeCode, folder: "/a",
                    policy: SandboxPolicyPlan(denies: [], allows: [], httpAllows: []),
                    gateway: nil, publish: [.init(sandboxPort: 3000, hostPort: 18001)])
        let index = try #require(launch.arguments.firstIndex(of: "-p"))
        #expect(launch.arguments[index + 1] == "127.0.0.1:18001:3000")
    }
}
