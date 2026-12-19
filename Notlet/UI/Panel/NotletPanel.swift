import AppKit

/// The popover window: a borderless, non-activating, resizable panel. Non-activating means the
/// app you were using stays frontmost; typing still reaches Notlet while the panel is key.
final class NotletPanel: NSPanel {
    var onCancel: (() -> Void)?

    init(size: CGSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
        isFloatingPanel = true
        minSize = AppSettings.minimumPanelSize
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        level = Self.popoverLevel
        title = "Notlet"
        setAccessibilityLabel("Notlet")
    }

    /// Just below menus, so menus opened from the panel appear above it.
    static let popoverLevel = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    /// Menu shortcuts work even though the app itself is not active.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        if !NSApp.isActive, let menu = NSApp.mainMenu, menu.performKeyEquivalent(with: event) { return true }
        return false
    }
}

/// Edge/corner resize handles for the borderless panel (with proper resize cursors).
final class ResizeHandleView: NSView {
    struct Edge: OptionSet {
        let rawValue: Int
        static let left = Edge(rawValue: 1), right = Edge(rawValue: 2), top = Edge(rawValue: 4), bottom = Edge(rawValue: 8)
    }

    let edge: Edge
    var onResizeEnded: (() -> Void)?
    private var startFrame = NSRect.zero
    private var startMouse = NSPoint.zero

    init(edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: cursor)
    }

    private var cursor: NSCursor {
        let position: NSCursor.FrameResizePosition
        switch edge {
        case [.top, .left]: position = .topLeft
        case [.top, .right]: position = .topRight
        case [.bottom, .left]: position = .bottomLeft
        case [.bottom, .right]: position = .bottomRight
        case .left: position = .left
        case .right: position = .right
        case .top: position = .top
        default: position = .bottom
        }
        return NSCursor.frameResize(position: position, directions: .all)
    }

    override func mouseDown(with event: NSEvent) {
        startFrame = window?.frame ?? .zero
        startMouse = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - startMouse.x, dy = now.y - startMouse.y
        var f = startFrame
        let minSize = window.minSize
        if edge.contains(.right) { f.size.width = max(minSize.width, startFrame.width + dx) }
        if edge.contains(.left) {
            let w = max(minSize.width, startFrame.width - dx)
            f.origin.x = startFrame.maxX - w
            f.size.width = w
        }
        if edge.contains(.bottom) {
            let h = max(minSize.height, startFrame.height - dy)
            f.origin.y = startFrame.maxY - h
            f.size.height = h
        }
        if edge.contains(.top) { f.size.height = max(minSize.height, startFrame.height + dy) }
        if let screen = window.screen {
            f = f.intersection(screen.visibleFrame.insetBy(dx: -1, dy: -1))
        }
        window.setFrame(f, display: true)
    }

    override func mouseUp(with event: NSEvent) { onResizeEnded?() }
}
