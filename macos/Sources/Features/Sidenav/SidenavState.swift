import AppKit
import SwiftUI

struct SidenavExtension: Identifiable {
    let id: String
    let title: String
    let view: (BaseTerminalController?) -> AnyView
}

final class SidenavState: ObservableObject {
    static let shared = SidenavState()

    /// Panes shown as sidenav tabs after the built-in "Tabs" pane. Append to add features.
    static var extensions: [SidenavExtension] = [.gitStatus]

    static let minWidth: CGFloat = 180
    static let maxWidth: CGFloat = 360

    private static let collapsedKey = "SidenavIsCollapsed"
    private static let widthKey = "SidenavWidth"

    @Published var isCollapsed: Bool = UserDefaults.ghostty.bool(forKey: collapsedKey) {
        didSet { UserDefaults.ghostty.set(isCollapsed, forKey: Self.collapsedKey) }
    }

    @Published var width: CGFloat = {
        let saved = UserDefaults.ghostty.double(forKey: widthKey)
        return saved > 0 ? min(max(saved, minWidth), maxWidth) : 220
    }() {
        didSet { UserDefaults.ghostty.set(Double(width), forKey: Self.widthKey) }
    }

    static let tabsPane = "tabs"

    /// Shared so switching native tabs, which are separate windows, keeps the selected pane.
    @Published var pane = tabsPane

    enum ClaudeStatus: String, Comparable {
        case idle, running, waiting

        var color: Color {
            switch self {
            case .idle: .yellow
            case .running: .green
            case .waiting: .red
            }
        }

        var label: String {
            switch self {
            case .idle: "Claude idle"
            case .running: "Claude running"
            case .waiting: "Claude needs input"
            }
        }

        private var rank: Int {
            switch self {
            case .idle: 0
            case .running: 1
            case .waiting: 2
            }
        }

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
    }

    /// Claude Code state per surface, fed by `SidenavHookServer`. Stale ids of closed panes are
    /// harmless: lookups only walk the live surface tree.
    private(set) var claudeSessions: [UUID: (status: ClaudeStatus, pid: Int32?)] = [:]

    func setClaudeStatus(_ status: ClaudeStatus?, surface: UUID, pid: Int32?) {
        claudeSessions[surface] = status.map { ($0, pid) }
        refresh()
    }

    func clearClaudeStatus(pid: Int32) {
        claudeSessions = claudeSessions.filter { $0.value.pid != pid }
        refresh()
    }

    /// The most urgent status among the given surfaces, so a split still shows on its tab.
    func claudeStatus(for surfaces: some Sequence<UUID>) -> ClaudeStatus? {
        surfaces.compactMap { claudeSessions[$0]?.status }.max()
    }

    private var refreshPending = false

    /// Coalesces tab, title, pwd and bell changes into one sidenav redraw per runloop turn.
    func refresh() {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            refreshPending = false
            objectWillChange.send()
        }
    }
}
