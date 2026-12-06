import AppKit
import PaddockCore
import SwiftUI

/// The kits paddock.yaml offers for an agent, each with a checkbox (backlog doc Kits). Selecting a
/// kit selects what it needs; unselecting one unselects what builds on it. The kit field adds to
/// paddock.yaml; a project's own kits have a field of their own in Edit Kits (`KitsSheet`).
struct KitPicker: View {
    @Environment(AppModel.self) private var model
    let app: AppConfig
    let agent: AppConfig.Agent?
    @Binding var selection: [String]

    var body: some View {
        ForEach(offered, id: \.self) { name in
            if let kit = app.kit(named: name) {
                Toggle(isOn: Binding(get: { selection.contains(name) }, set: { set(name, $0) })) {
                    label(kit.version.map { "\(name) \($0)" } ?? name, summary: kit.summary, source: kit.sourceDescription, needs: kit.needs)
                }
                if let update = model.kitUpdates[name] {
                    KitUpdateRow(update: update)
                }
            }
        }
        HStack {
            TextField("Add a kit", text: $newKit, prompt: Text("mise, or docker.io/acme/tools-kit@sha256:..."))
                .onSubmit(addKit)
            Button("Add", action: addKit)
                .disabled(newKit.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .help(addHelp)
        // Whenever the picker shows, or paddock.yaml's kits change (KitUpdateCheck caches).
        .task(id: app.kits.map { "\($0.key)=\($0.value.sourceDescription)" }.sorted()) { await model.checkKitUpdates() }
        if let addProblem {
            Text(addProblem).font(.callout).foregroundStyle(.red)
        }
    }

    @State private var newKit = ""
    @State private var addProblem: String?

    private let addHelp = "An sbx kit's name from docker/sbx-kits-contrib, or anything sbx create --kit takes. It goes into paddock.yaml and is selected."

    private func addKit() {
        do {
            set(try model.addKit(newKit), true)
            newKit = ""
            addProblem = nil
        } catch {
            addProblem = String(describing: error)
        }
    }

    /// Paddock's own kits first, then the others by name. A retired default the project still has
    /// is listed too, so it can be unselected.
    private var offered: [String] {
        let retired = selection.filter { app.kits[$0] == nil }.compactMap { name in app.kit(named: name).map { (key: name, value: $0) } }
        return (app.kits.map { (key: $0.key, value: $0.value) } + retired)
            .filter { agent.map($0.value.isOffered(for:)) ?? true }
            .sorted { a, b in
                let builtinA = if case .builtin = a.value.source { true } else { false }
                let builtinB = if case .builtin = b.value.source { true } else { false }
                return builtinA != builtinB ? builtinA : a.key < b.key
            }
            .map(\.key)
    }

    private func set(_ name: String, _ selected: Bool) {
        selection = selected ? KitSelection.withNeeds(selection + [name], app: app).sorted()
            : KitSelection.removing(name, from: selection, app: app)
    }

    private func label(_ name: String, summary: String, source: String, needs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            if !summary.isEmpty {
                Text(summary).font(.callout).foregroundStyle(.secondary)
            }
            Text(needs.isEmpty ? source : "\(source), needs \(needs.joined(separator: ", "))")
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(source)
        }
    }
}

/// A pinned kit's newer build under its checkbox (backlog doc Kits, Newer builds): Copy puts the
/// paddock.yaml lines on the pasteboard, Use writes them (an operator action; a hand-written
/// entry is left to the operator).
private struct KitUpdateRow: View {
    @Environment(AppModel.self) private var model
    let update: KitUpdate
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(update.isRebuild ? "\(update.version) has a newer build" : "\(update.version) is available (pinned \(update.current))",
                      systemImage: "arrow.up.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help(update.reference)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(update.yaml, forType: .string)
                }
                .help("Copies the paddock.yaml lines for this build")
                Button("Use") {
                    do {
                        try model.useKitUpdate(update)
                        problem = nil
                    } catch {
                        problem = String(describing: error)
                    }
                }
                .help("Sets this kit's source in paddock.yaml; sandboxes with the kit then show recreate")
            }
            if let problem {
                Text(problem).font(.callout).foregroundStyle(.red)
            }
        }
        .padding(.leading, 20)
    }
}

/// What the kit sections say about kits in general, under the picker.
struct KitsFootnote: View {
    var body: some View {
        Text("""
            Kits install in the sandbox when it is created and add their own network rules ("kit" on the \
            Network page). Kits you add here go into paddock.yaml.
            """)
    }
}

/// Changes an existing project's kits (from its Info tab). sbx applies kits only at create, so an
/// existing sandbox shows "recreate" under Needs attention afterwards.
struct KitsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: Project
    @State private var selection: [String] = []
    /// The project's sbxenv.yaml kits as the file has them, and as the operator set them here.
    @State private var entries: [ProjectKitFile.Entry] = []
    @State private var enabled: [String: Bool] = [:]
    /// Kits to upgrade on Save: source to reference.
    @State private var upgrades: [String: String] = [:]
    /// Kits to add to sbxenv.yaml on Save.
    @State private var added: [String] = []
    @State private var newProjectKit = ""
    @State private var problem: String?

    var body: some View {
        let agent = model.appConfig.agents[project.agent]
        VStack(spacing: 0) {
            Form {
                // The project's own kits first: they win over Paddock's of the same image.
                if model.environment(of: project) != nil {
                    Section {
                        ForEach(entries, id: \.source) { entry in
                            projectKit(entry)
                        }
                        ForEach(added, id: \.self) { source in
                            HStack {
                                kitLabel(source, detail: "added on Save")
                                Spacer()
                                Button("Remove") { added.removeAll { $0 == source } }
                            }
                        }
                        HStack {
                            TextField("Add a kit", text: $newProjectKit, prompt: Text("mise, or ./tools/sandbox/my-kit"))
                                .onSubmit(addProjectKit)
                            Button("Add", action: addProjectKit)
                                .disabled(newProjectKit.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        .help("An sbx kit's name from docker/sbx-kits-contrib (or a docker.io/sbx/ reference), or a kit folder in the project")
                    } header: {
                        Text("Project").font(.title3.bold())
                    } footer: {
                        Text("In sbxenv.yaml. Off comments a kit out. These win over Paddock's.")
                    }
                }
                Section {
                    KitPicker(app: model.appConfig, agent: agent, selection: $selection)
                } header: {
                    Text("Paddock").font(.title3.bold())
                } footer: {
                    Text("In paddock.yaml, for every project.")
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if let problem {
                    Text(problem).font(.callout).foregroundStyle(.red).lineLimit(2)
                } else if model.state(of: project) != nil {
                    Text("Takes effect when the sandbox is recreated.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        try model.changeProjectKits(fileChanges, for: project)
                        if selection.sorted() != project.chosenKits(model.appConfig).sorted() {
                            model.setKits(selection, for: project)
                        }
                        dismiss()
                    } catch {
                        problem = String(describing: error)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection.sorted() == project.chosenKits(model.appConfig).sorted() && fileChanges.isEmpty)
            }
            .padding(12)
        }
        .frame(width: 540, height: 560)
        .onAppear {
            selection = project.chosenKits(model.appConfig)
            entries = model.projectKitEntries(project)
            enabled = Dictionary(entries.map { ($0.source, $0.enabled) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// The project's kit field: a catalog kit or a folder in the project, added on Save.
    private func addProjectKit() {
        guard let reference = ProjectKitFile.projectReference(newProjectKit) else {
            problem = "The project takes sbx's kits (a name or docker.io/sbx/...) or a folder in it (./...); add other kits under Paddock"
            return
        }
        if entries.contains(where: { $0.source == reference }) {
            enabled[reference] = true
        } else if !added.contains(reference) {
            added.append(reference)
        }
        newProjectKit = ""
        problem = nil
    }

    private func kitLabel(_ source: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(KitVersion.shortName(of: source))
            Text("\(source), \(detail)")
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(source)
        }
    }

    /// What Save changes in sbxenv.yaml: kits added, kits turned on or off, then upgrades of kits left on.
    private var fileChanges: [ProjectKitFile.Change] {
        var changes: [ProjectKitFile.Change] = added.map { .add($0) }
        for entry in entries {
            let on = enabled[entry.source] ?? entry.enabled
            if on != entry.enabled { changes.append(on ? .enable(entry.source) : .disable(entry.source)) }
        }
        for entry in entries where enabled[entry.source] ?? entry.enabled {
            if let reference = upgrades[entry.source] { changes.append(.replace(entry.source, with: reference)) }
        }
        return changes
    }

    /// A project kit's checkbox, with its versions as the Kits card shows them and an Upgrade
    /// button when Docker Hub has a newer build.
    private func projectKit(_ entry: ProjectKitFile.Entry) -> some View {
        let isOn = Binding(get: { enabled[entry.source] ?? entry.enabled }, set: { enabled[entry.source] = $0 })
        let version = model.environment(of: project).flatMap { environment in
            project.environmentKitVersions(environment.kits).first { $0.kit == entry.source }
        }
        let update = entry.enabled ? model.environmentKitUpdates[entry.source] : nil
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(KitVersion.shortName(of: entry.source))
                    Text([entry.source, version?.columns().asks].compactMap { $0 }.joined(separator: ", "))
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(entry.source)
                }
            }
            if let update, isOn.wrappedValue {
                HStack {
                    if let chosen = upgrades[entry.source] {
                        Label("Upgrades to \(update.version) on Save", systemImage: "arrow.up.circle.fill")
                            .font(.callout)
                            .help(chosen)
                        Spacer()
                        Button("Keep \(update.current)") { upgrades[entry.source] = nil }
                    } else {
                        Label(update.isRebuild ? "\(update.version) has a newer build" : "\(update.version) is available", systemImage: "arrow.up.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .help(update.reference)
                        Spacer()
                        Button("Upgrade") { upgrades[entry.source] = update.reference }
                    }
                }
                .padding(.leading, 20)
            }
        }
    }
}
