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
