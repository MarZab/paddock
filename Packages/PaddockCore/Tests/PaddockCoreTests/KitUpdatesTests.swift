import Foundation
import Testing
@testable import PaddockCore

/// Answers Docker Hub tag listings from `Fixtures/dockerhub`, and counts the reads.
actor HubFixtureTransport: DockerHubTransport {
    var files: [String: String] = ["sbx/playwright": "sbx-playwright-tags.json"]
    var status = 200
    private(set) var paths: [String] = []

    func failing(_ status: Int) { self.status = status }

    func get(_ path: String) async throws -> (status: Int, body: Data) {
        paths.append(path)
        guard status == 200 else { return (status, Data()) }
        let repository = path.dropFirst("/v2/repositories/".count).split(separator: "/").prefix(2).joined(separator: "/")
        guard let name = files[repository] else { return (404, Data()) }
        return (200, try Fixture.data("dockerhub", name))
    }
}

@Suite("Kit updates")
struct KitUpdatesTests {
    static let pinned1611 = "docker.io/sbx/playwright:1.61.1@sha256:d60c965e2ee124128e611f9ea95ea36e240c1db8dd3017f890622c5091492287"
    static let latest = "sha256:bcaa75e09459c691593e91621a3a81e8c98e90b7b3c36b86d33f2282f303ac3e"

    func tags() throws -> DockerHubTags { try Fixture.decode(DockerHubTags.self, "dockerhub", "sbx-playwright-tags.json") }

    @Test func readsTheTagListing() throws {
        let tags = try tags()
        #expect(tags.count == 4 && tags.next == nil)
        #expect(tags.results.map(\.name) == ["latest", "1.65.2-0", "1.65.1-0", "1.61.1"])
        #expect(tags.results.first?.digest == Self.latest)
        #expect(tags.results.first?.tagStatus == "active")
        #expect(tags.results.first?.lastUpdated != nil)
    }

    @Test func onlyDockerHubReferencesPinnedByDigestAreChecked() throws {
        let pinned = try #require(PinnedKit(reference: Self.pinned1611))
        #expect(pinned.repository == "sbx/playwright" && pinned.tag == "1.61.1")
        #expect(pinned.reference == Self.pinned1611)
        #expect(PinnedKit(reference: "docker.io/sbx/playwright@" + Self.latest)?.tag == nil)
        for reference in ["docker.io/sbx/gh", "docker.io/sbx/playwright:1.61.1", "ghcr.io/acme/kit@" + Self.latest,
                          "/Users/op/kits/mine", "git+https://github.com/acme/kit", "docker.io/a/b/c@" + Self.latest,
                          "docker.io/sbx/Playwright@" + Self.latest, "docker.io/sbx/playwright@sha256:abc",
                          "docker.io/sbx/../x@" + Self.latest, "docker.io/sbx/playwright:-x@" + Self.latest] {
            #expect(PinnedKit(reference: reference) == nil, "\(reference)")
        }
    }

    @Test func aKitsVersionIsItsPin() {
        #expect(Kit(source: .reference(Self.pinned1611)).version == "1.61.1")
        #expect(AppConfig.defaultKits["playwright"]?.version == "1.65.2-0")
        #expect(Kit(source: .reference("docker.io/sbx/playwright@" + Self.latest)).version == "bcaa75e09459")
        #expect(Kit(source: .reference("docker.io/sbx/gh")).version == nil)
        #expect(Kit(source: .builtin(.status)).version == nil)
    }

    @Test func theCardShowsTheSandboxsVersionAndWhatARecreateBrings() {
        var app = AppConfig()
        app.kits = ["playwright": Kit(source: .reference("docker.io/sbx/playwright:1.65.2-0@" + Self.latest)),
                    "gh": Kit(source: .reference("docker.io/sbx/gh")),
                    "status": Kit(source: .builtin(.status))]
        var project = Project(name: "p", folder: "/Users/op/p", kits: ["gh", "playwright", "status"])
        func summaries(_ latest: [String: KitUpdate] = [:]) -> [String?] { project.kitVersions(app).map { $0.summary(latest: latest[$0.kit]) } }
        // no recorded create: what paddock.yaml pins (an unpinned image asks for latest)
        #expect(summaries() == ["latest", "1.65.2-0", nil])
        #expect(project.kitVersions(app).map(\.isBuiltin) == [false, false, true])
        // built with the older pin
        project.sandboxKits = [Self.pinned1611, "docker.io/sbx/gh", "/Users/op/.config/paddock/kits/paddock-status#abc"]
        #expect(summaries() == ["latest", "1.61.1, asks for 1.65.2-0", nil])
        // and Docker Hub has a newer one still
        let newer = KitUpdate(kit: "playwright", current: "1.65.2-0", version: "1.66.0", reference: "docker.io/sbx/playwright:1.66.0@" + Self.latest)
        #expect(summaries(["playwright": newer]) == ["latest", "1.61.1, asks for 1.65.2-0, latest is 1.66.0", nil])
        // built with what it asks for
        project.sandboxKits = ["docker.io/sbx/playwright:1.65.2-0@" + Self.latest]
        #expect(summaries()[1] == "1.65.2-0")
        let playwright = project.kitVersions(app)[1]
        #expect(playwright.title == "docker.io/sbx/playwright" && project.kitVersions(app)[2].title == "status")
        #expect(playwright.columns(latest: newer).version == "1.65.2-0" && playwright.columns(latest: newer).asks == nil)
        #expect(playwright.columns(latest: newer).latest == "latest is 1.66.0")
        #expect(summaries(["playwright": newer])[1] == "1.65.2-0, latest is 1.66.0")
        let rebuilt = KitUpdate(kit: "playwright", current: "1.65.2-0", version: "1.65.2-0", reference: "x")
        #expect(summaries(["playwright": rebuilt])[1] == "1.65.2-0, latest is 1.65.2-0 (rebuilt)")
        #expect(KitVersion.repository(of: Self.pinned1611) == "docker.io/sbx/playwright")
        #expect(KitVersion.repository(of: "localhost:5000/kits/x:1@sha256:0") == "localhost:5000/kits/x")
    }

    @Test(arguments: [
        (KitUpdatesTests.pinned1611, "1.61.1"),
        ("docker.io/sbx/playwright@" + KitUpdatesTests.latest, "bcaa75e09459"),
        ("docker.io/sbx/mise", "latest"),
        ("docker.io/sbx/mise:2026.5.2", "2026.5.2"),
        ("localhost:5000/kits/x", "latest"),
        ("localhost:5000/kits/x:1.2", "1.2"),
        ("ghcr.io/acme/kit@sha256:0123456789abcdef", "0123456789ab"),
    ])
    func aReferenceNamesItsVersion(reference: String, version: String) {
        #expect(KitVersion.version(of: reference) == version)
    }

    @Test func dockerHubImagesAreTheSameWithOrWithoutTheirRegistry() throws {
        #expect(KitVersion.repository(of: "sbx/playwright:1.65.2-0") == "docker.io/sbx/playwright")
        #expect(KitVersion.repository(of: "docker.io/sbx/playwright") == "docker.io/sbx/playwright")
        #expect(KitVersion.repository(of: "ghcr.io/acme/kit:1") == "ghcr.io/acme/kit")
        #expect(KitVersion.repository(of: "localhost:5000/kits/x:1") == "localhost:5000/kits/x")
        #expect(KitVersion.repository(of: "./tools/sandbox/app") == "./tools/sandbox/app")
        #expect(try #require(PinnedKit(reference: "sbx/playwright:1.61.1@sha256:" + String(repeating: "a", count: 64))).repository == "sbx/playwright")
    }

    @Test func folderAndGitKitsHaveNoReferenceVersion() {
        for source in ["/Users/op/kits/mine", "./tools/sandbox/app", "git+https://github.com/acme/kit#dir=x", ""] {
            #expect(KitVersion.version(of: source) == nil, "\(source)")
        }
        #expect(KitVersion.shortName(of: "./tools/sandbox/paddock") == "paddock")
        #expect(KitVersion.shortName(of: Self.pinned1611) == "playwright")
        #expect(KitVersion.shortName(of: "docker.io/sbx/mise") == "mise")
    }

    @Test func theProjectsOwnKitsShowTheirVersionsToo() {
        var descriptor = SbxKitDescriptor(kind: .mixin)
        descriptor.version = "0.3.0"
        let kits = [ProjectEnvironment.Kit(source: "./tools/sandbox/app", origin: .local("/Users/op/p/tools/sandbox/app"), descriptor: descriptor),
                    ProjectEnvironment.Kit(source: "docker.io/sbx/mise", origin: .catalog, descriptor: nil),
                    ProjectEnvironment.Kit(source: "docker.io/sbx/vale:3.1", origin: .catalog, descriptor: nil)]
        var project = Project(name: "p", folder: "/Users/op/p")
        // before a recorded create: what the file asks for
        #expect(project.environmentKitVersions(kits).map { $0.summary() } == ["0.3.0", "latest", "3.1"])
        // built with an older local kit and an older vale (matched by image, not exact source)
        project.sandboxEnvironmentKits = ["./tools/sandbox/app": "0.2.0", "docker.io/sbx/mise": "latest", "docker.io/sbx/vale:3.0": "3.0"]
        #expect(project.environmentKitVersions(kits).map { $0.summary() } == ["0.2.0, asks for 0.3.0", "latest", "3.0, asks for 3.1"])
        // upgraded in the file since the create: still built with the old one
        let upgraded = [ProjectEnvironment.Kit(source: "docker.io/sbx/vale:3.2@" + Self.latest, origin: .catalog, descriptor: nil)]
        #expect(project.environmentKitVersions(upgraded)[0].summary() == "3.0, asks for 3.2")
        #expect(project.environmentKitVersions(kits).map(\.title) == ["./tools/sandbox/app", "docker.io/sbx/mise", "docker.io/sbx/vale"])
        #expect(project.environmentKitVersions(kits)[0].columns().asks == "asks for 0.3.0")
        let update = KitUpdate(kit: "docker.io/sbx/vale:3.1", current: "3.1", version: "3.2", reference: "x")
        #expect(project.environmentKitVersions(kits)[2].summary(latest: update) == "3.0, asks for 3.1, latest is 3.2")
    }

    @Test func aStalePinGetsTheVersionTagOfLatest() throws {
        let pinned = try #require(PinnedKit(reference: Self.pinned1611))
        let update = try #require(KitUpdate.find(kit: "playwright", pinned: pinned, tags: try tags()))
        #expect(update.current == "1.61.1" && update.version == "1.65.2-0" && !update.isRebuild)
        #expect(update.reference == "docker.io/sbx/playwright:1.65.2-0@" + Self.latest)
        #expect(update.yaml == "kits:\n  playwright:\n    source: \"docker.io/sbx/playwright:1.65.2-0@\(Self.latest)\"\n")
    }

    @Test func aPinOnLatestHasNoUpdate() throws {
        let pinned = try #require(PinnedKit(reference: "docker.io/sbx/playwright:1.65.2-0@" + Self.latest))
        #expect(KitUpdate.find(kit: "playwright", pinned: pinned, tags: try tags()) == nil)
    }

    @Test func aMovedTagIsARebuild() throws {
        let tags = DockerHubTags(count: 2, next: nil, results: [
            .init(name: "latest", digest: Self.latest, tagStatus: "active", lastUpdated: Date(timeIntervalSince1970: 2)),
            .init(name: "1.61.1", digest: Self.latest, tagStatus: "active", lastUpdated: Date(timeIntervalSince1970: 2)),
        ])
        let pinned = try #require(PinnedKit(reference: Self.pinned1611))
        let update = try #require(KitUpdate.find(kit: "playwright", pinned: pinned, tags: tags))
        #expect(update.isRebuild && update.version == "1.61.1")
    }

    @Test func whatTheListingSaysIsCheckedBeforeItIsUsed() throws {
        let pinned = try #require(PinnedKit(reference: Self.pinned1611))
        // a tag that could break out of the yaml string is skipped: latest itself is named
        let odd = DockerHubTags(count: 2, next: nil, results: [
            .init(name: "latest", digest: Self.latest, tagStatus: "active", lastUpdated: nil),
            .init(name: "1\"\n  evil: x", digest: Self.latest, tagStatus: "active", lastUpdated: nil),
        ])
        #expect(KitUpdate.find(kit: "playwright", pinned: pinned, tags: odd)?.version == "latest")
        // no digest, a bad one, or an inactive latest: nothing
        for latest in [DockerHubTags.Tag(name: "latest", digest: nil, tagStatus: "active", lastUpdated: nil),
                       .init(name: "latest", digest: "sha256:x\"", tagStatus: "active", lastUpdated: nil),
                       .init(name: "latest", digest: Self.latest, tagStatus: "inactive", lastUpdated: nil)] {
            #expect(KitUpdate.find(kit: "playwright", pinned: pinned, tags: DockerHubTags(count: 1, next: nil, results: [latest])) == nil)
        }
    }

    @Test func theCheckReadsEachRepositoryOnceADayAndKeepsFailuresQuiet() async throws {
        let transport = HubFixtureTransport()
        let check = KitUpdateCheck(transport: transport)
        let kits: [String: Kit] = [
            "playwright": Kit(source: .reference(Self.pinned1611)),
            "other-playwright": Kit(source: .reference("docker.io/sbx/playwright@sha256:" + String(repeating: "0", count: 64))),
            "gh": Kit(source: .reference("docker.io/sbx/gh")),
            "status": Kit(source: .builtin(.status)),
        ]
        #expect(KitUpdateCheck.maxAge == 24 * 60 * 60)
        let now = Date(timeIntervalSince1970: 1_000_000)
        let first = await check.check(kits, now: now)
        #expect(Set(first.updates.keys) == ["playwright", "other-playwright"] && first.problems.isEmpty)
        let paths = await transport.paths
        #expect(paths == ["/v2/repositories/sbx/playwright/tags?page_size=25&ordering=last_updated"])
        // cached
        _ = await check.check(kits, now: now.addingTimeInterval(60 * 60))
        let cachedReads = await transport.paths.count
        #expect(cachedReads == 1)
        // read again once stale; a failure is reported once, then kept for retryAfter
        await transport.failing(503)
        let failed = await check.check(kits, now: now.addingTimeInterval(KitUpdateCheck.maxAge + 1))
        #expect(failed.updates.isEmpty && failed.problems == ["Could not check other-playwright for a newer build: Docker Hub answered 503 for sbx/playwright's tags"])
        let quiet = await check.check(kits, now: now.addingTimeInterval(KitUpdateCheck.maxAge + 60))
        let reads = await transport.paths.count
        #expect(quiet.problems.isEmpty && reads == 2)
    }

    @Test func theRealTransportCallsOnlyTagListings() async throws {
        let transport = HTTPDockerHubTransport()
        await #expect(throws: DockerHubError.pathNotAllowed("/v2/users/login")) { try await transport.get("/v2/users/login") }
        try await transport.shutdown()
    }

    // MARK: - paddock.yaml

    @Test func usingANewerBuildKeepsTheDefaultsNeedsAndLeavesHandEntriesAlone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("paddock-cfg-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/paddock.yaml"
        let pinned = try #require(PinnedKit(reference: Self.pinned1611))
        let update = try #require(KitUpdate.find(kit: "playwright", pinned: pinned, tags: try tags()))
        // no file yet: the template with the kit
        try AppConfigFile.useKit(update, path: path)
        let app = try AppConfig.load(atPath: path).config
        #expect(app.kits["playwright"]?.source == .reference(update.reference))
        #expect(app.kits["playwright"]?.needs == ["node"] && app.kits["playwright"]?.summary == AppConfig.defaultKits["playwright"]?.summary)
        let text = String(decoding: FileManager.default.contents(atPath: path) ?? Data(), as: UTF8.self)
        #expect(text.contains("  # Newer build, chosen in Paddock (was 1.61.1).\n  playwright:\n    source: \"\(update.reference)\"\n"))
        // now paddock.yaml has the entry: Paddock does not change it
        #expect(throws: AppConfigFile.Problem.kitInFile("playwright")) { try AppConfigFile.useKit(update, path: path) }
    }

    @Test func anotherImageInPlaceOfADefaultKitIsAKitOfItsOwn() throws {
        let app = try AppConfig.load(from: Data("version: 1\nkits:\n  playwright:\n    source: git+https://example.com/my-pw-kit\n".utf8)).config
        #expect(app.kits["playwright"] == Kit(source: .reference("git+https://example.com/my-pw-kit")))
    }

    @Test func aSourceInPlaceOfPaddocksOwnKitIsAKitOfItsOwn() throws {
        let app = try AppConfig.load(from: Data("version: 1\nkits:\n  status:\n    source: docker.io/acme/status\n".utf8)).config
        #expect(app.kits["status"] == Kit(source: .reference("docker.io/acme/status")))
    }
}
