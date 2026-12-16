import PaddockCore
import SwiftUI

/// The sidebar's System > Volumes page (backlog doc UI, Volumes; PAD-172): every kit volume sbx
/// keeps, with its sandbox, project, path, size, and whether a sandbox has it. A volume outlives
/// `sbx rm` and comes back with a sandbox created again by that name, so only the left-over ones
/// may be removed, after a confirmation that lists them. Below, what else `sbx df` counts as volumes.
struct VolumesView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Set<String> = []
    @State private var sortOrder = [KeyPathComparator(\Row.sandbox), KeyPathComparator(\Row.path)]
    /// The volumes the operator asked to remove, waiting for the confirmation.
    @State private var toRemove: [VolumeRow] = []

    struct Row: Identifiable {
        let entry: VolumeRow
        let sandbox: String
        let project: String
        let path: String
        let size: Int64
        let state: String

        var id: String { entry.id }

        init(_ entry: VolumeRow) {
            self.entry = entry
            sandbox = entry.volume.sandboxName
            project = entry.project ?? ""
            path = entry.volume.path
            size = entry.diskSize ?? -1
            state = VolumesText.state(entry)
        }
    }

    var body: some View {
        let all = model.volumes ?? []
        let rows = all.map(Row.init).sorted(using: sortOrder)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(VolumesText.summary(all)).foregroundStyle(.secondary)
                Spacer()
                Button("Remove...") { toRemove = VolumesText.removable(selection, in: all) }
                    .disabled(VolumesText.removable(selection, in: all).isEmpty)
                    .help("Remove the selected volumes and their data; only those of removed sandboxes")
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.readVolumes() } }
            }
            .padding(12)
            Divider()
            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Sandbox", value: \.sandbox) { row in
                    Text(row.sandbox).lineLimit(1).truncationMode(.middle)
                        .help(row.entry.volume.name)
                }
                .width(min: 120, ideal: 180)
                TableColumn("Project", value: \.project) { row in
                    Text(row.project.isEmpty ? "none" : row.project)
                        .foregroundStyle(row.project.isEmpty ? .secondary : .primary)
                }
                .width(min: 90, ideal: 140)
                TableColumn("Path", value: \.path) { row in
                    Text(row.path).lineLimit(1).truncationMode(.middle).help(row.path)
                }
                .width(min: 160, ideal: 260)
                TableColumn("Size", value: \.size) { row in
                    Text(VolumesText.size(row.entry)).monospacedDigit()
                        .help(VolumesText.capacity(row.entry.volume))
                }
                .width(110)
                TableColumn("State", value: \.state) { row in
                    Text(row.state).foregroundStyle(row.entry.isLeftOver ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
            }
            .contextMenu(forSelectionType: String.self) { ids in
                let chosen = VolumesText.removable(ids, in: all)
                Button(chosen.count > 1 ? "Remove \(chosen.count)..." : "Remove...") { toRemove = chosen }
                    .disabled(chosen.isEmpty)
            }
            .overlay {
                if model.volumes == nil {
                    ProgressView("Reading sbx's volumes")
                } else if rows.isEmpty {
                    ContentUnavailableView("No volumes", systemImage: "externaldrive",
                                           description: Text("A kit that asks for a volume (volume@1) gets one per sandbox."))
                }
            }
            if !model.otherVolumes.isEmpty {
                Divider()
                DisclosureGroup("Other volumes in sbx df (\(model.otherVolumes.count), \(TemplatesText.bytes(model.otherVolumes.map(\.size).reduce(0, +))))") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(model.otherVolumes) { other in
                            HStack {
                                Text(other.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(other.links == 0 ? "unused" : "in use").foregroundStyle(.secondary)
                                Text(TemplatesText.bytes(other.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
                            }
                            .textSelection(.enabled)
                        }
                    }
                    .font(.caption)
                    .padding(.top, 4)
                }
                .help("A sandbox's Docker volume and others sbx keeps; sbx volume rm does not take them, and Paddock does not remove them")
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            Divider()
            Text("A volume outlives its sandbox: a sandbox created again with the same name and kit gets it, and its data, back.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
        }
        .task { await model.readVolumes() }
        .confirmationDialog(VolumesText.title(toRemove),
                            isPresented: Binding(get: { !toRemove.isEmpty }, set: { if !$0 { toRemove = [] } })) {
            Button("Remove", role: .destructive) {
                let chosen = toRemove
                toRemove = []
                selection = []
                Task { await model.removeVolumes(chosen) }
            }
        } message: {
            Text(VolumesText.message(toRemove))
        }
    }
}

/// Info's Volumes card (backlog doc UI, Project Info; PAD-172): the kit volumes of the project's
/// sandbox name, the left-over ones removable after a confirmation. Shown only when there is one.
struct ProjectVolumesCard: View {
    @Environment(AppModel.self) private var model
    let project: Project
    @State private var toRemove: [VolumeRow] = []

    var body: some View {
        let rows = model.volumes(ofSandbox: project.name)
        Group {
            if !rows.isEmpty {
                InfoCard("Volumes", systemImage: "externaldrive") {
                    VStack(alignment: .leading, spacing: CardMetrics.lineSpacing) {
                        ForEach(rows) { row in
                            HStack(spacing: 8) {
                                Text(row.volume.path).lineLimit(1).truncationMode(.middle)
                                    .help(row.volume.name)
                                Text(VolumesText.size(row)).monospacedDigit().foregroundStyle(.secondary)
                                    .help(VolumesText.capacity(row.volume))
                                Text(VolumesText.state(row))
                                    .foregroundStyle(row.isLeftOver ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                                Spacer(minLength: 4)
                                if row.isLeftOver {
                                    Button("Remove", systemImage: "trash") { toRemove = [row] }
                                        .labelStyle(.iconOnly)
                                        .buttonStyle(.borderless)
                                        .help("Remove this volume and its data")
                                }
                            }
                        }
                    }
                } actions: {
                    let leftOver = rows.filter(\.isLeftOver)
                    if leftOver.count > 1 {
                        Button("Remove All", systemImage: "trash") { toRemove = leftOver }
                            .help("Remove the volumes no sandbox has")
                    }
                    Button("Open in Volumes", systemImage: "arrow.right.circle") { model.showVolumes() }
                        .help("Every volume sbx keeps, on the Volumes page")
                }
            }
        }
        // read with the card, and again when the sandbox comes or goes
        .task(id: model.state(of: project) == nil) { await model.readVolumes() }
        .confirmationDialog(VolumesText.title(toRemove),
                            isPresented: Binding(get: { !toRemove.isEmpty }, set: { if !$0 { toRemove = [] } })) {
            Button("Remove", role: .destructive) {
                let chosen = toRemove
                toRemove = []
                Task { await model.removeVolumes(chosen) }
            }
        } message: {
            Text(VolumesText.message(toRemove))
        }
    }
}

/// The words for volumes. Outside the views, so building them needs no actor.
enum VolumesText {
    static func summary(_ rows: [VolumeRow]) -> String {
        let leftOver = rows.filter(\.isLeftOver).count
        return "\(rows.count) volume\(rows.count == 1 ? "" : "s"), \(TemplatesText.bytes(VolumeUsage.size(of: rows)))"
            + (leftOver > 0 ? ", \(leftOver) of removed sandboxes" : "")
    }

    static func state(_ row: VolumeRow) -> String {
        row.isLeftOver ? "sandbox removed" : row.volume.mounted ? "in use" : "kept for its sandbox"
    }

    /// On disk, from sbx df.
    static func size(_ row: VolumeRow) -> String {
        row.diskSize.map(TemplatesText.bytes) ?? "unknown"
    }

    /// What the kit asked for.
    static func capacity(_ volume: SbxVolume) -> String {
        let size = volume.capacity.map { "up to " + TemplatesText.bytes($0) } ?? (volume.size.isEmpty ? "sbx's default size (512 MiB)" : "size " + volume.size)
        return size + (volume.mode.isEmpty ? "" : ", mode \(volume.mode)")
    }

    /// The chosen volumes that may be removed: only those no sandbox has.
    static func removable(_ ids: Set<String>, in rows: [VolumeRow]) -> [VolumeRow] {
        rows.filter { ids.contains($0.id) && $0.isLeftOver }
    }

    static func title(_ rows: [VolumeRow]) -> String {
        "Remove \(rows.count) volume\(rows.count == 1 ? "" : "s") (\(TemplatesText.bytes(VolumeUsage.size(of: rows))))?"
    }

    static func message(_ rows: [VolumeRow]) -> String {
        var lines = rows.prefix(8).map { "\($0.volume.sandboxName): \($0.volume.path), \(size($0))" }
        if rows.count > 8 { lines.append("And \(rows.count - 8) more.") }
        lines.append("Their data is gone for good; a sandbox created again with the same name starts with an empty volume.")
        return lines.joined(separator: "\n")
    }
}
