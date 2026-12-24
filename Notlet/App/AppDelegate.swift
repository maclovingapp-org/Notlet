import AppKit
import AppIntents
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var settings: AppSettings!
    private(set) var model: AppModel!
    private var statusItem: StatusItemController!
    private var panel: PanelController!
    private var hotkeys: HotkeyManager!
    private var commands: AppCommands!
    private var windows: WindowManager!
    private var workspaceObservers: [any NSObjectProtocol] = []
    private var terminationSource: (any DispatchSourceSignal)?
    private var memoryPressureSource: (any DispatchSourceMemoryPressure)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if UnitTestHost.isActive { return }
        #if DEBUG
        if CloudKitSchemaSetup.isRequested { CloudKitSchemaSetup.start(); return }
        #endif
        LaunchMetrics.begin()
        settings = AppSettings()
        // The menu bar icon first; the database opens right after.
        statusItem = StatusItemController()
        statusItem.setVisible(settings.showInMenuBar)
        LaunchMetrics.mark(.statusItemVisible)

        model = AppModel(settings: settings)
        model.start()
        statusItem.attach(model: model)
        LaunchMetrics.mark(.modelReady)

        commands = AppCommands(model: model)
        model.commands = commands
        windows = WindowManager(model: model, commands: commands)
        commands.windows = windows

        NSApp.mainMenu = MainMenu.build(commands: commands)
        NSApp.servicesProvider = commands
        refreshServicesAfterUpdate()
        applyActivationPolicy()
        applyAppearance()

        panel = PanelController(model: model)
        panel.statusItem = statusItem
        model.panel = panel
        statusItem.onToggle = { [weak self] in self?.panel.toggle() }
        statusItem.menuBuilder = { [weak self] in self?.statusMenu() ?? NSMenu() }

        hotkeys = HotkeyManager()
        model.hotkeys = hotkeys
        model.suspendHotkeys = { [weak self] suspended in
            guard let self else { return }
            if suspended {
                self.hotkeys.unregister(.toggle)
                self.hotkeys.unregister(.screenshot)
            } else {
                self.registerHotkeys()
            }
        }
        registerHotkeys()

        let appModel: AppModel = model
        AppDependencyManager.shared.add(dependency: appModel)
        observeSettings()
        observeWorkspace()
        handleTerminationSignal()
        handleMemoryPressure()
        isLaunched = true

        // Build the panel's view tree while idle so the first open is instant.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.panel.prewarm()
            LaunchMetrics.mark(.panelPrewarmed)
            if !self.pendingURLs.isEmpty {
                let urls = self.pendingURLs
                self.pendingURLs.removeAll()
                self.handle(urls)
                return
            }
            self.presentFirstRunUI()
            if ProcessInfo.processInfo.environment["NOTLET_MEASURE"] == "1" { LaunchMetrics.measurePanelOpens(panel: self.panel) }
            if ProcessInfo.processInfo.environment["NOTLET_BENCH"] == "1" { LaunchMetrics.runTextBenchmark(style: self.settings.textStyle) }
            if ProcessInfo.processInfo.environment["NOTLET_BENCH_IMAGES"] == "1" { LaunchMetrics.runImageBenchmark(model: self.model) }
            if ProcessInfo.processInfo.environment["NOTLET_BENCH_REGION"] == "1" { LaunchMetrics.runRegionBenchmark() }
        }
    }

    private func presentFirstRunUI() {
        // Verification/UI tests: `-NotletOpenPanel YES` opens the panel right away.
        if UserDefaults.standard.bool(forKey: "NotletOpenPanel") {
            // Give the menu bar a moment to lay out the status item so the panel anchors to it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.panel.show() }
            return
        }
        if !settings.onboardingCompleted {
            windows.showOnboarding()
        } else if !settings.lastSeenVersion.isEmpty, settings.lastSeenVersion != AppInfo.version, !AppInfo.whatsNew.isEmpty {
            windows.showWhatsNew()
        } else {
            settings.lastSeenVersion = AppInfo.version
        }
    }

    // MARK: Settings → system

    private func observeSettings() {
        observe({ [unowned self] in (settings.showInMenuBar, settings.showInDock) }) { [weak self] in
            guard let self else { return }
            statusItem.setVisible(settings.showInMenuBar)
            applyActivationPolicy()
        }
        observe({ [unowned self] in settings.appearance }) { [weak self] in self?.applyAppearance() }
        observe({ [unowned self] in settings.textStyle }) { [weak self] in self?.model.applySettingsToEditor() }
        observe({ [unowned self] in (settings.smartBullets, settings.dividerStyle, settings.autoDetectLinks, settings.animatePopover) }) { [weak self] in
            self?.model.applySettingsToEditor()
        }
        observe({ [unowned self] in (settings.toggleHotkey, settings.screenshotHotkey) }) { [weak self] in self?.registerHotkeys() }
        observe({ [unowned self] in (model.iconRevision, model.activeDotID, settings.tintMenuBarIcon) }) { [weak self] in
            self?.statusItem.refresh()
        }
    }

    /// Re-runs `apply` whenever anything read in `track` changes.
    private func observe<T>(_ track: @escaping @MainActor () -> T, apply: @escaping @MainActor () -> Void) {
        withObservationTracking {
            _ = track()
        } onChange: { [weak self] in
            Task { @MainActor in
                apply()
                self?.observe(track, apply: apply)
            }
        }
    }

    /// Asks the pasteboard server to rescan Services ("Add to Notlet") only when this build is new,
    /// so the menu item shows up right after an install without a system-wide rescan on every launch.
    private func refreshServicesAfterUpdate() {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let key = "servicesRegisteredForBuild"
        guard UserDefaults.standard.string(forKey: key) != build else { return }
        NSUpdateDynamicServices()
        UserDefaults.standard.set(build, forKey: key)
    }

    private func applyActivationPolicy() {
        let wantDock = settings.showInDock || !settings.showInMenuBar
        NSApp.setActivationPolicy(wantDock ? .regular : .accessory)
    }

    private func applyAppearance() {
        NSApp.appearance = settings.nsAppearance
        panel?.applyAppearance()
    }

    @discardableResult
    func registerHotkeys() -> [HotkeyManager.Slot: Bool] {
        var ok: [HotkeyManager.Slot: Bool] = [:]
        let toggle = hotkeys.register(settings.toggleHotkey, for: .toggle) { [weak self] in self?.panel.toggle() }
        ok[.toggle] = (try? toggle.get()) != nil
        let shot = hotkeys.register(settings.screenshotHotkey, for: .screenshot) { [weak self] in self?.commands.captureScreenshot(nil) }
        ok[.screenshot] = (try? shot.get()) != nil
        return ok
    }

    var hotkeyManager: HotkeyManager { hotkeys }

    /// `kill`/`pkill` (and the release script's reinstall) send SIGTERM, which would end the process
    /// without AppKit's quit path. Catch it so the last edits are saved first.
    private func handleTerminationSignal() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            self?.model?.editor.flushAll()
            NSApp.terminate(nil)
        }
        source.resume()
        terminationSource = source
    }

    /// Under memory pressure, drop what can be rebuilt: inactive pages with nothing unsaved and no
    /// undo history (their text and image thumbnails reload from the store when shown again).
    private func handleMemoryPressure() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            self?.model?.editor.discardReloadablePages()
        }
        source.resume()
        memoryPressureSource = source
    }

    private func observeWorkspace() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceObservers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.editor.flushAll() }
            })
        }
    }

    // MARK: Status item menu

    private func statusMenu() -> NSMenu {
        let m = NSMenu()
        let c = commands!
        MainMenu.add(m, String(localized: "Show Notlet"), #selector(AppCommands.showPanel(_:)), target: c)
        MainMenu.add(m, String(localized: "New Dot"), #selector(AppCommands.newDot(_:)), target: c)
        m.addItem(.separator())
        for (i, dot) in model.dots.enumerated() {
            let item = MainMenu.add(m, dot.displayName, #selector(selectDotAndShow(_:)), i < 9 ? "\(i + 1)" : "", target: self, tag: i)
            item.image = ColorSwatch.image(dot.nsColor)
            item.state = dot.id == model.activeDotID ? .on : .off
        }
        m.addItem(.separator())
        MainMenu.add(m, String(localized: "Capture Screenshot…"), #selector(AppCommands.captureScreenshot(_:)), target: c)
        MainMenu.add(m, String(localized: "Send to Apple Notes"), #selector(AppCommands.sendToNotes(_:)), target: c)
        m.addItem(.separator())
        MainMenu.add(m, settings.isPinned ? String(localized: "Unpin") : String(localized: "Pin on Top"), #selector(AppCommands.togglePin(_:)), target: c)
        MainMenu.add(m, settings.isDetached ? String(localized: "Return to Menu Bar") : String(localized: "Open as Window"),
                     #selector(AppCommands.toggleDetach(_:)), target: c)
        m.addItem(.separator())
        MainMenu.add(m, String(localized: "Settings…"), #selector(AppCommands.showSettings(_:)), ",", target: c)
        MainMenu.add(m, String(localized: "Quit Notlet"), #selector(NSApplication.terminate(_:)), "q")
        return m
    }

    @objc private func selectDotAndShow(_ sender: NSMenuItem) {
        model.selectDot(index: sender.tag)
        panel.show()
    }

    // MARK: App lifecycle

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.show()
        return false
    }

    func applicationWillResignActive(_ notification: Notification) {
        model?.editor.flushAll()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.editor.flushAll()
        return .terminateNow
    }

    /// URLs/files that arrive before launch finishes (e.g. a widget click launched Notlet).
    private var pendingURLs: [URL] = []
    private var isLaunched = false

    func application(_ application: NSApplication, open urls: [URL]) {
        guard isLaunched else {
            pendingURLs.append(contentsOf: urls)
            return
        }
        handle(urls)
    }

    private func handle(_ urls: [URL]) {
        var files: [URL] = []
        for url in urls {
            if url.isFileURL { files.append(url); continue }
            #if DEBUG
            if DebugAutomation.handle(url, model: model, commands: commands) { continue }
            #endif
            switch NotletURL.route(for: url) {
            case .show: panel.show()
            case .dot(let id):
                model.selectDot(id: id, animated: false)
                panel.show()
            case nil: break
            }
        }
        if !files.isEmpty {
            model.importFiles(files, into: model.activeDotID)
            panel.show()
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}
