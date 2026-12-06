import AppKit
import PaddockCore
import SwiftUI

extension PortRow.Kind {
    var title: String {
        switch self {
        case .published: "Published"
        case .hostService: "Host"
        }
    }
}

extension PortRow.State {
    var title: String {
        switch self {
        case .live: "in effect"
        case .notDenied: "not denied"
        case .inactive: "inactive until the sandbox starts"
        }
    }

    /// The operator has something to decide: a port to deny.
    var differs: Bool {
        switch self {
        case .notDenied: true
        case .live, .inactive: false
        }
    }

    var color: Color {
        switch self {
        case .live: .green
        case .notDenied: .red
        case .inactive: .secondary
        }
    }
}

extension PortRow {
    var hostText: String {
        // an inactive port may have no address or no host port yet: sbx chooses them when it binds it
        hostPort.map { "\(hostIP.isEmpty ? "loopback" : hostIP):\($0)" } ?? "-"
    }

    var mapping: Project.PortMapping? {
        guard let hostPort, let sandboxPort else { return nil }
        return .init(sandboxPort: sandboxPort, hostPort: hostPort)
    }
}

/// The actions that fit a row: open or copy a published URL, deny, or remove.
/// Takes the model directly: on macOS a Table's cells are hosted separately and do not reliably
/// get an `@Observable` object from the environment (reading it there crashed).
struct PortActions: View {
    let model: AppModel
    let row: PortRow

    var body: some View {
        HStack(spacing: 8) {
            if let url = row.url, row.state == .live {
                Button("Open", systemImage: "safari") { if let target = URL(string: url) { NSWorkspace.shared.open(target) } }
                    .help("Open \(url)")
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url, forType: .string)
                }
            }
            let project = model.project(named: row.sandbox)
            switch (row.kind, row.state) {
            case (.published, _):
                Button("Remove", systemImage: "trash") { model.unpublish(row) }
                    .help("Unpublish")
            case (.hostService, .notDenied):
                if let project {
                    Button("Deny", systemImage: "hand.raised") { model.denyReserved([row], on: project) }
                        .help("Deny \(row.missingDenies.joined(separator: ", ")) for this sandbox")
                }
            case (.hostService, _):
                if let project, let port = row.hostPort {
                    Button("Remove", systemImage: "trash") { model.removeHostService(port, from: project) }
                        .help("Deny it for the sandbox")
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}

struct StateLabelStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 6)).foregroundStyle(color)
            configuration.title
        }
    }
}

/// One project's ports in its Info tab, and Add.
struct ProjectPortsSections: View {
    @Environment(AppModel.self) private var model
    let project: Project
    @State private var adding = false

    init(project: Project) {
        self.project = project
    }

    var body: some View {
        // sbx's global rules are on the Network page and in the rules table below.
        let rows = model.portRows().filter { $0.sandbox == project.name }
        InfoCard("Ports", systemImage: "point.3.connected.trianglepath.dotted") {
            if rows.isEmpty {
                Text("None published or allowed").foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                HStack {
                    Text(row.kind == .published
                         ? "\(row.hostPort.map { "localhost:\($0)" } ?? "sandbox") → \(row.sandboxPort.map(String.init) ?? "-")"
                         : "\(row.label.map { "\($0) " } ?? "")host \(row.hostPort.map(String.init) ?? "-")")
                        .monospacedDigit()
                    if row.state != .live {
                        Text(row.state.title).font(.caption).foregroundStyle(row.state.color)
                    }
                    Spacer()
                    PortActions(model: model, row: row)
                }
                .padding(.horizontal, 4)
                .background(row.state.differs ? Color.orange.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 4))
            }
        } actions: {
            Button("Add...", systemImage: "plus") { adding = true }
                .help("Publish a sandbox port on this Mac, or let the sandbox reach a port on this Mac")
                .popover(isPresented: $adding, arrowEdge: .bottom) {
                    NewPortPopover(model: model, project: project) { adding = false }
                }
        }
    }
}

/// Publish a sandbox port on this Mac, or let the project's sandbox reach a port on this Mac: one row.
struct NewPortPopover: View {
    enum Direction: String, CaseIterable {
        case publish = "Publish"
        case allow = "Allow"
    }

    let model: AppModel
    let project: Project
    let done: () -> Void
    @State private var direction = Direction.publish
    @State private var port = ""
    /// The Mac's side of a published port; empty lets Paddock pick one from `ports.publishRange`.
    @State private var hostPort = ""

    init(model: AppModel, project: Project, done: @escaping () -> Void) {
        self.model = model
        self.project = project
        self.done = done
    }

    var body: some View {
        HStack(spacing: 8) {
            Picker("Direction", selection: $direction) {
                ForEach(Direction.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help(direction == .publish ? "Sandbox port to this Mac" : "Mac port to the sandbox")
            TextField(direction == .publish ? "Sandbox" : "Port", text: $port)
                .frame(width: 70)
                .onSubmit(add)
                .help(direction == .publish ? "The port in the sandbox" : "The port on this Mac")
            if direction == .publish {
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                TextField("Mac", text: $hostPort, prompt: Text("auto"))
                    .frame(width: 70)
                    .onSubmit(add)
                    .help("The port on this Mac; empty picks a free one from ports.publishRange")
            }
            Button("Add", action: add)
                .keyboardShortcut(.defaultAction)
                .disabled(!valid)
        }
        .padding(12)
    }

    /// The chosen host port: nil when empty, so Paddock picks one.
    private var chosenHostPort: Int?? {
        let text = hostPort.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return .some(nil) }
        return Int(text).map { .some($0) }
    }

    private var valid: Bool {
        Int(port) != nil && (direction == .allow || chosenHostPort != nil)
    }

    private func add() {
        guard valid, let number = Int(port) else { return }
        switch direction {
        case .publish: model.publish(sandboxPort: number, hostPort: chosenHostPort ?? nil, on: project)
        case .allow: model.addHostService(number, to: project)
        }
        done()
    }
}
