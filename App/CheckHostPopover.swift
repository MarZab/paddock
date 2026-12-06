import PaddockCore
import SwiftUI

/// The Network page's Check Host popover (backlog doc UI, Network; PAD-167): what sbx's own
/// authorizer decides for a host the operator types, for every sandbox or one, with the rule that
/// allows it or sbx's reason (`sbx policy check network`). It only asks; nothing changes.
struct CheckHostPopover: View {
    let model: AppModel
    /// The sandboxes to choose from.
    let sandboxes: [String]
    /// Nil for every sandbox (sbx's global rules).
    @State private var scope: String?
    @State private var host = ""
    @State private var answer: SbxPolicyCheck?
    /// Why there is no answer: what is wrong with the host, or sbx's error.
    @State private var problem: String?
    @State private var isChecking = false

    init(model: AppModel, sandboxes: [String], scope: String?) {
        self.model = model
        self.sandboxes = sandboxes
        _scope = State(initialValue: scope)
    }

    var body: some View {
        let empty = host.trimmingCharacters(in: .whitespaces).isEmpty
        VStack(alignment: .leading, spacing: 8) {
            Text("Check a host").font(.headline)
            Picker("For", selection: $scope) {
                Text("Every sandbox").tag(String?.none)
                Divider()
                ForEach(sandboxes, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .fixedSize()
            HStack(spacing: 8) {
                TextField("Host", text: $host, prompt: Text("api.example.com, host:port, or a URL"))
                    .frame(width: 260)
                    .onSubmit(check)
                Button("Check", action: check)
                    .keyboardShortcut(.defaultAction)
                    .disabled(empty || isChecking)
            }
            if let answer {
                Label(CheckHostText.verdict(answer), systemImage: answer.allowed ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(answer.allowed ? Color.green : Color.red)
                Text(CheckHostText.explanation(answer))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 340, alignment: .leading)
        .padding(12)
    }

    private func check() {
        let text = host
        let sandbox = scope
        guard !isChecking else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            do {
                answer = try await model.runner().checkNetwork(text, sandbox: sandbox)
                problem = nil
            } catch let error as PolicyCheckTarget.Problem {
                answer = nil
                problem = "Not checked: \(error.description)."
            } catch {
                answer = nil
                problem = "sbx gave no answer: \(String(describing: error))"
            }
        }
    }
}

/// The words for a policy check. Outside the view, so building them needs no actor.
enum CheckHostText {
    static func verdict(_ answer: SbxPolicyCheck) -> String {
        "\(answer.target) is \(answer.allowed ? "allowed" : "blocked")"
    }

    /// The rule or sbx's reason, and for whom sbx decided.
    static func explanation(_ answer: SbxPolicyCheck) -> String {
        let whom = answer.sandbox.map { "for sandbox \($0)" } ?? "for every sandbox (sbx's global rules)"
        if answer.allowed {
            return (answer.rule.map { "Rule \($0) allows it" } ?? "sbx names no rule") + ", \(whom)."
        }
        return (answer.reason ?? "sbx gives no reason") + ", \(whom)."
    }
}
