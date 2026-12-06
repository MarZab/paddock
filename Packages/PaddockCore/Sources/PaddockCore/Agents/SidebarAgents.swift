import Foundation

/// One agent under its project in the sidebar (backlog doc UI, Sidebar agents; PAD-63, PAD-64): an
/// agent tab, a shell tab an agent runs in, or a session Paddock did not open. Display only.
public struct SidebarAgentRow: Sendable, Equatable, Identifiable {
    public enum Place: Sendable, Equatable {
        /// An agent tab (`sbx run`): always a row, whatever its agent reported.
        case agentTab
        /// A shell tab an agent was started in (the shell carries the tab's `PADDOCK_TAB`).
        case shellTab
        /// An agent this app left running (`LeftAgents`, PAD-153): its row opens its host tab.
        case leftRunning
        /// A login shell on this Mac (PAD-160): no agent, so no state; its row only opens the tab.
        case macTab
        /// A session in no open tab: started outside Paddock, or its tab is gone. Nothing to open.
        case elsewhere
    }

    /// The tab's UUID, or `session:` and the session for a row without a tab.
    public let id: String
    /// The tab to open; nil for `leftRunning` and `elsewhere`.
    public let tab: UUID?
    /// The host tab to open for `leftRunning` (`LeftAgents.hostTab`).
    public let hostTab: String?
    /// What the row says: the title the tab's program set (as the tab bar shows it), else the tab's
    /// own name, or the agent's name for a session in no tab.
    public let title: String
    /// The tab's own name ("agent 2", "shell"), for the tooltip; nil without a tab.
    public let tabName: String?
    public let place: Place
    public let mark: AgentTabMark
    /// When the agent's current state began, when it reported one.
    public let since: Date?
    /// What happened in a plain shell's tab (PAD-160); nil for every other row.
    public let note: Note?

    public enum Note: Sendable, Equatable {
        case bell(Int)
        case exited(Int32)
    }

    public init(id: String, tab: UUID?, hostTab: String? = nil, title: String, tabName: String? = nil, place: Place, mark: AgentTabMark,
                since: Date?, note: Note? = nil) {
        self.note = note
        self.id = id
        self.tab = tab
        self.hostTab = hostTab
        self.title = title
        self.tabName = tabName
        self.place = place
        self.mark = mark
        self.since = since
    }
}

public enum SidebarAgents {
    /// A session tab of the project, in the order its tab bars show them (left half first).
    public struct Tab: Sendable, Equatable {
        public let id: UUID
        /// The tab's own name ("agent 2").
        public let title: String
        /// The title its program set, as the tab bar shows it (sanitized there), when it set one.
        public let label: String?
        public let isAgent: Bool
        /// What names a shell tab whose program set no title: its directory ("paddock", "paddock 2").
        public let directoryLabel: String?
        /// The tab rang the bell while out of view, or its process ended (PAD-160): shown on a plain shell's row.
        public let bells: Int
        public let exitCode: Int32?
        /// A login shell on this Mac, not a session in the sandbox.
        public let isMac: Bool

        public init(id: UUID, title: String, label: String? = nil, directoryLabel: String? = nil, bells: Int = 0, exitCode: Int32? = nil, isAgent: Bool,
                    isMac: Bool = false) {
            self.bells = bells
            self.exitCode = exitCode
            self.isMac = isMac
            self.directoryLabel = directoryLabel.flatMap { $0.isEmpty ? nil : $0 }
            self.id = id
            self.title = title
            self.label = label.flatMap { $0.isEmpty ? nil : $0 }
            self.isAgent = isAgent
        }
    }

    /// A session in no open tab that has been idle this long is not shown: one whose agent died
    /// without saying so would otherwise stay (the kit's watcher ends those it can tell are gone).
    public static let idleElsewhereShownFor: TimeInterval = 3600

    /// The project's rows, in a stable order: its tabs in tab-bar order (every agent tab; a shell
    /// tab only while an agent in it reports), then the agents this app left running (`left`, as
    /// `LeftAgents.find` orders them), then the sessions started outside Paddock by session
    /// (`isShownElsewhere`).
    public static func rows(tabs: [Tab], marks: (UUID) -> AgentTabMark, states: AgentStates, left: [AgentState] = [],
                            now: Date) -> [SidebarAgentRow] {
        var rows: [SidebarAgentRow] = []
        for tab in tabs {
            let state = states.state(ofTab: tab.id)
            if tab.isMac {
                rows.append(SidebarAgentRow(id: tab.id.uuidString, tab: tab.id, title: tab.label ?? tab.directoryLabel ?? tab.title, tabName: tab.title,
                                            place: .macTab, mark: .none, since: nil, note: note(tab)))
            } else if tab.isAgent {
                rows.append(SidebarAgentRow(id: tab.id.uuidString, tab: tab.id, title: tab.label ?? tab.title, tabName: tab.title,
                                            place: .agentTab, mark: marks(tab.id), since: state?.time))
            } else if state == nil {
                // A shell in the sandbox with no agent in it (PAD-160): a plain row that opens the tab.
                rows.append(SidebarAgentRow(id: tab.id.uuidString, tab: tab.id, title: tab.label ?? tab.directoryLabel ?? tab.title, tabName: tab.title,
                                            place: .shellTab, mark: .none, since: nil, note: note(tab)))
            } else if let state {
                // The agent in a shell sets the shell's title too.
                rows.append(SidebarAgentRow(id: tab.id.uuidString, tab: tab.id, title: tab.label ?? "\(name(state.agent)) in \(tab.title)",
                                            tabName: tab.title, place: .shellTab, mark: marks(tab.id), since: state.time))
            }
        }
        for state in left {
            rows.append(SidebarAgentRow(id: "left:" + state.session, tab: nil, hostTab: LeftAgents.hostTab(state), title: name(state.agent),
                                        place: .leftRunning, mark: mark(state), since: state.time))
        }
        let elsewhere = states.sessions.values
            .filter(isShownElsewhere)
            .filter { state in !(AgentActivity(state.kind) == .none && now.timeIntervalSince(state.time) > idleElsewhereShownFor) }
            .sorted { $0.session < $1.session }
        for state in elsewhere {
            rows.append(SidebarAgentRow(id: "session:" + state.session, tab: nil, title: name(state.agent), place: .elsewhere,
                                        mark: mark(state), since: state.time))
        }
        return rows
    }

    /// What a plain shell's row says happened: its process ended (with its status), else it rang the bell.
    static func note(_ tab: Tab) -> SidebarAgentRow.Note? {
        if let code = tab.exitCode { return .exited(code) }
        return tab.bells > 0 ? .bell(tab.bells) : nil
    }

    /// A session's mark without a tab: what it says it does.
    public static func mark(_ state: AgentState) -> AgentTabMark {
        switch AgentActivity(state.kind) {
        case .working: .working
        case .waiting: .waiting
        case .none: .none
        }
    }

    /// Whether a session in no open tab gets a row: only one started outside Paddock (no tab) whose
    /// process the kit knows, so the watcher ends it when the agent goes. A session that names a tab
    /// Paddock no longer has (closed, or from an earlier launch) is not shown: Paddock opened it and
    /// it is gone from Paddock. Nor is one from a kit without the process (before PAD-64), which
    /// would stay for a day after its agent died.
    static func isShownElsewhere(_ state: AgentState) -> Bool {
        state.tab == nil && state.pid != nil
    }

    /// The agent's name for a row.
    public static func name(_ agent: AgentState.Agent?) -> String {
        switch agent {
        case .claude: "claude"
        case .opencode: "opencode"
        case nil: "agent"
        }
    }

    /// The row's state and how long it has been in it: "waits 3m", "working 40s", "done 12m", "idle".
    public static func stateText(_ row: SidebarAgentRow, now: Date) -> String {
        if row.place == .macTab { return "" }
        if row.place == .shellTab, row.since == nil { return "" }
        let time = row.since.map { " " + elapsed(now.timeIntervalSince($0)) } ?? ""
        switch row.mark {
        case .waiting: return "waits" + time
        case .working: return "working" + time
        case .finished: return "done" + time
        case .none: return "idle"
        }
    }

    /// The row's tooltip.
    public static func help(_ row: SidebarAgentRow, now: Date) -> String {
        let named = "\(row.title)\(row.tabName.map { $0 == row.title ? "" : " (\($0))" } ?? "")"
        switch row.note {
        case .bell: return "\(named) rang the bell while you were elsewhere"
        case .exited(let code): return "\(named) ended" + (code == 0 ? "" : " with status \(code)")
        case nil: break
        }
        if row.place == .macTab {
            return "\(named): a shell on this Mac, not in the sandbox"
        }
        if row.place == .shellTab, row.since == nil {
            return "\(row.title)\(row.tabName.map { $0 == row.title ? "" : " (\($0))" } ?? ""): a shell in the sandbox, no agent in it"
        }
        let state = switch row.mark {
        case .waiting: "waits for you"
        case .working: "is working"
        case .finished: "finished while you were elsewhere"
        case .none: "is idle"
        }
        let time = row.since.map { " (\(elapsed(now.timeIntervalSince($0))))" } ?? ""
        let place = switch row.place {
        case .agentTab, .shellTab, .macTab: ""
        case .leftRunning: "; left running in the sandbox by an earlier Paddock or a closed tab: open it to take it over or stop it"
        case .elsewhere: "; started outside Paddock or in a closed tab"
        }
        let tab = row.tabName.map { $0 == row.title ? "" : " (\($0))" } ?? ""
        return "\(row.title)\(tab) \(state)\(row.mark == .none ? "" : time)\(place)"
    }

    /// "40s", "3m", "2h", "1d": whole units, rounded down.
    public static func elapsed(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds))
        switch value {
        case ..<60: return "\(value)s"
        case ..<3600: return "\(value / 60)m"
        case ..<86_400: return "\(value / 3600)h"
        default: return "\(value / 86_400)d"
        }
    }
}
