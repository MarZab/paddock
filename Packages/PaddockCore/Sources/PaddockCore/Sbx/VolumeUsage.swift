import Foundation

/// One line of System > Volumes and a project's Volumes card (backlog doc UI, Volumes; PAD-172):
/// a kit volume from `sbx volume ls`, what it takes on disk from `sbx df`, and the project whose
/// sandbox name it carries, when Paddock has one by that name.
public struct VolumeRow: Sendable, Equatable, Identifiable {
    public let volume: SbxVolume
    /// Bytes on disk; nil when `sbx df` did not list it (or was not read).
    public let diskSize: Int64?
    /// The Paddock project of the same name; nil for a sandbox Paddock does not know.
    public let project: String?

    public var id: String { volume.name }

    /// sbx keeps it for a sandbox name that no longer has a sandbox: it comes back with a sandbox
    /// created again by that name and kit, and only `sbx volume rm` frees it.
    public var isLeftOver: Bool { !volume.inUse }

    public init(volume: SbxVolume, diskSize: Int64?, project: String?) {
        self.volume = volume
        self.diskSize = diskSize
        self.project = project
    }
}

/// What `sbx df` lists besides kit volumes: a sandbox's Docker volume (`<sandbox>-docker`) and
/// others sbx keeps. Shown, never removed by Paddock (`sbx volume rm` takes kit volumes only).
public struct OtherVolume: Sendable, Equatable, Identifiable {
    public let name: String
    public let size: Int64
    /// How many containers use it; 0 when none does.
    public let links: Int

    public var id: String { name }
}

public enum VolumeUsage {
    /// Kit volumes in sbx's order (by name), each with its size and project.
    public static func rows(_ volumes: [SbxVolume], usage: SbxDiskUsage?, projects: Set<String>) -> [VolumeRow] {
        volumes.map { volume in
            VolumeRow(volume: volume, diskSize: usage?.size(ofVolume: volume.name),
                      project: projects.contains(volume.sandboxName) ? volume.sandboxName : nil)
        }
    }

    /// `sbx df`'s volumes that are not kit volumes, largest first.
    public static func others(_ volumes: [SbxVolume], usage: SbxDiskUsage?) -> [OtherVolume] {
        let kit = Set(volumes.map(\.name))
        return (usage?.volumes ?? [])
            .filter { !kit.contains($0.name) }
            .map { OtherVolume(name: $0.name, size: $0.size, links: $0.links) }
            .sorted { $0.size != $1.size ? $0.size > $1.size : $0.name < $1.name }
    }

    /// A sandbox's kit volumes.
    public static func rows(_ rows: [VolumeRow], ofSandbox name: String) -> [VolumeRow] {
        rows.filter { $0.volume.sandboxName == name }
    }

    /// Bytes on disk of the rows sbx sized.
    public static func size(of rows: [VolumeRow]) -> Int64 {
        rows.compactMap(\.diskSize).reduce(0, +)
    }
}
