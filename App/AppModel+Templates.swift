import PaddockCore

/// System > Templates: reading and removing sbx's images (backlog doc UI, Templates).
extension AppModel {
    func readTemplates() async {
        do {
            templates = try await runner().templateRows()
        } catch {
            lastError = "Could not list sbx's templates: \(String(describing: error))"
            if templates == nil { templates = [] }
        }
        do {
            diskUsage = try await runner().diskUsage()
        } catch {
            lastError = "Could not read sbx's disk use: \(String(describing: error))"
        }
    }

    /// What `sbx template prune` would remove now, for the confirmation; nil when sbx did not say.
    func unusedImages(all: Bool) async -> UnusedImages? {
        do {
            return try await runner().unusedImages(all: all)
        } catch {
            lastError = "Could not list sbx's unused images: \(String(describing: error))"
            return nil
        }
    }

    /// The operator confirmed the list; sbx decides again what is unused and keeps what a sandbox uses.
    func removeUnusedImages(all: Bool) async {
        do {
            let removed = try await runner().removeUnusedImages(all: all)
            appendLog("Asked sbx to remove \(removed.images.count) unused image(s): " + removed.images.map(\.name).joined(separator: ", "))
        } catch {
            lastError = "Could not remove sbx's unused images: \(String(describing: error))"
        }
        await readTemplates()
    }

    /// The operator chose to remove these (after a confirmation that listed them). Core checks
    /// each again against fresh lists before sbx removes it.
    func removeTemplates(_ rows: [TemplateRow]) async {
        do {
            let result = try await runner().removeTemplates(rows.map(\.name))
            if !result.removed.isEmpty {
                appendLog("Removed \(result.removed.count) sbx template(s): " + result.removed.joined(separator: ", "))
            }
            for failure in result.failed.dropFirst() {
                appendLog("Did not remove \(failure.name): \(failure.reason)", isError: true)
            }
            if let first = result.failed.first {
                lastError = "Did not remove \(first.name): \(first.reason)"
                    + (result.failed.count > 1 ? " (and \(result.failed.count - 1) more, see the Log)" : "")
            }
        } catch {
            lastError = "Could not remove the templates: \(String(describing: error))"
        }
        await readTemplates()
    }
}
