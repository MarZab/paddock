import PaddockCore
import SwiftUI

/// The Diagnose page, opened from the System menu's Diagnose sbx (backlog doc UI, Diagnose): `sbx diagnose`'s checks of sbx's
/// own installation in a table, the failed and warned ones first. Read-only: Paddock runs the
/// checks and shows them, and never uploads a report.
struct DiagnoseView: View {
    @Environment(AppModel.self) private var model
    @State private var report: SbxDiagnosis?
    /// Why sbx gave no report; nil while there is one or it is being read.
    @State private var failure: String?
    @State private var isRunning = false
    @State private var selection: String?

    var body: some View {
        let checks = report?.sorted ?? []
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if let report {
                    Label(DiagnoseText.summary(report.summary), systemImage: DiagnoseText.symbol(report.summary))
                        .foregroundStyle(DiagnoseText.color(report.summary))
                } else if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .help(failure)
                }
                Spacer()
                if isRunning { ProgressView().controlSize(.small) }
                Button("Run Again", systemImage: "arrow.clockwise") { Task { await run() } }
                    .disabled(isRunning)
            }
            .padding(12)
            Divider()
            Table(checks, selection: $selection) {
                TableColumn("") { check in
                    Image(systemName: DiagnoseText.symbol(check.status))
                        .foregroundStyle(DiagnoseText.color(check.status))
                        .help(check.statusText)
                }
                .width(22)
                TableColumn("Check") { check in
                    Text(check.name).lineLimit(1).help(check.id)
                }
                .width(min: 120, ideal: 180)
                TableColumn("Result") { check in
                    Text(check.message).lineLimit(1).help(check.message)
                }
                .width(min: 140, ideal: 260)
                TableColumn("Detail") { check in
                    Text(DiagnoseText.detail(check)).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        .help(DiagnoseText.detail(check))
                }
            }
            .overlay {
                if report == nil, failure == nil {
                    ProgressView("Running sbx diagnose")
                }
            }
            if let chosen = checks.first(where: { $0.id == selection }), !DiagnoseText.detail(chosen).isEmpty {
                Divider()
                ScrollView {
                    Text(DiagnoseText.detail(chosen))
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(maxHeight: 120)
            }
            Divider()
            Text("sbx's own checks of its installation (sbx diagnose). Paddock only reads them; its own checks are behind the status button.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
        }
        .task { await run() }
    }

    private func run() async {
        isRunning = true
        defer { isRunning = false }
        do {
            report = try await model.runner().diagnosis()
            failure = nil
        } catch {
            report = nil
            failure = "sbx diagnose gave no report: \(String(describing: error))"
        }
    }
}

/// The words and marks for the Diagnose page. Outside the view, so building them needs no actor.
enum DiagnoseText {
    static func summary(_ summary: SbxDiagnosis.Summary) -> String {
        var parts = ["\(summary.pass) passed"]
        if summary.fail > 0 { parts.insert("\(summary.fail) failed", at: 0) }
        if summary.warn > 0 { parts.append("\(summary.warn) with a warning") }
        if summary.skip > 0 { parts.append("\(summary.skip) skipped") }
        return parts.joined(separator: ", ")
    }

    static func symbol(_ summary: SbxDiagnosis.Summary) -> String {
        summary.fail > 0 ? "xmark.circle.fill" : summary.warn > 0 ? "exclamationmark.circle.fill" : "checkmark.circle"
    }

    static func color(_ summary: SbxDiagnosis.Summary) -> Color {
        summary.fail > 0 ? .red : summary.warn > 0 ? .orange : .secondary
    }

    static func symbol(_ status: SbxDiagnosis.Check.Status) -> String {
        switch status {
        case .pass: "checkmark.circle"
        case .warn: "exclamationmark.circle.fill"
        case .fail: "xmark.circle.fill"
        case .skip: "minus.circle"
        case .other: "questionmark.circle"
        }
    }

    static func color(_ status: SbxDiagnosis.Check.Status) -> Color {
        switch status {
        case .pass: .green
        case .warn: .orange
        case .fail: .red
        case .skip, .other: .secondary
        }
    }

    /// What to do first, then what sbx found.
    static func detail(_ check: SbxDiagnosis.Check) -> String {
        [check.hint, check.detail].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
