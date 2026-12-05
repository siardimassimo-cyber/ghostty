import AppKit
import SwiftUI

struct SidenavView: View {
    @ObservedObject var state: SidenavState
    let window: () -> NSWindow?

    private var controllers: [TerminalController] {
        guard let window = window() else { return [] }
        return (window.tabbedWindows ?? [window]).compactMap { $0.windowController as? TerminalController }
    }

    private var current: TerminalController? {
        window()?.windowController as? TerminalController
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if SidenavState.extensions.isEmpty {
                    Text("Ghostty")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Sidenav Pane", selection: $state.pane) {
                        Text("Paths").tag(SidenavState.tabsPane)
                        ForEach(SidenavState.extensions) { Text($0.title).tag($0.id) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                Spacer()
                Button { current?.newTab(nil) } label: {
                    Image(systemName: "plus")
                }
                .help("New Section")
                .accessibilityLabel("New Section")
                Button { state.isCollapsed = true } label: {
                    Image(systemName: "sidebar.left")
                }
                .help("Hide Sidenav")
                .accessibilityLabel("Hide Sidenav")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if let pane = SidenavState.extensions.first(where: { $0.id == state.pane }) {
                pane.view(current)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(controllers.enumerated()), id: \.element) { index, controller in
                            SidenavRow(state: state, controller: controller, index: index + 1, isSelected: controller === current)
                        }
                    }
                    .padding(.horizontal, 8)
                }
            }
        }
        .frame(minWidth: SidenavState.minWidth, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            Color(nsColor: (window() as? TerminalWindow)?.preferredBackgroundColor ?? .windowBackgroundColor)
                .overlay(Color.black.opacity(0.15))
                .ignoresSafeArea()
        }
    }
}

private struct SidenavRow: View {
    /// Observed so rows redraw on refresh: the controller reference itself never changes.
    @ObservedObject var state: SidenavState
    let controller: TerminalController
    let index: Int
    let isSelected: Bool

    @State private var isHovering = false

    private var pwd: String? {
        guard let pwd = controller.sidenavPwd else { return nil }
        let home = NSHomeDirectory()
        return pwd.hasPrefix(home) ? "~" + pwd.dropFirst(home.count) : pwd
    }

    private var windowTitle: String? {
        let title = controller.window?.title.trimmingCharacters(in: .whitespaces) ?? ""
        return title.isEmpty ? nil : title
    }

    private var title: String {
        if let windowTitle { return windowTitle }
        if let pwd { return pwd == "~" ? pwd : URL(fileURLWithPath: pwd).lastPathComponent }
        return "Tab \(index)"
    }

    private var claudeStatus: SidenavState.ClaudeStatus? {
        state.claudeStatus(for: controller.surfaceTree.map(\.id))
    }

    var body: some View {
        HStack(spacing: 8) {
            if let claudeStatus {
                Circle()
                    .fill(claudeStatus.color)
                    .frame(width: 8, height: 8)
                    .help(claudeStatus.label)
                    .accessibilityLabel(claudeStatus.label)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let pwd, pwd != title {
                    Text(pwd)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 0)

            if isHovering {
                Button { controller.closeTab(nil) } label: {
                    Image(systemName: "xmark")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Close Tab")
                .accessibilityLabel("Close Tab")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color.accentColor.opacity(0.2) : isHovering ? Color.primary.opacity(0.06) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(perform: select)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
    }

    private func select() {
        if let surface = controller.focusedSurface {
            controller.focusSurface(surface)
        } else {
            controller.window?.makeKeyAndOrderFront(nil)
        }
    }
}

extension BaseTerminalController {
    var sidenavPwd: String? {
        guard let pwd = (focusedSurface ?? surfaceTree.first)?.pwd, !pwd.isEmpty else { return nil }
        return pwd
    }
}
