import AppKit
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable, Hashable {
    case general, editor, dots, sync, backups, appleNotes, screenshots, privacy
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .editor: String(localized: "Editor")
        case .dots: String(localized: "Dots")
        case .sync: String(localized: "Sync")
        case .backups: String(localized: "Backups")
        case .appleNotes: String(localized: "Apple Notes")
        case .screenshots: String(localized: "Screenshots")
        case .privacy: String(localized: "Privacy")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .editor: "character.cursor.ibeam"
        case .dots: "circle.grid.3x3.fill"
        case .sync: "icloud"
        case .backups: "clock.arrow.circlepath"
        case .appleNotes: "note.text"
        case .screenshots: "camera.viewfinder"
        case .privacy: "hand.raised"
        }
    }
}

/// Settings, onboarding and What's New windows (SwiftUI in AppKit windows, glass chrome).
@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    private let model: AppModel
    private weak var commands: AppCommands?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var whatsNewWindow: NSWindow?
    let settingsRouter = SettingsRouter()

    init(model: AppModel, commands: AppCommands) {
        self.model = model
        self.commands = commands
    }

    func showSettings(pane: SettingsPane?) {
        if let pane { settingsRouter.pane = pane }
        if settingsWindow == nil {
            let root = SettingsView().environment(model).environment(settingsRouter)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = String(localized: "Notlet Settings")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.toolbarStyle = .unified
            window.contentViewController = NSHostingController(rootView: root)
            window.setContentSize(NSSize(width: 720, height: 520))
            window.minSize = NSSize(width: 620, height: 420)
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("NotletSettings")
            window.center()
            window.delegate = self
            settingsWindow = window
        }
        present(settingsWindow)
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let root = OnboardingView { [weak self] in self?.finishOnboarding() }
                .environment(model)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 620),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.title = String(localized: "Welcome to Notlet")
            window.contentViewController = NSHostingController(rootView: root)
            window.setContentSize(NSSize(width: 560, height: 620))
            window.isReleasedWhenClosed = false
            window.center()
            window.delegate = self
            window.backgroundColor = .clear
            onboardingWindow = window
        }
        present(onboardingWindow)
    }

    private func finishOnboarding() {
        model.settings.onboardingCompleted = true
        model.settings.lastSeenVersion = AppInfo.version
        onboardingWindow?.close()
        onboardingWindow = nil
        // The store opened before the choice was made; a different choice only takes effect on restart.
        if PersistenceController.buildSupportsCloudKit, model.settings.syncEnabled != model.sync.isMirroring {
            model.editor.flushAll()
            Relauncher.relaunch()
            return
        }
        model.showPanel()
    }

    func showWhatsNew() {
        if whatsNewWindow == nil {
            let root = WhatsNewView { [weak self] in
                self?.whatsNewWindow?.close()
                self?.whatsNewWindow = nil
            }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 520),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.title = String(localized: "What’s New in Notlet")
            window.contentViewController = NSHostingController(rootView: root)
            window.setContentSize(NSSize(width: 460, height: 520))
            window.isReleasedWhenClosed = false
            window.center()
            window.delegate = self
            whatsNewWindow = window
        }
        model.settings.lastSeenVersion = AppInfo.version
        present(whatsNewWindow)
    }

    private func present(_ window: NSWindow?) {
        guard let window else { return }
        model.panel?.suppressAutoHide += 1
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        model.panel?.suppressAutoHide -= 1
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === onboardingWindow {
            // Closing the welcome window counts as "Skip".
            model.settings.onboardingCompleted = true
            model.settings.lastSeenVersion = AppInfo.version
            onboardingWindow = nil
        }
        if window === whatsNewWindow { whatsNewWindow = nil }
    }
}

@MainActor
@Observable
final class SettingsRouter {
    var pane: SettingsPane = .general
}

enum AppInfo {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }
    static var bundleID: String { Bundle.main.bundleIdentifier ?? "com.macloving.Notlet" }

    /// The CHANGELOG section for this version, bundled at build time by Scripts/stamp_version.sh.
    static var whatsNew: String {
        guard let url = Bundle.main.url(forResource: "WhatsNew", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
