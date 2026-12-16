import Foundation

// Shapes verified against sbx v0.49.2 (M0 rounds 1 to 4). Fixtures: Tests/PaddockCoreTests/Fixtures/sbx.

/// `sbx version --json`
public struct SbxVersion: Sendable, Equatable, Codable {
    public struct Client: Sendable, Equatable, Codable {
        public let version: String
        public let revision: String
    }

    public struct Server: Sendable, Equatable, Codable {
        public let state: String
        public let version: String
        public let revision: String
        public let apiVersion: String
    }

    public let client: Client
    public let server: Server

    public var isServerRunning: Bool { server.state == "running" }
}

/// `sbx daemon status --format json`
public struct SbxDaemonStatus: Sendable, Equatable, Codable {
    public let status: String
    public let socket: String
    public let logs: String
}

/// One entry of `sbx ls --json`.
public struct SbxSandbox: Sendable, Equatable, Codable, Identifiable {
    public let name: String
    public let id: String
    public let agent: String
    public let status: String
    public let lastUsedAt: Date?
    public let workspaces: [String]
    /// Every mount as `HOST:TARGET[:ro]`, a kit's host mounts too (`sbx ls --json`, sbx 0.51, and
    /// sandboxd's `host_mounts`); nil when sbx lists none, as for its own `sbx-kit-builder`.
    public var mounts: [String]?
    /// The published ports (`sbx ls --json` and sandboxd's `/sandbox`, both only on a sandbox that
    /// has some); nil when it has none, or when an entry has a shape not captured yet (an inactive
    /// port of a stopped sandbox, PAD-163), so one such entry does not fail the whole list.
    public var ports: [SbxPort]?
    /// Missing while sbx is still creating the sandbox.
    public let createdAt: Date?

    public var isRunning: Bool { status == "running" }
}

extension SbxSandbox {
    /// `workspaces` is missing on sbx's own `sbx-kit-builder` (PAD-134): it counts as none, so one
    /// such entry does not fail the whole list.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        id = try c.decode(String.self, forKey: .id)
        agent = try c.decode(String.self, forKey: .agent)
        status = try c.decode(String.self, forKey: .status)
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        workspaces = try c.decodeIfPresent([String].self, forKey: .workspaces) ?? []
        mounts = try c.decodeIfPresent([String].self, forKey: .mounts)
        ports = try? c.decodeIfPresent([SbxPort].self, forKey: .ports)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

/// One entry of `sbx ports N --json`, `sbx port ls N --json`, and a sandbox's `ports` in `sbx ls --json`.
public struct SbxPort: Sendable, Equatable, Codable {
    public let hostIP: String
    public let hostPort: Int
    public let sandboxPort: Int
    public let `protocol`: String

    public init(hostIP: String, hostPort: Int, sandboxPort: Int, protocol: String = "tcp4") {
        self.hostIP = hostIP
        self.hostPort = hostPort
        self.sandboxPort = sandboxPort
        self.protocol = `protocol`
    }

    enum CodingKeys: String, CodingKey {
        case hostIP = "hostIp"
        case hostPort, sandboxPort
        case `protocol`
    }
}

/// A port a sandbox keeps while it is not bound (`inactive` in `sbx port ls`, sbx 0.55): every port
/// of a stopped sandbox, bound again when it starts. sbx leaves out what it chooses at that time:
/// the host port of one published without it, and the host address of one published on both loopbacks.
public struct SbxKeptPort: Sendable, Equatable {
    public let hostIP: String?
    public let hostPort: Int?
    public let sandboxPort: Int
    public let `protocol`: String

    public init(hostIP: String?, hostPort: Int?, sandboxPort: Int, protocol: String) {
        self.hostIP = hostIP
        self.hostPort = hostPort
        self.sandboxPort = sandboxPort
        self.protocol = `protocol`
    }
}

/// `sbx port ls N --json` (sbx 0.54; the deprecated `sbx ports N --json` prints the same): the
/// ports that forward now, and the ones the sandbox keeps for its next start.
public struct SbxPortList: Sendable, Equatable, Decodable {
    public let active: [SbxPort]
    public let kept: [SbxKeptPort]

    public init(active: [SbxPort] = [], kept: [SbxKeptPort] = []) {
        self.active = active
        self.kept = kept
    }

    private struct Entry: Decodable {
        let hostIp: String?
        let hostPort: Int?
        let sandboxPort: Int
        let `protocol`: String
        let inactive: Bool?
    }

    public init(from decoder: Decoder) throws {
        var active: [SbxPort] = []
        var kept: [SbxKeptPort] = []
        for entry in try decoder.singleValueContainer().decode([Entry].self) {
            if entry.inactive != true, let hostIP = entry.hostIp, let hostPort = entry.hostPort {
                active.append(SbxPort(hostIP: hostIP, hostPort: hostPort, sandboxPort: entry.sandboxPort, protocol: entry.protocol))
            } else {
                kept.append(SbxKeptPort(hostIP: entry.hostIp, hostPort: entry.hostPort, sandboxPort: entry.sandboxPort, protocol: entry.protocol))
            }
        }
        self.init(active: active, kept: kept)
    }
}

/// `sbx policy check network [--sandbox N] TARGET --json` (the rule since sbx 0.54; captured on
/// 0.55.0): what sbx's own authorizer decides for a host. Read-only.
public struct SbxPolicyCheck: Sendable, Equatable, Codable {
    public let allowed: Bool
    /// The host and port sbx checked: a URL's host, `:443` when no port was given.
    public let target: String
    /// `global`, or `sandbox:<name>`.
    public let context: String
    /// The rule that allowed it (its name, as in `sbx policy ls`); none on a denied check.
    public let rule: String?
    /// Why it is denied ("No matching allow rule (default deny)"); none on an allowed check.
    public let reason: String?
    /// `implicit` when no rule matched. A host an explicit deny blocks was not captured.
    public let denyKind: String?

    /// The sandbox of a `sandbox:<name>` context.
    public var sandbox: String? {
        context.hasPrefix("sandbox:") ? String(context.dropFirst("sandbox:".count)) : nil
    }
}

/// One entry of `sbx rm --json` (and other commands that report a result array).
public struct SbxActionResult: Sendable, Equatable, Codable {
    public let action: String
    public let resource: String
    public let name: String
}

/// One entry of `sbx template ls --json`.
public struct SbxTemplate: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    public let repository: String
    public let tag: String
    /// The agent the image is for (`claude-code`, `shell-docker`, ...). Missing on images that
    /// carry no sbx label, such as one built `FROM scratch` and loaded with `sbx template load`.
    public let flavor: String?
    public let createdAt: Date
    public let size: Int64

    public var reference: String { "\(repository):\(tag)" }
}

/// `sbx policy ls [N] --json`
public struct SbxPolicyList: Sendable, Equatable, Codable {
    public let rules: [SbxPolicyRule]
}

public struct SbxPolicyRule: Sendable, Equatable, Codable, Identifiable {
    public struct Provenance: Sendable, Equatable, Codable {
        /// `default`, `added`, `provisioned`, or `approval`
        public let createdVia: String
        public let source: String?
    }

    /// Present on HTTP rules (`resource_type: "http"`).
    public struct HTTPTarget: Sendable, Equatable, Codable {
        public let host: String
        public let path: String
    }

    public let id: String
    public let name: String
    /// Missing on sbx 0.51's implicit `default-deny-all` rule (PAD-73.1).
    public let policyId: String?
    /// `global` or `sandbox:NAME`
    public let scope: String
    public let appliesTo: String
    /// `network`, `http`, `filesystem:read`, `filesystem:write`
    public let resourceType: String
    /// `allow` or `deny`
    public let decision: String
    public let resources: [String]
    public let origin: String
    public let layer: String
    public let status: String
    public let editable: Bool
    public let sandboxId: String?
    /// Missing on sbx 0.51's implicit `default-deny-all` rule (PAD-73.1); see `createdVia`.
    public let provenance: Provenance?
    public let actions: [String]
    public let methods: [String]?
    public let httpTargets: [HTTPTarget]?

    public var isGlobal: Bool { scope == "global" }

    /// `provenance.createdVia`, or `implicit` for a rule without one (sbx's `default-deny-all`).
    public var createdVia: String { provenance?.createdVia ?? "implicit" }

    /// The sandbox name for a `sandbox:NAME` scope.
    public var sandboxScope: String? {
        scope.hasPrefix("sandbox:") ? String(scope.dropFirst("sandbox:".count)) : nil
    }
}

/// `sbx policy log [N] --json`: the hosts each sandbox's proxy allowed or blocked, with counts.
public struct SbxPolicyLog: Sendable, Equatable, Codable {
    public struct Entry: Sendable, Equatable, Codable {
        /// The sandbox's name (sbx calls it `sandbox_id`).
        public let sandboxId: String
        /// `host:port`.
        public let host: String
        /// `forward` or `forward-bypass`.
        public let proxyType: String?
        /// The rule that matched, or why none did; free text.
        public let rule: String?
        /// Why a connection was blocked (`Denied by local rule`, `No matching allow rule (default deny)`).
        public let reason: String?
        public let count: Int
        public let firstSeen: Date
        public let lastSeen: Date
    }

    public internal(set) var allowed: [Entry]
    public internal(set) var blocked: [Entry]

    public init(allowed: [Entry], blocked: [Entry]) {
        self.allowed = allowed
        self.blocked = blocked
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowed = try c.decodeIfPresent([Entry].self, forKey: .allowed) ?? []
        blocked = try c.decodeIfPresent([Entry].self, forKey: .blocked) ?? []
    }

    /// Per sandbox and host, for the Network table: a host can have several entries (one per HTTP
    /// request the proxy judged on its own), which add up.
    public var activity: [ActivityKey: HostActivity] {
        var result: [ActivityKey: HostActivity] = [:]
        for (entries, blocked) in [(allowed, false), (self.blocked, true)] {
            for entry in entries {
                let seen = HostActivity(lastSeen: entry.lastSeen, allowed: blocked ? 0 : entry.count, blocked: blocked ? entry.count : 0)
                let key = ActivityKey(sandbox: entry.sandboxId, host: entry.host)
                result[key] = result[key].map { $0.adding(seen) } ?? seen
            }
        }
        return result
    }
}

/// One entry of `sbx policy approval ls --json`: a request no rule decided ("default deny"),
/// waiting for the operator, with the answers sbx offers (`allow`, `dismiss`).
public struct SbxApproval: Sendable, Equatable, Codable, Identifiable {
    public struct Option: Sendable, Equatable, Codable, Identifiable {
        public let id: String
        public let label: String
    }

    /// `network:...`, for `sbx policy approval respond ID --option OPTION`.
    public let id: String
    public let sandboxName: String
    /// `host:port`, or `METHOD host:port/path` for an HTTP request.
    public let title: String
    /// Free text (protocol, resource type, why).
    public let detail: String
    public let options: [Option]
    public let createdAt: Date

    /// The `host:port` the request is for.
    public var host: String {
        let target = title.split(separator: " ").last.map(String.init) ?? title
        return target.split(separator: "/", maxSplits: 1).first.map(String.init) ?? target
    }
}

/// `sbx df --json` (sbx 0.53 and later; captured on 0.55.0): what sbx's images, containers, and
/// volumes take on disk. JSON always has the details that `--verbose` adds to the table.
public struct SbxDiskUsage: Sendable, Equatable, Codable {
    /// One line of the summary: `Images`, `Containers`, `Local Volumes`, `Kit Registry Cache`.
    public struct Summary: Sendable, Equatable, Codable, Identifiable {
        public let type: String
        public let totalCount: Int
        public let active: Int
        public let size: Int64
        public let reclaimable: Int64

        public var id: String { type }
    }

    /// Every image, the untagged and digest-only ones too, which `sbx template ls` leaves out.
    public struct Image: Sendable, Equatable, Codable, Identifiable {
        /// `sha256:...`, the `id` of a prune candidate.
        public let id: String
        public let names: [String]
        public let size: Int64
        public let sharedSize: Int64
        /// What only this image holds: about what removing it alone frees.
        public let uniqueSize: Int64
        /// The sandboxes made from it.
        public let containers: Int
        public let createdAt: Date
    }

    /// A sandbox's container.
    public struct Container: Sendable, Equatable, Codable, Identifiable {
        public let id: String
        public let name: String
        public let image: String
        public let state: String
        public let size: Int64
        public let localVolumes: Int
        public let createdAt: Date
    }

    public struct Volume: Sendable, Equatable, Codable {
        public let name: String
        public let size: Int64
        public let links: Int
    }

    public let summaries: [Summary]
    public let images: [Image]
    public let containers: [Container]
    public let volumes: [Volume]

    /// What a volume takes on disk, by its name (`sbx volume ls` has no byte size; PAD-172).
    public func size(ofVolume name: String) -> Int64? {
        volumes.first { $0.name == name }?.size
    }
}

/// One entry of `sbx volume ls --json` (sbx 0.56; captured on 0.57.0 with `capture:cli volumes`, PAD-172):
/// a kit's block volume (`volume@1`). It belongs to a sandbox name and outlives `sbx rm`: a sandbox
/// created again with that name and kit gets it, and its data, back. sbx never removes one itself.
/// What it takes on disk is in `sbx df`'s volumes, by name (`SbxDiskUsage.size(ofVolume:)`).
public struct SbxVolume: Sendable, Equatable, Codable, Identifiable {
    /// `sandbox-volume-<hash>`, what `sbx volume rm` takes.
    public let name: String
    /// The sandbox it belongs to, which may be gone.
    public let sandboxName: String
    /// Where the kit mounts it in the sandbox.
    public let path: String
    /// The size the kit asked for as written (bytes; sbx 0.57 refuses `64Mi`), empty when it gave
    /// none: then sbx's default, 512 MiB.
    public let size: String
    /// The kit's octal mode as written (`0700`), empty when it gave none.
    public let mode: String
    /// Its sandbox name has a sandbox, running or stopped; false once that sandbox was removed.
    public let inUse: Bool
    /// The sandbox's kits declare it now. False with `inUse` when a recreate's kit dropped it or
    /// moved its path (capture:cli volume-changes, PAD-173): sbx keeps it, and gives it back with
    /// a kit that declares the path again.
    public let mounted: Bool

    public var id: String { name }

    /// The capacity the kit asked for, in bytes; nil when it gave none or not as a whole number.
    public var capacity: Int64? { Int64(size) }

    public init(name: String, sandboxName: String, path: String, size: String, mode: String, inUse: Bool, mounted: Bool) {
        self.name = name
        self.sandboxName = sandboxName
        self.path = path
        self.size = size
        self.mode = mode
        self.inUse = inUse
        self.mounted = mounted
    }

    enum CodingKeys: String, CodingKey {
        case name, sandboxName, path, size, mode, inUse, mounted
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        sandboxName = try c.decode(String.self, forKey: .sandboxName)
        path = try c.decode(String.self, forKey: .path)
        // always there in the capture, empty when unset; a missing one means the same
        size = try c.decodeIfPresent(String.self, forKey: .size) ?? ""
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? ""
        inUse = try c.decode(Bool.self, forKey: .inUse)
        mounted = try c.decodeIfPresent(Bool.self, forKey: .mounted) ?? false
    }
}

/// Why Paddock did not ask sbx to remove a volume (PAD-172).
public enum SbxVolumeError: Error, Equatable, CustomStringConvertible {
    /// sbx does not list it (gone meanwhile, or not a name sbx gave).
    case notListed(String)
    /// A sandbox has it: sbx removes a volume only after its sandbox, and Paddock never asks.
    case inUse(String, sandbox: String)

    public var description: String {
        switch self {
        case .notListed(let name): "sbx does not list the volume \(name) any more"
        case .inUse(let name, let sandbox): "the volume \(name) belongs to sandbox \(sandbox), which still exists"
        }
    }
}

/// `sbx template prune --dry-run --json` (sbx 0.55): the images a prune would remove. A prune that
/// removes something was not captured, so its `removed` and `skipped` are not read (PAD-165).
public struct SbxTemplatePrune: Sendable, Equatable, Codable {
    public struct Candidate: Sendable, Equatable, Codable, Identifiable {
        /// `sha256:...`, an image id of `sbx df`.
        public let id: String
        /// `repository:tag` or `repository@sha256:...`
        public let name: String
        public let createdAt: Date
    }

    public let candidates: [Candidate]
}

/// `sbx diagnose --json` (check ids since sbx 0.54; captured on 0.55.0): sbx's own checks of its
/// installation (backlog doc UI, Diagnose).
public struct SbxDiagnosis: Sendable, Equatable, Codable {
    public struct Check: Sendable, Equatable, Codable, Identifiable {
        public enum Status: Sendable, Equatable {
            case pass, warn, fail, skip
            /// A status sbx did not have when this was captured.
            case other(String)

            /// Failed first, then warnings, what sbx could not tell, passed, skipped.
            public var order: Int {
                switch self {
                case .fail: 0
                case .warn: 1
                case .other: 2
                case .pass: 3
                case .skip: 4
                }
            }
        }

        /// Stable, for scripts (`disk-space`); `name` is for display and may change.
        public let id: String
        public let name: String
        /// `pass`, `warn`, `fail`, or `skip`.
        public let statusText: String
        public let message: String
        /// More about the result, may be several lines; empty when there is none.
        public let detail: String
        /// What to do about it; empty when there is nothing to do.
        public let hint: String

        public var status: Status {
            switch statusText {
            case "pass": .pass
            case "warn": .warn
            case "fail": .fail
            case "skip": .skip
            default: .other(statusText)
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, name, message, detail, hint
            case statusText = "status"
        }
    }

    public struct Summary: Sendable, Equatable, Codable {
        public let pass: Int
        public let warn: Int
        public let fail: Int
        public let skip: Int
    }

    public let checks: [Check]
    public let summary: Summary

    /// The checks that need a look first; within a status, in sbx's order.
    public var sorted: [Check] {
        checks.enumerated().sorted { ($0.element.status.order, $0.offset) < ($1.element.status.order, $1.offset) }.map(\.element)
    }
}

/// `sbx settings get KEY --json` and the entries of `sbx settings ls --json`.
public struct SbxSetting<Value: Sendable & Equatable & Codable>: Sendable, Equatable, Codable {
    public let key: String
    public let type: String
    /// `default` or `override`
    public let source: String
    public let value: Value
    public let `default`: Value
    public let description: String
    public let envVar: String?
    public let featureFlag: Bool?
}

/// Value of the `feature.model` setting. Paddock reads it but never enables it (backlog doc App config).
public struct SbxModelFeature: Sendable, Equatable, Codable {
    public let enabled: Bool
    public let variant: String
    public let variantPayload: String
}
