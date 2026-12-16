import PaddockCore

/// sbx's kit volumes: System > Volumes and a project's Volumes card (backlog doc UI, Volumes; PAD-172).
extension AppModel {
    func readVolumes() async {
        do {
            let read = try await runner().volumeRows(projects: Set(allProjects.map(\.name)))
            volumes = read.rows
            otherVolumes = read.others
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

    /// A sandbox's kit volumes, from the last read.
    func volumes(ofSandbox name: String) -> [VolumeRow] {
        VolumeUsage.rows(volumes ?? [], ofSandbox: name)
    }

    /// The operator chose to remove these (after a confirmation that listed them). Core lists the
    /// volumes again and refuses one that a sandbox has or sbx no longer lists, asking sbx nothing.
    func removeVolumes(_ rows: [VolumeRow]) async {
        do {
            let removed = try await runner().removeVolumes(rows.map(\.volume.name))
            appendLog("Removed \(removed.count) sbx volume(s): " + rows.map { "\($0.volume.sandboxName) \($0.volume.path)" }.joined(separator: ", "))
        } catch {
            lastError = "Could not remove the volumes: \(String(describing: error))"
        }
        await readVolumes()
    }
}
