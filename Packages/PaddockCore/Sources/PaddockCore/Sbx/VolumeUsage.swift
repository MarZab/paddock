import Foundation

/// One line of System > Volumes and a project's Volumes card (backlog doc UI, Volumes; PAD-172):
/// a volume sbx keeps, from `sbx volume ls` (kit volumes) and `sbx df` (all of them, with sizes).
public struct VolumeRow: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// A kit's `volume@1`: belongs to a sandbox name, outlives `sbx rm`, removed with `sbx volume rm`.
        case kit(SbxVolume)
        /// A sandbox's Docker data (`<sandbox>-docker`): `sbx rm` removes it with the sandbox.
        case sandboxDocker
        /// Any other volume in `sbx df` (`sbx volume ls` does not list it); Paddock only shows it.
        case other
    }

    public let name: String
    public let kind: Kind
    /// The sandbox it belongs to (which may be gone, for a kit volume); nil when not known.
    public let sandbox: String?
    /// The Paddock project of the same name as the sandbox.
    public let project: String?
    /// Bytes on disk, from `sbx df`; nil when it did not list it (or was not read).
    public let diskSize: Int64?
    /// A sandbox has it (kit: `in_use`; others: `sbx df` links).
    public let inUse: Bool

    public var id: String { name }

    public var kit: SbxVolume? {
        if case .kit(let volume) = kind { volume } else { nil }
    }

    /// A kit volume its sandbox's kits no longer declare (the sandbox exists): kept, and back when
    /// a kit declares its path again (PAD-173).
    public var isDetached: Bool { kit.map { $0.inUse && !$0.mounted } ?? false }

    /// A kit volume whose sandbox was removed: it comes back with a sandbox created again by that
    /// name and kit, and only `sbx volume rm` frees it. The only kind Paddock removes.
    public var isLeftOver: Bool { kit != nil && !inUse }

    public init(name: String, kind: Kind, sandbox: String?, project: String?, diskSize: Int64?, inUse: Bool) {
        self.name = name
        self.kind = kind
        self.sandbox = sandbox
        self.project = project
        self.diskSize = diskSize
        self.inUse = inUse
    }
}

public enum VolumeUsage {
    /// Every volume: kit volumes in sbx's order, then `sbx df`'s others, largest first.
    /// `sandboxes` are the names sbx lists now; a `-docker` volume names one of them (its dots as
    /// dashes), else it is shown as other.
    public static func rows(_ volumes: [SbxVolume], usage: SbxDiskUsage?, sandboxes: Set<String>, projects: Set<String>) -> [VolumeRow] {
        let project = { (sandbox: String?) in sandbox.flatMap { projects.contains($0) ? $0 : nil } }
        let kit = volumes.map { volume in
            VolumeRow(name: volume.name, kind: .kit(volume), sandbox: volume.sandboxName, project: project(volume.sandboxName),
                      diskSize: usage?.size(ofVolume: volume.name), inUse: volume.inUse)
        }
        let listed = Set(volumes.map(\.name))
        let docker = Dictionary(sandboxes.map { ($0.replacingOccurrences(of: ".", with: "-") + "-docker", $0) },
                                uniquingKeysWith: { first, _ in first })
        let others = (usage?.volumes ?? [])
            .filter { !listed.contains($0.name) }
            .sorted { $0.size != $1.size ? $0.size > $1.size : $0.name < $1.name }
            .map { volume in
                let sandbox = docker[volume.name]
                return VolumeRow(name: volume.name, kind: sandbox == nil ? .other : .sandboxDocker, sandbox: sandbox,
                                 project: project(sandbox), diskSize: volume.size, inUse: volume.links > 0)
            }
        return kit + others
    }

    /// A sandbox's volumes: its kit volumes and its Docker volume.
    public static func rows(_ rows: [VolumeRow], ofSandbox name: String) -> [VolumeRow] {
        rows.filter { $0.sandbox == name }
    }

    /// Bytes on disk of the rows sbx sized.
    public static func size(of rows: [VolumeRow]) -> Int64 {
        rows.compactMap(\.diskSize).reduce(0, +)
    }
}
