import AppKit
import UniformTypeIdentifiers

/// The menu bar item: a drawn note glyph whose first dot shows the active dot's color and
/// fill state. Left click toggles Notlet, right click shows a menu, and text or files dropped on
/// it are added to the active dot.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private(set) var item: NSStatusItem?
    private var model: AppModel?
    var onToggle: () -> Void = {}
    var menuBuilder: () -> NSMenu = { NSMenu() }
    private var dropView: StatusDropView?

    /// Created before the database opens so the menu bar icon appears as early as possible.
    override init() {
        super.init()
    }

    func attach(model: AppModel) {
        self.model = model
        refresh(animated: false)
    }

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "NotletStatusItem"
            item.behavior = []
            if let button = item.button {
                button.target = self
                button.action = #selector(clicked(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.setAccessibilityLabel("Notlet")
                button.toolTip = "Notlet"
                let drop = StatusDropView(frame: button.bounds)
                drop.autoresizingMask = [.width, .height]
                drop.onDrop = { [weak self] pasteboard in self?.handleDrop(pasteboard) ?? false }
                button.addSubview(drop)
                dropView = drop
            }
            self.item = item
            refresh(animated: false)
        } else if !visible, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    var buttonScreenFrame: NSRect? {
        guard let button = item?.button, let window = button.window, window.isVisible else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    func setHighlighted(_ on: Bool) {
        item?.button?.highlight(on)
    }

    func refresh(animated: Bool = true) {
        guard let button = item?.button else { return }
        let dot = model?.activeDot
        let image = Self.icon(color: dot?.nsColor ?? .labelColor, filled: !(dot?.isEmpty ?? true),
                              tinted: model?.settings.tintMenuBarIcon ?? false)
        if animated, Motion.isEnabled, let layer = button.layer {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.2
            layer.add(fade, forKey: "tint")
        }
        button.image = image
        let label = dot.map { String(localized: "Notlet, \($0.accessibilityLabel)") } ?? "Notlet"
        button.setAccessibilityLabel(label)
        button.toolTip = dot.map { "Notlet — \($0.displayName)" } ?? "Notlet"
    }

    /// The note glyph from the Macloving artwork (a rounded card with three dots over two lines).
    /// The first dot shows the active dot's color, filled when it has text and hollow when empty.
    /// With tinting off, the whole glyph is a template image that follows the menu bar's appearance.
    static func icon(color: NSColor, filled: Bool, tinted: Bool) -> NSImage {
        let side: CGFloat = 16
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            let label = tinted ? NSColor.labelColor : NSColor.black
            // Coordinates are the artwork's 112-unit grid, with its stroke fully inside the canvas.
            let unit = side / 112
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: (x + 6) * unit, y: (y + 6) * unit) }

            let card = NSBezierPath()
            card.move(to: point(19.8, 0))
            card.line(to: point(80.2, 0))
            card.curve(to: point(100, 22.2), controlPoint1: point(93.4, 0), controlPoint2: point(100, 7.4))
            card.line(to: point(100, 77.8))
            card.curve(to: point(80.2, 100), controlPoint1: point(100, 92.6), controlPoint2: point(93.4, 100))
            card.line(to: point(19.8, 100))
            card.curve(to: point(0, 77.8), controlPoint1: point(6.6, 100), controlPoint2: point(0, 92.6))
            card.line(to: point(0, 22.2))
            card.curve(to: point(19.8, 0), controlPoint1: point(0, 7.4), controlPoint2: point(6.6, 0))
            card.close()
            card.lineWidth = 12 * unit
            label.setStroke()
            card.stroke()

            // Text lines.
            label.withAlphaComponent(0.5).setStroke()
            for (start, end) in [(point(21, 56), point(68.65, 56)), (point(21, 78), point(81, 78))] {
                let line = NSBezierPath()
                line.move(to: start)
                line.line(to: end)
                line.lineWidth = 13 * unit
                line.lineCapStyle = .round
                line.stroke()
            }

            // The dots; the first one is the active dot.
            let radius = 11.5 * unit
            func dotRect(_ x: CGFloat) -> NSRect {
                let center = point(x, 26)
                return NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            }
            let active = dotRect(25)
            let activeColor = tinted ? color : label
            if filled {
                activeColor.setFill()
                NSBezierPath(ovalIn: active).fill()
            } else {
                let ring = NSBezierPath(ovalIn: active.insetBy(dx: 0.5, dy: 0.5))
                ring.lineWidth = 1
                activeColor.setStroke()
                ring.stroke()
            }
            label.setFill()
            NSBezierPath(ovalIn: dotRect(50.5)).fill()
            NSBezierPath(ovalIn: dotRect(76)).fill()
            return true
        }
        image.isTemplate = !tinted
        image.accessibilityDescription = "Notlet"
        return image
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            onToggle()
        }
    }

    func showMenu() {
        guard let item, let button = item.button else { return }
        let menu = menuBuilder()
        menu.delegate = self
        item.menu = menu
        button.performClick(nil)
    }

    nonisolated func menuDidClose(_ menu: NSMenu) {
        MainActor.assumeIsolated { item?.menu = nil }
    }

    private func handleDrop(_ pasteboard: NSPasteboard) -> Bool {
        guard let model else { return false }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            model.importFiles(urls, into: model.activeDotID)
            return true
        }
        if let text = pasteboard.string(forType: .string) {
            model.append(text)
            model.showToast(String(localized: "Added to \(model.activeDot?.displayName ?? "Notlet")"), symbol: "tray.and.arrow.down")
            return true
        }
        if let url = pasteboard.readObjects(forClasses: [NSURL.self], options: nil)?.first as? URL {
            model.append(url.absoluteString)
            return true
        }
        return false
    }
}

/// Transparent drag destination laid over the status item button; clicks pass through.
final class StatusDropView: NSView {
    var onDrop: ((NSPasteboard) -> Bool)?
    private var highlighted = false { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.string, .fileURL, .URL, .rtf])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        highlighted = true
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { highlighted = false }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        highlighted = false
        return onDrop?(sender.draggingPasteboard) ?? false
    }

    override func draw(_ dirtyRect: NSRect) {
        guard highlighted else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.3).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 2), xRadius: 5, yRadius: 5).fill()
    }
}
