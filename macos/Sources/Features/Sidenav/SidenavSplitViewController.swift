import AppKit
import Combine
import SwiftUI

/// Hosts the sidenav next to the terminal content. The terminal stays a plain AppKit
/// subview so SwiftUI sidebar updates never re-layout the Metal surfaces.
final class SidenavSplitViewController: NSSplitViewController {
    private let state = SidenavState.shared
    private let terminalView: NSView
    private var sidebarItem: NSSplitViewItem!
    private var cancellables: Set<AnyCancellable> = []
    private var didApplyInitialWidth = false

    var sidebarWidth: CGFloat {
        sidebarItem.isCollapsed ? 0 : state.width + splitView.dividerThickness
    }

    init(terminalView: NSView) {
        self.terminalView = terminalView
        super.init(nibName: nil, bundle: nil)
    }

    override func loadView() {
        let splitView = DividerSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        self.splitView = splitView
        super.loadView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let sidebarController = NSViewController()
        sidebarController.view = NSHostingView(rootView: SidenavView(state: state) { [weak self] in
            self?.view.window
        })
        // A plain item, not a sidebar item: the system sidebar material would hide the terminal background.
        sidebarItem = NSSplitViewItem(viewController: sidebarController)
        sidebarItem.holdingPriority = .init(NSLayoutConstraint.Priority.defaultLow.rawValue + 1)
        sidebarItem.minimumThickness = SidenavState.minWidth
        sidebarItem.maximumThickness = SidenavState.maxWidth
        sidebarItem.canCollapse = true
        sidebarItem.isCollapsed = state.isCollapsed
        addSplitViewItem(sidebarItem)

        let contentController = NSViewController()
        contentController.view = terminalView
        addSplitViewItem(NSSplitViewItem(viewController: contentController))

        state.$isCollapsed
            .removeDuplicates()
            .sink { [weak self] in self?.applyCollapsed($0) }
            .store(in: &cancellables)
        state.$width
            .removeDuplicates()
            .sink { [weak self] in self?.applyWidth($0) }
            .store(in: &cancellables)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard !didApplyInitialWidth else { return }
        didApplyInitialWidth = true
        applyWidth(state.width)
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        // Only a divider drag changes the shared width; window resizes and collapse animations do not.
        guard NSApp.currentEvent?.type == .leftMouseDragged,
              view.window?.isKeyWindow == true,
              !sidebarItem.isCollapsed else { return }
        let width = sidebarItem.viewController.view.frame.width
        guard width >= SidenavState.minWidth, width <= SidenavState.maxWidth else { return }
        state.width = width
    }

    private func applyCollapsed(_ collapsed: Bool) {
        guard sidebarItem.isCollapsed != collapsed else { return }
        if view.window?.isKeyWindow == true {
            sidebarItem.animator().isCollapsed = collapsed
            restoreTerminalFocus()
        } else {
            sidebarItem.isCollapsed = collapsed
        }
    }

    private func applyWidth(_ width: CGFloat) {
        guard isViewLoaded, !sidebarItem.isCollapsed,
              abs(sidebarItem.viewController.view.frame.width - width) > 0.5 else { return }
        splitView.setPosition(width, ofDividerAt: 0)
    }

    private func restoreTerminalFocus() {
        guard let controller = view.window?.windowController as? BaseTerminalController,
              let surface = controller.focusedSurface else { return }
        controller.focusSurface(surface)
    }
}

private final class DividerSplitView: NSSplitView {
    override func drawDivider(in rect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill()
        rect.fill()
    }
}
