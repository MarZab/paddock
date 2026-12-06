import AsyncHTTPClient
import Foundation
import NIOCore

/// A kit on Docker Hub pinned to a digest: `docker.io/NS/NAME:TAG@sha256:...` or without the tag
/// (backlog doc Kits, Newer builds). Only these are checked for a newer build: an unpinned one
/// follows its `latest` already, and nothing else has a public tag listing Paddock reads.
public struct PinnedKit: Sendable, Equatable {
    public let namespace: String
    public let name: String
    public let tag: String?
    public let digest: String

    public var repository: String { "\(namespace)/\(name)" }
    public var reference: String { "docker.io/\(repository)" + (tag.map { ":\($0)" } ?? "") + "@\(digest)" }

    public init?(reference: String) {
        let reference = KitVersion.canonical(reference)
        guard reference.hasPrefix("docker.io/") else { return nil }
        let rest = reference.dropFirst("docker.io/".count)
        let parts = rest.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, Self.isDigest(String(parts[1])) else { return nil }
        let nameAndTag = parts[0].split(separator: ":", omittingEmptySubsequences: false)
        guard nameAndTag.count <= 2 else { return nil }
        let path = nameAndTag[0].split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard path.count == 2, path.allSatisfy(Self.isRepositoryPart) else { return nil }
        let tag = nameAndTag.count == 2 ? String(nameAndTag[1]) : nil
        if let tag, !Self.isTag(tag) { return nil }
        namespace = path[0]
        name = path[1]
        self.tag = tag
        digest = String(parts[1])
    }

    /// `sha256:` and 64 lowercase hex digits.
    static func isDigest(_ text: String) -> Bool {
        guard text.hasPrefix("sha256:") else { return false }
        let hex = text.dropFirst("sha256:".count)
        return hex.count == 64 && hex.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }

    /// A Docker Hub namespace or repository name: lowercase letters, digits, `.`, `_`, `-`,
    /// starting with a letter or digit.
    static func isRepositoryPart(_ text: String) -> Bool {
        guard let first = text.first, text.count <= 255, first.isASCII, first.isLetter || first.isNumber else { return false }
        return text.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "_" || $0 == "-" }
    }

    /// A Docker tag: letters, digits, `_`, `.`, `-`, at most 128, not starting with `.` or `-`.
    static func isTag(_ text: String) -> Bool {
        guard let first = text.first, text.count <= 128, first != ".", first != "-" else { return false }
        return text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "." || $0 == "-") }
    }
}

extension Kit {
    /// The version a Docker Hub kit is pinned to (its tag, or the start of its digest without
    /// one), for the Kits card and the picker; nil for an unpinned kit, another source, or one of
    /// Paddock's own.
    public var version: String? {
        guard case .reference(let reference) = source, let pinned = PinnedKit(reference: reference) else { return nil }
        return pinned.tag ?? String(pinned.digest.dropFirst("sha256:".count).prefix(12))
    }
}

/// A kit on the Info tab's Kits card: the version its sandbox was created with, and the one
/// paddock.yaml pins now (backlog doc Kits, Newer builds). They differ after a pin changed,
/// until the sandbox is recreated.
public struct KitVersion: Sendable, Equatable {
    /// Its paddock.yaml name, or for an `sbxenv.yaml` kit its source.
    public let kit: String
    /// What sbx creates it from: a reference or a folder; empty for one of Paddock's own.
    public var source: String = ""
    /// One of Paddock's own kits: the card lists those together, each other kit on a row of its own.
    public let isBuiltin: Bool
    /// From `Project.sandboxKits`: nil without a recorded create, or for a kit the sandbox lacks
    /// or that is not pinned there.
    public let sandbox: String?
    /// From paddock.yaml.
    public let chosen: String?

    /// The card's columns for the kit: the version the sandbox was built with (what the file asks
    /// for without a recorded create), what the file asks for when that differs, and Docker Hub's
    /// latest (`KitUpdate`) when there is a newer build. Each nil when there is nothing to say.
    public func columns(latest update: KitUpdate? = nil) -> (version: String?, asks: String?, latest: String?) {
        let asks = sandbox.flatMap { sandbox in chosen.flatMap { $0 != sandbox ? "asks for \($0)" : nil } }
        let latest = update.map { $0.isRebuild ? "latest is \($0.version) (rebuilt)" : "latest is \($0.version)" }
        return (sandbox ?? chosen, asks, latest)
    }

    /// The columns on one line (`1.61.1, asks for 1.65.2-0, latest is 1.66.0`); nil when empty.
    public func summary(latest update: KitUpdate? = nil) -> String? {
        let columns = columns(latest: update)
        let parts = [columns.version, columns.asks, columns.latest].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// The row's title: a folder as the file names it, an image without its tag and digest, or the
    /// kit's name for one of Paddock's own.
    public var title: String {
        if source.isEmpty { return kit }
        if source.hasPrefix("/") || source.hasPrefix(".") { return source }
        return Self.repository(of: source)
    }

    /// The version a `--kit` reference names: its tag, or the start of its digest without one, or
    /// `latest` for an image without either. Nil for a local folder or a git source.
    public static func version(of reference: String) -> String? {
        let base = String(reference.split(separator: "#", maxSplits: 1).first ?? "")
        if let pinned = PinnedKit(reference: base) {
            return pinned.tag ?? String(pinned.digest.dropFirst("sha256:".count).prefix(12))
        }
        guard !base.isEmpty, !base.hasPrefix("/"), !base.hasPrefix("."), !base.contains("://") else { return nil }
        let parts = base.split(separator: "@", maxSplits: 1)
        let name = String(parts.first ?? "")
        if let slash = name.lastIndex(of: "/"), let colon = name[slash...].firstIndex(of: ":") {
            return String(name[name.index(after: colon)...])
        }
        if parts.count == 2 { return String(parts[1].split(separator: ":").last?.prefix(12) ?? "") }
        return "latest"
    }

    /// A kit's short name from its source: a folder's last part, an image's repository name.
    public static func shortName(of source: String) -> String {
        if source.hasPrefix("/") || source.hasPrefix(".") { return (source as NSString).lastPathComponent }
        return repository(of: source).split(separator: "/").last.map(String.init) ?? source
    }

    /// A `--kit` reference without its tag and digest: what identifies the kit across versions.
    /// An image on Docker Hub may be named with or without `docker.io/` (sbx takes `sbx/mise`):
    /// both give `docker.io/sbx/mise`, so the same kit is the same however a file names it.
    public static func repository(of reference: String) -> String {
        var base = canonical(String(reference.split(separator: "#", maxSplits: 1).first ?? ""))
        if let at = base.firstIndex(of: "@") { base = String(base[..<at]) }
        if let slash = base.lastIndex(of: "/"), let colon = base[slash...].firstIndex(of: ":") { base = String(base[..<colon]) }
        return base
    }

    /// `reference` with `docker.io/` in front when it names a Docker Hub image without a
    /// registry (`sbx/mise:1` is `docker.io/sbx/mise:1`); anything else as it is.
    public static func canonical(_ reference: String) -> String {
        guard !reference.hasPrefix("/"), !reference.hasPrefix("."), !reference.contains("://") else { return reference }
        let parts = reference.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 2, let first = parts.first else { return reference }
        // A registry is a host: it has a dot or a port, or is localhost.
        if first.contains(".") || first.contains(":") || first == "localhost" { return reference }
        return "docker.io/" + reference
    }
}

extension Project {
    /// The project's chosen kits with their versions, as the sandbox has them and as chosen now.
    public func kitVersions(_ app: AppConfig) -> [KitVersion] {
        chosenKits(app).map { name in
            let kit = app.kit(named: name)
            var sandbox: String?
            if case .reference(let reference)? = kit?.source, let created = sandboxKits {
                let repository = KitVersion.repository(of: reference)
                sandbox = created.first { KitVersion.repository(of: $0) == repository }.flatMap(KitVersion.version(of:))
            }
            var chosen: String?
            if case .reference(let reference)? = kit?.source { chosen = KitVersion.version(of: reference) }
            let isBuiltin = if case .builtin? = kit?.source { true } else { false }
            var source = ""
            if case .reference(let reference)? = kit?.source { source = reference }
            return KitVersion(kit: name, source: source, isBuiltin: isBuiltin, sandbox: sandbox, chosen: chosen)
        }
    }

    /// The kits of the project's `sbxenv.yaml` (`kit` is each one's source) with their versions:
    /// as recorded at create (`sandboxEnvironmentKits`) and as the file asks now.
    public func environmentKitVersions(_ kits: [ProjectEnvironment.Kit]) -> [KitVersion] {
        kits.map { kit in
            // By image, not by exact source: an upgrade changes the source, not what was built.
            let repository = KitVersion.repository(of: kit.source)
            let sandbox = sandboxEnvironmentKits?[kit.source]
                ?? sandboxEnvironmentKits?.first { KitVersion.repository(of: $0.key) == repository }?.value
            return KitVersion(kit: kit.source, source: kit.source, isBuiltin: false, sandbox: sandbox, chosen: kit.version)
        }
    }
}

/// Docker Hub's tag listing (`GET /v2/repositories/NS/NAME/tags`), only what Paddock reads.
/// Fixture: `Fixtures/dockerhub/sbx-playwright-tags.json`.
public struct DockerHubTags: Codable, Sendable, Equatable {
    public struct Tag: Codable, Sendable, Equatable {
        public let name: String
        /// The tag's index digest, what a pinned `--kit` reference names.
        public let digest: String?
        /// `active` or `inactive`.
        public let tagStatus: String?
        public let lastUpdated: Date?
    }

    public let count: Int
    public let next: String?
    public let results: [Tag]
}

/// A newer build of a pinned kit than its pin: what `latest` points at now.
public struct KitUpdate: Sendable, Equatable {
    /// The kit's paddock.yaml name.
    public let kit: String
    /// The pinned tag, or the start of its digest without one.
    public let current: String
    /// The version tag that shares `latest`'s digest (`latest` when none does).
    public let version: String
    /// The pinned reference to use instead.
    public let reference: String

    /// The pinned tag again, built anew (the tag moved to another digest).
    public var isRebuild: Bool { current == version }

    /// What goes into paddock.yaml to use it.
    public var yaml: String { "kits:\n  \(kit):\n    source: \"\(reference)\"\n" }

    /// Nil when the pin is `latest`'s digest, or the listing has no usable `latest`. Everything
    /// taken from the listing is checked before it goes into a reference, since it may end up in
    /// paddock.yaml.
    public static func find(kit: String, pinned: PinnedKit, tags: DockerHubTags) -> KitUpdate? {
        let active = tags.results.filter { ($0.tagStatus ?? "active") == "active" }
        guard let latest = active.first(where: { $0.name == "latest" })?.digest,
              PinnedKit.isDigest(latest), latest != pinned.digest else { return nil }
        let newestFirst = active.sorted { ($0.lastUpdated ?? .distantPast) > ($1.lastUpdated ?? .distantPast) }
        let version = newestFirst.first { $0.name != "latest" && $0.digest == latest && PinnedKit.isTag($0.name) }?.name ?? "latest"
        return KitUpdate(kit: kit, current: Kit(source: .reference(pinned.reference)).version ?? pinned.digest,
                         version: version, reference: "docker.io/\(pinned.repository):\(version)@\(latest)")
    }
}

/// One GET against Docker Hub. Tests inject a fake that returns fixtures.
public protocol DockerHubTransport: Sendable {
    /// Returns the status code and body of `GET https://hub.docker.com<path>`.
    func get(_ path: String) async throws -> (status: Int, body: Data)
}

public enum DockerHubError: Error, Equatable, CustomStringConvertible {
    case httpStatus(repository: String, status: Int)
    case decodingFailed(repository: String, message: String)
    case pathNotAllowed(String)

    public var description: String {
        switch self {
        case .httpStatus(let repository, let status): "Docker Hub answered \(status) for \(repository)'s tags"
        case .decodingFailed(let repository, let message): "unexpected tag listing for \(repository) from Docker Hub: \(message)"
        case .pathNotAllowed(let path): "Paddock does not call Docker Hub's \(path)"
        }
    }
}

/// Reads public tag listings, nothing else: no credentials, nothing about the operator or a
/// project in the request.
public struct DockerHubAPI: Sendable {
    private let transport: any DockerHubTransport

    public init(transport: any DockerHubTransport) {
        self.transport = transport
    }

    /// The newest tags first; one page, which has `latest` in it since it is updated with every build.
    static func tagsPath(_ pinned: PinnedKit) -> String {
        "/v2/repositories/\(pinned.namespace)/\(pinned.name)/tags?page_size=25&ordering=last_updated"
    }

    public func tags(of pinned: PinnedKit) async throws -> DockerHubTags {
        let (status, body) = try await transport.get(Self.tagsPath(pinned))
        guard status == 200 else { throw DockerHubError.httpStatus(repository: pinned.repository, status: status) }
        do {
            return try JSONCoding.decode(DockerHubTags.self, from: body)
        } catch {
            throw DockerHubError.decodingFailed(repository: pinned.repository, message: String(describing: error))
        }
    }
}

/// The real transport: hub.docker.com over HTTPS, no redirects, short timeouts, a bounded body.
public final class HTTPDockerHubTransport: DockerHubTransport {
    static let base = "https://hub.docker.com"
    static let maxBodyBytes = 1024 * 1024

    private let client: HTTPClient

    public init() {
        var configuration = HTTPClient.Configuration(redirectConfiguration: .disallow)
        configuration.timeout.connect = .seconds(5)
        self.client = HTTPClient(eventLoopGroupProvider: .singleton, configuration: configuration)
    }

    public func get(_ path: String) async throws -> (status: Int, body: Data) {
        guard path.hasPrefix("/v2/repositories/") else { throw DockerHubError.pathNotAllowed(path) }
        var request = HTTPClientRequest(url: Self.base + path)
        request.method = .GET
        request.headers.add(name: "accept", value: "application/json")
        let response = try await client.execute(request, timeout: .seconds(10))
        let body = try await response.body.collect(upTo: Self.maxBodyBytes)
        return (Int(response.status.code), Data(body.readableBytesView))
    }

    /// Call before releasing the transport.
    public func shutdown() async throws {
        try await client.shutdown()
    }
}

/// Newer builds of paddock.yaml's pinned Docker Hub kits, for the kit picker. Each repository's
/// listing is kept for `maxAge` (a failed read for `retryAfter`), so opening the picker again
/// asks Docker Hub at most that often. sbx's kits get a build about weekly, so a day is soon enough.
public actor KitUpdateCheck {
    public struct Result: Sendable, Equatable {
        public var updates: [String: KitUpdate] = [:]
        /// Reads that failed just now; a failure still cached is not repeated.
        public var problems: [String] = []
    }

    static let maxAge: TimeInterval = 24 * 60 * 60
    static let retryAfter: TimeInterval = 10 * 60

    private let api: DockerHubAPI
    private var cache: [String: (at: Date, tags: DockerHubTags?)] = [:]

    public init(transport: any DockerHubTransport) {
        api = DockerHubAPI(transport: transport)
    }

    public func check(_ kits: [String: Kit], now: Date = Date()) async -> Result {
        var result = Result()
        for (name, kit) in kits.sorted(by: { $0.key < $1.key }) {
            guard case .reference(let reference) = kit.source, let pinned = PinnedKit(reference: reference) else { continue }
            let tags: DockerHubTags?
            if let cached = cache[pinned.repository],
               now.timeIntervalSince(cached.at) < (cached.tags == nil ? Self.retryAfter : Self.maxAge) {
                tags = cached.tags
            } else {
                do {
                    tags = try await api.tags(of: pinned)
                } catch {
                    tags = nil
                    result.problems.append("Could not check \(name) for a newer build: \(error)")
                }
                cache[pinned.repository] = (now, tags)
            }
            if let tags, let update = KitUpdate.find(kit: name, pinned: pinned, tags: tags) {
                result.updates[name] = update
            }
        }
        return result
    }
}
