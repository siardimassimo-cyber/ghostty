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
