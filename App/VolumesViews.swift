import PaddockCore
import SwiftUI

/// The sidebar's System > Volumes page (backlog doc UI, Volumes; PAD-172): every volume sbx keeps,
/// in one table by kind: kit volumes (`volume@1`, which outlive their sandbox), each sandbox's Docker
/// volume, and the other volumes `sbx df` counts. Only kit volumes of removed sandboxes may be
/// removed, after a confirmation that lists them.
struct VolumesView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Set<String> = []
    @State private var sortOrder = [KeyPathComparator(\Row.group), KeyPathComparator(\Row.size, order: .reverse)]
    /// The volumes the operator asked to remove, waiting for the confirmation.
    @State private var toRemove: [VolumeRow] = []

    struct Row: Identifiable {
        let entry: VolumeRow
        let group: Int
        let sandbox: String
        let project: String
        let path: String
        let size: Int64
        let state: String

        var id: String { entry.id }

        init(_ entry: VolumeRow) {
            self.entry = entry
            group = VolumesText.group(entry)
            sandbox = entry.sandbox ?? ""
            project = entry.project ?? ""
            path = entry.kit?.path ?? ""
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
                    .help("Remove the selected kit volumes of removed sandboxes, and their data")
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.readVolumes() } }
            }
            .padding(12)
            Divider()
            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Kind", value: \.group) { row in
                    Text(VolumesText.kind(row.entry)).foregroundStyle(.secondary)
                        .help(VolumesText.kindHelp(row.entry))
                }
                .width(min: 80, ideal: 100)
                TableColumn("Sandbox", value: \.sandbox) { row in
                    Text(row.sandbox.isEmpty ? row.entry.name : row.sandbox)
                        .foregroundStyle(row.sandbox.isEmpty ? .secondary : .primary)
                        .lineLimit(1).truncationMode(.middle)
                        .help(row.entry.name)
                }
                .width(min: 120, ideal: 200)
                TableColumn("Project", value: \.project) { row in
                    Text(row.project).lineLimit(1)
                }
                .width(min: 80, ideal: 120)
                TableColumn("Path", value: \.path) { row in
                    Text(row.path).lineLimit(1).truncationMode(.middle).help(row.path)
                }
                .width(min: 120, ideal: 220)
                TableColumn("Size", value: \.size) { row in
                    Text(VolumesText.size(row.entry)).monospacedDigit()
                        .help(row.entry.kit.map(VolumesText.capacity) ?? "On disk, from sbx df")
                }
                .width(80)
                TableColumn("State", value: \.state) { row in
                    Text(row.state).foregroundStyle(row.entry.isLeftOver || row.entry.isDetached ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        .help(row.entry.isDetached ? "The sandbox's kits no longer declare this path. sbx keeps the volume, gives it back when a kit declares it again, and removes it only once the sandbox is removed" : "")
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
                    ContentUnavailableView("No volumes", systemImage: "externaldrive")
                }
            }
            Divider()
            Text("A kit volume outlives its sandbox: a sandbox created again with the same name and kit gets it, and its data, back. "
                 + "A sandbox's Docker volume goes with the sandbox. Paddock removes only kit volumes of removed sandboxes.")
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

/// Info's Volumes card (backlog doc UI, Project Info; PAD-172, PAD-173): the volumes of the
/// project's sandbox name, its Docker volume and kit volumes, the volumes its own kit declares that
/// the next recreate makes, Add Volume... (into the project's own kit), Remove from Kit, and Remove
/// for kit volumes of a removed sandbox. Shown when there is a volume or an own kit to add one to.
struct ProjectVolumesCard: View {
    @Environment(AppModel.self) private var model
    let project: Project
    @State private var toRemove: [VolumeRow] = []
    @State private var addsVolume = false
    /// A path to take out of the project's own kit, waiting for the confirmation.
    @State private var toUnlist: String?

    var body: some View {
        let rows = model.volumes(ofSandbox: project.name)
        let kitFile = model.ownKitFile(project)
        let declared = model.ownKitVolumes(project)
        let pending = declared.filter { want in !rows.contains { $0.kit?.path == want.path } }
        Group {
            if !rows.isEmpty || kitFile != nil {
                InfoCard("Volumes", systemImage: "externaldrive") {
                    if rows.isEmpty && pending.isEmpty {
                        Text("None. A volume keeps a folder of the sandbox across recreates.").foregroundStyle(.secondary)
                    }
                    CardFacts {
                        ForEach(rows) { row in
                            GridRow(alignment: .firstTextBaseline) {
                                Text(row.kit?.path ?? "Docker")
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                                    .help(VolumesText.kindHelp(row))
                                Text(VolumesText.size(row)).monospacedDigit()
                                    .help(row.kit.map(VolumesText.capacity) ?? "On disk, from sbx df")
                                Text(VolumesText.state(row))
                                    .foregroundStyle(row.isLeftOver || row.isDetached ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                                rowActions(row, declared: declared, kitFile: kitFile)
                            }
                        }
                        ForEach(pending, id: \.path) { want in
                            GridRow(alignment: .firstTextBaseline) {
                                Text(want.path).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                Text(Int64(want.size).map(TemplatesText.bytes) ?? "512 MiB").monospacedDigit().foregroundStyle(.secondary)
                                    .help("What the kit asks for")
                                Text("at the next create").foregroundStyle(.orange)
                                    .help("The project's kit declares it; sbx makes it when the sandbox is created or recreated")
                                Button("Remove from Kit", systemImage: "minus.circle") { toUnlist = want.path }
                                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                                    .help("Take it out of the project's kit again")
                            }
                        }
                    }
                } actions: {
                    let leftOver = rows.filter(\.isLeftOver)
                    if leftOver.count > 1 {
                        Button("Remove All", systemImage: "trash") { toRemove = leftOver }
                            .help("Remove the kit volumes no sandbox has")
                    }
                    Button("Add Volume...", systemImage: "plus") { addsVolume = true }
                        .disabled(kitFile == nil)
                        .help(kitFile == nil ? "The project needs a kit of its own: Create... sbxenv.yaml on the Folders card"
                                             : "Add a volume to the project's kit; the next recreate makes it")
                    Button("Open in Volumes", systemImage: "arrow.right.circle") { model.showVolumes() }
                        .help("Every volume sbx keeps, on the Volumes page")
                }
            }
        }
        // read with the card, and again when the sandbox comes or goes
        .task(id: model.state(of: project) == nil) { await model.readVolumes() }
        .sheet(isPresented: $addsVolume) {
            AddVolumeSheet(project: project, kitFile: kitFile.map { relative($0) } ?? "", taken: model.takenVolumePaths(project)) { volume in
                addsVolume = false
                model.addVolume(volume, to: project)
            }
        }
        .confirmationDialog("Remove \(toUnlist ?? "the volume") from the kit?",
                            isPresented: Binding(get: { toUnlist != nil }, set: { if !$0 { toUnlist = nil } })) {
            Button("Remove from Kit", role: .destructive) {
                if let path = toUnlist { model.removeVolumeFromKit(path, of: project) }
                toUnlist = nil
            }
        } message: {
            Text("Paddock edits \(kitFile.map { relative($0) } ?? "the project's kit"); confirm the change next. "
                 + "sbx keeps the volume and its data: Recreate can remove it, or it goes once the sandbox is removed and you remove it.")
        }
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

    @ViewBuilder
    private func rowActions(_ row: VolumeRow, declared: [KitVolumes.Declared], kitFile: String?) -> some View {
        if row.isLeftOver {
            Button("Remove", systemImage: "trash") { toRemove = [row] }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("Remove this volume and its data")
        } else if let kit = row.kit, kitFile != nil, !row.isDetached, declared.contains(where: { $0.path == kit.path }) {
            Button("Remove from Kit", systemImage: "minus.circle") { toUnlist = kit.path }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("Take it out of the project's kit; its data stays until removed")
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }

    private func relative(_ file: String) -> String {
        let folder = FolderPolicy.canonical(project.folder) + "/"
        return file.hasPrefix(folder) ? String(file.dropFirst(folder.count)) : file
    }
}

/// Add Volume... (PAD-173): a path in the sandbox, a size, and a mode, checked as typed
/// (`KitFileEdit.validated`), written into the project's own kit.
struct AddVolumeSheet: View {
    let project: Project
    /// The kit file, relative to the project folder.
    let kitFile: String
    let taken: [String]
    let add: (KitFileEdit.Volume) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var path = "/home/agent/"
    @State private var size = "512"
    @State private var mode = ""

    var body: some View {
        let checked = check
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Volume to \(project.name)").font(.headline)
            Form {
                TextField("Path in the sandbox", text: $path, prompt: Text("/home/agent/.cache"))
                TextField("Size (MiB)", text: $size)
                TextField("Mode (optional)", text: $mode, prompt: Text("0700"))
            }
            if let problem = checked.problem {
                Text(problem).foregroundStyle(.orange).font(.callout)
            }
            Text("Paddock adds volume@1 to \(kitFile); you confirm the kit next, and the next recreate makes the volume. "
                 + "It keeps that folder's data across recreates. Its size and mode cannot change later without emptying it.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add to Kit") {
                    if let volume = checked.volume { add(volume) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(checked.volume == nil)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    /// The volume as typed, or why not.
    private var check: (volume: KitFileEdit.Volume?, problem: String?) {
        do {
            return (try KitFileEdit.validated(path: path, sizeMiB: size, mode: mode, taken: taken), nil)
        } catch {
            return (nil, error.description)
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

    /// The table's order: kit volumes, then Docker volumes, then the rest.
    static func group(_ row: VolumeRow) -> Int {
        switch row.kind {
        case .kit: 0
        case .sandboxDocker: 1
        case .other: 2
        }
    }

    static func kind(_ row: VolumeRow) -> String {
        switch row.kind {
        case .kit: "Kit"
        case .sandboxDocker: "Docker"
        case .other: "Other"
        }
    }

    static func kindHelp(_ row: VolumeRow) -> String {
        switch row.kind {
        case .kit: "A kit's volume (volume@1): kept after the sandbox is removed, until removed itself"
        case .sandboxDocker: "The sandbox's Docker data: removed with the sandbox"
        case .other: "A volume sbx keeps that sbx volume ls does not list; Paddock does not remove it"
        }
    }

    static func state(_ row: VolumeRow) -> String {
        switch row.kind {
        case .kit: row.isLeftOver ? "sandbox removed" : row.isDetached ? "not in the kit" : "in use"
        case .sandboxDocker, .other: row.inUse ? "in use" : "unused"
        }
    }

    /// On disk, from sbx df.
    static func size(_ row: VolumeRow) -> String {
        row.diskSize.map(TemplatesText.bytes) ?? "unknown"
    }

    /// What the kit asked for.
    static func capacity(_ volume: SbxVolume) -> String {
        var text: String
        if let capacity = volume.capacity {
            text = "up to \(TemplatesText.bytes(capacity))"
        } else if volume.size.isEmpty {
            text = "sbx's default size (512 MiB)"
        } else {
            text = "size \(volume.size)"
        }
        if !volume.mode.isEmpty { text += ", mode \(volume.mode)" }
        return text
    }

    /// The chosen volumes that may be removed: only kit volumes no sandbox has.
    static func removable(_ ids: Set<String>, in rows: [VolumeRow]) -> [VolumeRow] {
        rows.filter { ids.contains($0.id) && $0.isLeftOver }
    }

    static func title(_ rows: [VolumeRow]) -> String {
        "Remove \(rows.count) volume\(rows.count == 1 ? "" : "s") (\(TemplatesText.bytes(VolumeUsage.size(of: rows))))?"
    }

    static func message(_ rows: [VolumeRow]) -> String {
        var lines = rows.prefix(8).map { "\($0.sandbox ?? $0.name): \($0.kit?.path ?? ""), \(size($0))" }
        if rows.count > 8 { lines.append("And \(rows.count - 8) more.") }
        lines.append("Their data is gone for good; a sandbox created again with the same name starts with an empty volume.")
        return lines.joined(separator: "\n")
    }
}
