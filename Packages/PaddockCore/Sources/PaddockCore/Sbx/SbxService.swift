import Foundation

public enum SbxError: Error, Equatable, CustomStringConvertible {
    case commandFailed(arguments: [String], exitCode: Int32, stderr: String)
    case decodingFailed(arguments: [String], message: String)
    case versionTooOld(found: String, minimum: SemanticVersion)
    case unparsableVersion(String)
    case daemonNotRunning(state: String)

    public var description: String {
        switch self {
        case .commandFailed(let arguments, let exitCode, let stderr):
            "sbx \(arguments.joined(separator: " ")) failed (exit \(exitCode)): \(stderr)"
        case .decodingFailed(let arguments, let message):
            "unexpected output from sbx \(arguments.joined(separator: " ")): \(message)"
        case .versionTooOld(let found, let minimum):
            "sbx \(found) is too old; Paddock needs \(minimum) or newer"
        case .unparsableVersion(let version):
            "cannot read the sbx version \(version)"
        case .daemonNotRunning(let state):
            "the sbx daemon is not running (state: \(state))"
        }
    }
}

/// sbx queries and the few commands Paddock runs. Queries use sbx's JSON output, never its tables;
/// the read-only ones that `SbxReads` covers may come from sandboxd's socket instead (`FallbackSbxReads`).
/// Every command that changes something is an sbx command.
public actor SbxService {
    /// 0.56 (PAD-168): 0.55.0 and 0.55.1 can remove sandboxes at a daemon restart, and every sbx
    /// command Paddock runs exists from 0.56 on (`sbx port`, `sbx df`, `sbx template prune`).
    public static let minimumVersion = SemanticVersion(0, 56, 0)

    private let cli: SbxCLI
    private let reads: any SbxReads

    /// `reads` answers `sandboxes`, `policies`, `policyLog`, and `approvals`; sbx's CLI when nil.
    public init(runner: ProcessRunner, sbx: URL, reads: (any SbxReads)? = nil) {
        let cli = SbxCLI(runner: runner, sbx: sbx)
        self.cli = cli
        self.reads = reads ?? SbxCLIReads(cli: cli)
    }

    /// `sbx version --json`, checked against the minimum version and the daemon state.
    public func checkedVersion() async throws -> SbxVersion {
        let version = try await cli.query(SbxVersion.self, ["version", "--json"])
        guard let found = SemanticVersion(parsing: version.client.version) else {
            throw SbxError.unparsableVersion(version.client.version)
        }
        guard found >= Self.minimumVersion else {
            throw SbxError.versionTooOld(found: version.client.version, minimum: Self.minimumVersion)
        }
        guard version.isServerRunning else {
            throw SbxError.daemonNotRunning(state: version.server.state)
        }
        return version
    }

    /// The CLI's own version, without the minimum-version and daemon checks.
    public func clientVersion() async throws -> String {
        try await cli.query(SbxVersion.self, ["version", "--json"]).client.version
    }

    public func daemonStatus() async throws -> SbxDaemonStatus {
        try await cli.daemonStatus()
    }

    public func sandboxes() async throws -> [SbxSandbox] {
        try await reads.sandboxes()
    }

    /// `sbx ls --json` from the CLI itself, for what Paddock reads back after a create
    /// (`SbxSandbox.mounts`, `ClaudeSessions`): sbx's own answer, whatever serves the other reads.
    public func sandboxesWithMounts() async throws -> [SbxSandbox] {
        try await cli.query([SbxSandbox].self, ["ls", "--json"])
    }

    public func policies(sandbox: String? = nil) async throws -> SbxPolicyList {
        try await reads.policies(sandbox: sandbox)
    }

    /// What each sandbox's proxy allowed or blocked (`sbx policy log [N] --json`).
    public func policyLog(sandbox: String? = nil) async throws -> SbxPolicyLog {
        try await reads.policyLog(sandbox: sandbox)
    }

    /// Requests no rule decided, waiting for the operator (`sbx policy approval ls --json`).
    public func approvals() async throws -> [SbxApproval] {
        try await reads.approvals()
    }

    /// The ports that forward now. A stopped sandbox has none: see `portList` for the ones it keeps.
    public func ports(sandbox: String) async throws -> [SbxPort] {
        try await portList(sandbox: sandbox).active
    }

    /// `sbx port ls N --json` (`sbx port` replaced `sbx ports`, PAD-163).
    public func portList(sandbox: String) async throws -> SbxPortList {
        try await cli.query(SbxPortList.self, ["port", "ls", sandbox, "--json"])
    }

    /// `sbx port publish N SPEC` (`[[HOST_IP:]HOST_PORT:]SANDBOX_PORT`).
    /// Publishing what is published already succeeds.
    public func publishPort(sandbox: String, spec: String) async throws {
        try await perform(["port", "publish", sandbox, spec])
    }

    /// `sbx port unpublish N SPEC`. The sandbox port alone removes it from every host port;
    /// unpublishing what is gone succeeds.
    public func unpublishPort(sandbox: String, spec: String) async throws {
        try await perform(["port", "unpublish", sandbox, spec])
    }

    /// `sbx policy check network [--sandbox N] TARGET --json`: what sbx decides for a host, for
    /// every sandbox or one. A denied check exits 1 with its report, which is the answer.
    public func policyCheck(target: String, sandbox: String?) async throws -> SbxPolicyCheck {
        let checked = try PolicyCheckTarget.validated(target)
        let scope = sandbox.map { ["--sandbox", $0] } ?? []
        return try await cli.query(SbxPolicyCheck.self, ["policy", "check", "network"] + scope + ["--json", checked], whateverExitCode: true)
    }

    public func templates() async throws -> [SbxTemplate] {
        try await cli.query([SbxTemplate].self, ["template", "ls", "--json"])
    }

    /// `sbx df --json` (sbx 0.53 and later).
    public func diskUsage() async throws -> SbxDiskUsage {
        try await cli.query(SbxDiskUsage.self, ["df", "--json"])
    }

    /// `sbx volume ls [--sandbox N] --json`: kit volumes, those of removed sandboxes too (PAD-172).
    public func volumes(sandbox: String? = nil) async throws -> [SbxVolume] {
        try await cli.query([SbxVolume].self, ["volume", "ls"] + (sandbox.map { ["--sandbox", $0] } ?? []) + ["--json"])
    }

    /// `sbx volume rm --force --json NAME...`, an operator action confirmed first. Each name is
    /// checked against a fresh `sbx volume ls`: one sbx does not list, or that a sandbox still has,
    /// is refused before sbx is asked, so nothing that is not a listed, unused volume reaches argv.
    public func removeVolumes(_ names: [String]) async throws -> [SbxActionResult] {
        guard !names.isEmpty else { return [] }
        let listed = Dictionary(try await volumes().map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for name in names {
            guard let volume = listed[name], !name.hasPrefix("-") else { throw SbxVolumeError.notListed(name) }
            guard !volume.inUse else { throw SbxVolumeError.inUse(name, sandbox: volume.sandboxName) }
        }
        return try await cli.query([SbxActionResult].self, ["volume", "rm", "--force", "--json"] + names)
    }

    /// `sbx template prune --dry-run --json`: what a prune would remove, removing nothing.
    public func templatePrunePreview(all: Bool) async throws -> SbxTemplatePrune {
        try await cli.query(SbxTemplatePrune.self, TemplateUsage.pruneArguments(all: all, dryRun: true))
    }

    /// `sbx diagnose --json`: sbx's checks of its own installation. Read-only; never `--upload`.
    /// The exit code with a failed check was not captured, so a report is read whatever it is.
    public func diagnose() async throws -> SbxDiagnosis {
        try await cli.query(SbxDiagnosis.self, ["diagnose", "--json"], whateverExitCode: true)
    }

    public func modelFeature() async throws -> SbxSetting<SbxModelFeature> {
        try await cli.query(SbxSetting<SbxModelFeature>.self, ["settings", "get", "feature.model", "--json"])
    }

    /// `sbx create ...`
    public func create(_ launch: SandboxLaunch) async throws {
        try await perform(launch.arguments)
    }

    /// `sbx policy allow network --sandbox N ...` and other commands without JSON output.
    public func perform(_ arguments: [String]) async throws {
        try await cli.perform(arguments)
    }

    /// A command's standard output, for the few that print data that is not JSON (`sbx exec`).
    public func output(_ arguments: [String]) async throws -> Data {
        try await cli.output(arguments)
    }

    /// `sbx exec -i ...` with `stdin` for the command in the sandbox: what must not be in argv.
    public func perform(_ arguments: [String], stdin: Data) async throws {
        try await cli.perform(arguments, stdin: stdin)
    }
}

/// Runs sbx through the `ProcessRunner` and decodes its JSON output.
struct SbxCLI: Sendable {
    let runner: ProcessRunner
    let sbx: URL

    func daemonStatus() async throws -> SbxDaemonStatus {
        try await query(SbxDaemonStatus.self, ["daemon", "status", "--format", "json"])
    }

    func perform(_ arguments: [String], stdin: Data? = nil) async throws {
        let result = try await runner.run(sbx, arguments: arguments, environment: nil, stdin: stdin)
        guard result.exitCode == 0 else {
            throw SbxError.commandFailed(arguments: arguments, exitCode: result.exitCode, stderr: result.failureText())
        }
    }

    func output(_ arguments: [String]) async throws -> Data {
        let result = try await runner.run(sbx, arguments: arguments)
        guard result.exitCode == 0 else {
            throw SbxError.commandFailed(arguments: arguments, exitCode: result.exitCode, stderr: result.failureText())
        }
        return result.stdout
    }

    /// `whateverExitCode`: for a command that reports with its exit code too; output that decodes
    /// is the answer, and only output that does not is the failure.
    func query<T: Decodable>(_ type: T.Type, _ arguments: [String], whateverExitCode: Bool = false) async throws -> T {
        let result = try await runner.run(sbx, arguments: arguments)
        if whateverExitCode, result.exitCode != 0, let answer = try? JSONCoding.decode(type, from: result.stdout) {
            return answer
        }
        guard result.exitCode == 0 else {
            throw SbxError.commandFailed(arguments: arguments, exitCode: result.exitCode, stderr: result.stderrText)
        }
        do {
            return try JSONCoding.decode(type, from: result.stdout)
        } catch {
            throw SbxError.decodingFailed(arguments: arguments, message: String(describing: error))
        }
    }
}
