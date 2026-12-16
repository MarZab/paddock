import Foundation
import Testing
@testable import PaddockCore

@Suite("SbxService")
struct SbxServiceTests {
    let sbx = URL(fileURLWithPath: "/opt/homebrew/bin/sbx")

    @Test func versionGateAcceptsFixture() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["version", "--json"], with: try Fixture.sbxVersion())
        let version = try await SbxService(runner: runner, sbx: sbx).checkedVersion()
        #expect(version.client.version == "v0.57.0")
    }

    // MARK: - sbx diagnose (PAD-166)

    @Test func diagnosisDecodesAndPutsWhatNeedsALookFirst() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["diagnose", "--json"], with: try Fixture.data("sbx", "diagnose.json"))
        let report = try await SbxService(runner: runner, sbx: sbx).diagnose()
        #expect(report.checks.count == 20 && Set(report.checks.map(\.id)).count == 20)
        #expect(report.summary == .init(pass: 16, warn: 1, fail: 0, skip: 3))
        #expect(report.sorted.first?.id == "host-processes" && report.sorted.first?.status == .warn)
        #expect(report.sorted.last?.status == .skip)
        #expect(report.checks.first { $0.id == "disk-space" }?.detail.contains("free of") == true)
        // within a status, sbx's order
        #expect(report.sorted.filter { $0.status == .pass }.map(\.id) == report.checks.filter { $0.status == .pass }.map(\.id))
    }

    /// sbx 0.56 added a check for running as root (PAD-168); 0.57's report has it, all passed.
    @Test func diagnosis057HasTheRootCheck() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["diagnose", "--json"], with: try Fixture.data("sbx", "diagnose-0.57.json"))
        let report = try await SbxService(runner: runner, sbx: sbx).diagnose()
        #expect(report.checks.count == 21 && report.checks.contains { $0.id == "root-user" && $0.status == .pass })
        #expect(report.summary == .init(pass: 18, warn: 0, fail: 0, skip: 3))
        #expect(report.sorted.last?.status == .skip)
    }

    @Test func aDiagnosisWithAFailedCheckIsReadWhateverTheExitCode() async throws {
        let json = #"{"version":"1.1","checks":[{"id":"daemon","name":"Daemon","status":"fail","message":"not running","detail":"","hint":"run sbx daemon start"},{"id":"new","name":"New","status":"unsure","message":"","detail":"","hint":""}],"summary":{"pass":0,"warn":0,"fail":1,"skip":0}}"#
        let runner = FakeRunner()
        runner.respond(to: ["diagnose", "--json"], with: Data(json.utf8), exitCode: 1, stderr: "1 check failed")
        let report = try await SbxService(runner: runner, sbx: sbx).diagnose()
        #expect(report.sorted.map(\.status) == [.fail, .other("unsure")])
        #expect(report.sorted[0].hint == "run sbx daemon start")
    }

    @Test func aDiagnoseErrorWithoutAReportIsTheError() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["diagnose", "--json"], with: Data(), exitCode: 1, stderr: "unknown command")
        await #expect(throws: SbxError.self) { try await SbxService(runner: runner, sbx: self.sbx).diagnose() }
    }

    /// 0.55 is too old since PAD-168: 0.55.0 and 0.55.1 can remove sandboxes at a daemon restart.
    @Test(arguments: [("version.json", "v0.49.2"), ("version-0.51.json", "v0.51.0"), ("version-0.55.json", "v0.55.0")])
    func versionGateRejectsOldSbx(fixture: String, found: String) async throws {
        let runner = FakeRunner()
        runner.respond(to: ["version", "--json"], with: try Fixture.data("sbx", fixture))
        await #expect(throws: SbxError.versionTooOld(found: found, minimum: SbxService.minimumVersion)) {
            try await SbxService(runner: runner, sbx: sbx).checkedVersion()
        }
    }

    @Test func versionGateAcceptsLaterVersions() async throws {
        for text in ["v0.56.0", "v0.57.0", "v1.0.0"] {
            let runner = FakeRunner()
            runner.respond(to: ["version", "--json"], with: try Fixture.sbxVersion(text))
            #expect(try await SbxService(runner: runner, sbx: sbx).checkedVersion().client.version == text)
        }
    }

    @Test func versionGateRejectsStoppedDaemon() async throws {
        let stopped = String(decoding: try Fixture.sbxVersion(), as: UTF8.self)
            .replacingOccurrences(of: "\"running\"", with: "\"stopped\"")
        let runner = FakeRunner()
        runner.respond(to: ["version", "--json"], with: Data(stopped.utf8))
        await #expect(throws: SbxError.daemonNotRunning(state: "stopped")) {
            try await SbxService(runner: runner, sbx: sbx).checkedVersion()
        }
    }

    @Test func usesJSONFlags() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["ls", "--json"], with: try Fixture.data("sbx", "ls.json"))
        runner.respond(to: ["policy", "ls", "m0-claude", "--json"], with: try Fixture.data("sbx", "policy-ls-sandbox.json"))
        runner.respond(to: ["daemon", "status", "--format", "json"], with: try Fixture.data("sbx", "daemon-status.json"))
        runner.respond(to: ["policy", "log", "--json"], with: try Fixture.data("sbx", "policy-log.json"))
        let service = SbxService(runner: runner, sbx: sbx)
        _ = try await service.sandboxes()
        _ = try await service.policies(sandbox: "m0-claude")
        _ = try await service.daemonStatus()
        _ = try await service.policyLog()
        #expect(runner.calls.allSatisfy { $0.contains("--json") || $0.suffix(2) == ["--format", "json"] })
    }

    @Test func failedCommandSurfacesStderr() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["ls", "--json"], with: Data(), exitCode: 1, stderr: "daemon unreachable")
        await #expect(throws: SbxError.commandFailed(arguments: ["ls", "--json"], exitCode: 1, stderr: "daemon unreachable")) {
            try await SbxService(runner: runner, sbx: sbx).sandboxes()
        }
    }

    @Test func failedCommandAddsTheTailOfStdout() async throws {
        let runner = FakeRunner()
        let lines = (1...50).map { "hook line \($0)" }.joined(separator: "\n")
        runner.respond(to: ["env", "create"], with: Data(lines.utf8), exitCode: 1, stderr: "error: failed to apply kit")
        do {
            try await SbxService(runner: runner, sbx: sbx).perform(["env", "create"])
            Issue.record("expected a failure")
        } catch let SbxError.commandFailed(_, _, text) {
            #expect(text.hasPrefix("error: failed to apply kit\noutput:\n"))
            #expect(text.contains("hook line 50") && text.contains("hook line 11") && !text.contains("hook line 10\n"))
        }
    }

    @Test func tableOutputIsADecodingError() async throws {
        let runner = FakeRunner()
        runner.respond(to: ["ls", "--json"], with: Data("NAME  STATUS\nfoo   running\n".utf8))
        do {
            _ = try await SbxService(runner: runner, sbx: sbx).sandboxes()
            Issue.record("expected a decoding error")
        } catch let error as SbxError {
            guard case .decodingFailed = error else {
                Issue.record("unexpected error \(error)")
                return
            }
        }
    }
}
