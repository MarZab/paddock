import Foundation
import PaddockCore

/// sbx's kit volumes: System > Volumes and a project's Volumes card (backlog doc UI, Volumes; PAD-172).
extension AppModel {
    func readVolumes() async {
        do {
            volumes = try await runner().volumeRows(projects: Set(allProjects.map(\.name)))
        } catch {
            lastError = "Could not list sbx's volumes: \(String(describing: error))"
            if volumes == nil { volumes = [] }
        }
    }

    /// Opens System > Volumes (a project's Volumes card).
    func showVolumes() {
        requestedSelection = .volumes
    }

    /// After its sandbox was removed: the volumes sbx now lists as left over for that name.
    func removeLeftOverVolumes(of sandbox: String) {
        Task {
            await readVolumes()
            let leftOver = volumes(ofSandbox: sandbox).filter(\.isLeftOver)
            if !leftOver.isEmpty { await removeVolumes(leftOver) }
        }
    }

    // MARK: - The project's own kit (PAD-173)

    /// The project's own kit file Add Volume writes, absolute; nil without a confirmed local kit.
    func ownKitFile(_ project: Project) -> String? {
        environment(of: project).flatMap { KitFileEdit.kitFile($0, project: project.name) }
    }

    /// The volumes the project's own local kits declare, as the files read now.
    func ownKitVolumes(_ project: Project) -> [KitVolumes.Declared] {
        (environment(of: project)?.kits ?? []).compactMap(\.descriptor).flatMap(KitVolumes.declared(in:))
    }

    /// Paths a new volume may not overlap: the kits' volumes and the folders sbx mounts (at their
    /// own paths in the sandbox).
    func takenVolumePaths(_ project: Project) -> [String] {
        ownKitVolumes(project).map(\.path) + [project.folder] + project.extraFolders.map(\.path)
    }

    /// Writes `volume@1` into the project's own kit, then asks for the usual confirmation of the
    /// changed kit; a recreate makes the volume.
    func addVolume(_ volume: KitFileEdit.Volume, to project: Project) {
        editOwnKit(project, what: "add the volume at \(volume.path)") { try KitFileEdit.adding(volume, to: $0) }
    }

    /// Takes a volume out of the project's own kit. Its data stays with sbx until a recreate that
    /// removes it, or until the sandbox is removed.
    func removeVolumeFromKit(_ path: String, of project: Project) {
        editOwnKit(project, what: "remove the volume at \(path)") { try KitFileEdit.removing(volumeAt: path, from: $0) }
    }

    private func editOwnKit(_ project: Project, what: String, _ change: (String) throws -> String) {
        guard let file = ownKitFile(project) else {
            lastError = "Could not \(what): \(project.name) has no kit of its own in a confirmed sbxenv.yaml"
            return
        }
        do {
            let text = try String(contentsOfFile: file, encoding: .utf8)
            try Data(try change(text).utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
            appendLog("\(project.name): \(what) in \(file); confirm the kit, then Recreate")
        } catch {
            lastError = "Could not \(what) in \(file): \(error)"
            return
        }
        readProjectFiles()
        confirmation = ConfigConfirmation(project: project.name, then: .nothing)
    }

    /// The volumes sbx keeps for the sandbox that its kits no longer declare; empty when not known.
    func undeclaredVolumes(_ project: Project) async -> [SbxVolume] {
        reloadConfig()
        return (try? await runner().undeclaredVolumes(project, app: appConfig, projectFolders: projectFolders)) ?? []
    }

    /// A sandbox's kit volumes, from the last read.
    func volumes(ofSandbox name: String) -> [VolumeRow] {
        VolumeUsage.rows(volumes ?? [], ofSandbox: name)
    }

    /// The operator chose to remove these (after a confirmation that listed them). Core lists the
    /// volumes again and refuses one that a sandbox has or sbx no longer lists, asking sbx nothing.
    func removeVolumes(_ rows: [VolumeRow]) async {
        do {
            let removed = try await runner().removeVolumes(rows.filter(\.isLeftOver).map(\.name))
            appendLog("Removed \(removed.count) sbx volume(s): " + rows.compactMap(\.kit).map { "\($0.sandboxName) \($0.path)" }.joined(separator: ", "))
        } catch {
            lastError = "Could not remove the volumes: \(String(describing: error))"
        }
        await readVolumes()
    }
}
