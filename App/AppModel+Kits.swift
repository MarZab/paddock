import Foundation
import PaddockCore

/// Newer builds of pinned kits, for the kit picker and the Kits card (PAD-155, backlog doc Kits,
/// Newer builds).
extension AppModel {
    /// Asks Docker Hub (at most daily per kit) whether a pinned kit has a newer build.
    /// A failed read is only logged: the picker then just shows no hint.
    func checkKitUpdates() async {
        let kits = appConfig.kits
        let result = await kitUpdateCheck.check(kits)
        // A check the view gave up on, or one for kits that changed meanwhile (Use), says nothing now.
        guard !Task.isCancelled, appConfig.kits == kits else { return }
        kitUpdates = result.updates
        for problem in result.problems { appendLog(problem) }
    }

    /// The same for a project's `sbxenv.yaml` kits (catalog ones; a local kit has no listing).
    func checkEnvironmentKitUpdates(_ environment: ProjectEnvironment) async {
        let kits = environment.kits.filter { $0.origin == .catalog }.map { ($0.source, Kit(source: .reference($0.source))) }
        let result = await kitUpdateCheck.check(Dictionary(kits, uniquingKeysWith: { first, _ in first }))
        guard !Task.isCancelled else { return }
        for kit in kits.map(\.0) { environmentKitUpdates[kit] = result.updates[kit] }
        for problem in result.problems { appendLog(problem) }
    }

    /// The operator chose a kit's newer build: its source goes into paddock.yaml. Throws what the
    /// picker shows (paddock.yaml defines the kit by hand, say).
    func useKitUpdate(_ update: KitUpdate) throws {
        reloadConfig()
        try AppConfigFile.useKit(update, path: paths.appConfig)
        reloadConfig()
        guard appConfig.kits[update.kit]?.source == .reference(update.reference) else {
            throw AppError("Paddock's config did not load; see the status checks")
        }
        kitUpdates[update.kit] = nil
        appendLog("Kit \(update.kit) now uses \(update.reference); sandboxes with it show recreate")
    }

    /// The kits of the project's `sbxenv.yaml`, on and off, one per source (`ProjectKitFile.kits`).
    func projectKitEntries(_ project: Project) -> [ProjectKitFile.Entry] {
        let path = project.folder + "/" + SbxEnvFile.fileName
        guard let data = FileManager.default.contents(atPath: path) else { return [] }
        return ProjectKitFile.kits(ProjectKitFile.entries(in: String(decoding: data, as: UTF8.self)))
    }

    /// The operator turned the project's own kits on or off, or upgraded one, in Edit Kits
    /// (PAD-155, backlog doc Kits, Project kits). Their own change: a file that was confirmed
    /// stays confirmed, unless the change brings in a kit folder of the project's, whose steps and
    /// hosts they review in the confirmation sheet, opened here. Throws what the sheet shows.
    func changeProjectKits(_ changes: [ProjectKitFile.Change], for project: Project) throws {
        guard !changes.isEmpty else { return }
        // Everything is judged from bytes in hand, never from a second read: the sandbox can write
        // this file. The version the operator saw must still be on disk when it is changed, and what
        // is confirmed afterwards is the environment of the bytes written, only when the file was
        // confirmed before and the project's own kit folders read the same both times.
        let path = project.folder + "/" + SbxEnvFile.fileName
        guard let seen = FileManager.default.contents(atPath: path) else { throw ProjectKitFile.Problem.changed }
        let before = checkEnvironment(data: seen, of: project)
        let wasConfirmed = project.approvedEnvironment == before.fingerprint
        let written = try ProjectKitFile.apply(changes, folder: project.folder, expecting: seen)
        let after = checkEnvironment(data: written, of: project)
        readProjectFiles()
        let sameKitFolders = before.record.kitPieces == after.record.kitPieces
        if changes.contains(where: \.needsReview) || (wasConfirmed && !sameKitFolders) {
            confirmation = ConfigConfirmation(project: project.name, then: .nothing)
        } else if wasConfirmed, let current = self.project(named: project.name) {
            approveEnvironment(current, declined: Set(current.declinedHosts), environment: after)
        }
        appendLog("Changed \(project.name)'s sbxenv.yaml kits; the sandbox gets them when it is recreated")
    }

    /// The sources of the project's `sbxenv.yaml` kits as a create would use them: only once the
    /// file is confirmed, as `ProjectRunner.create` reads it (Paddock's kits they replace).
    func confirmedProjectKits(_ project: Project) -> [String] {
        guard !needsConfirmation(for: project), let environment = environment(of: project) else { return [] }
        return environment.kits.filter { $0.origin != .refused }.map(\.source)
    }
}
