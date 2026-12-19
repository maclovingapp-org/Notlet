import AppKit
import Observation

/// App-wide preferences, stored in `UserDefaults` (per Mac; not synced).
@MainActor
@Observable
final class AppSettings {
    enum Appearance: String, CaseIterable, Identifiable { case system, light, dark; var id: String { rawValue } }
    enum FontChoice: String, CaseIterable, Identifiable {
        case system, rounded, serif, mono, custom
        var id: String { rawValue }
    }
    enum PanelSize: String, CaseIterable, Identifiable {
        case small, medium, large, gigantic
        var id: String { rawValue }
        var size: CGSize {
            switch self {
            case .small: CGSize(width: 320, height: 360)
            case .medium: CGSize(width: 380, height: 480)
            case .large: CGSize(width: 480, height: 620)
            case .gigantic: CGSize(width: 640, height: 820)
            }
        }
        var title: String {
            switch self {
            case .small: String(localized: "Small")
            case .medium: String(localized: "Medium")
            case .large: String(localized: "Large")
            case .gigantic: String(localized: "Gigantic")
            }
        }
    }
    enum ScreenshotFormat: String, CaseIterable, Identifiable { case automatic, png, heic; var id: String { rawValue } }

    static let minimumPanelSize = CGSize(width: 280, height: 240)

    private let defaults: UserDefaults
    /// While true, property observers don't write back (so launch arguments and registered
    /// defaults are never persisted just by being read).
    private var isLoading = true

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.showInMenuBar: true,
            Key.showInDock: false,
            Key.animatePopover: true,
            Key.footerAutoHide: true,
            Key.showFooter: true,
            Key.showDotNames: false,
            Key.fontSize: 14.0,
            Key.lineHeight: 1.35,
            Key.defaultRichText: true,
            Key.smartBullets: true,
            Key.bulletGlyph: "•",
            Key.dividerStyle: DividerStyle.thin.rawValue,
            Key.autoDetectLinks: true,
            Key.syncEnabled: true,
            Key.tintMenuBarIcon: true,
            Key.notesOpenAfterSending: false,
            Key.notesInstantSend: false,
            Key.notesFolder: "Notes",
            Key.screenshotDownscale: true,
            Key.screenshotSound: true,
            Key.backupRetentionCount: 50,
            Key.backupRetentionDays: 30,
            Key.panelWidth: PanelSize.medium.size.width,
            Key.panelHeight: PanelSize.medium.size.height,
        ])
        Self.keepExistingInstallsOffICloud(defaults)
        load()
    }

    /// Versions before iCloud sync finished onboarding without ever offering it, so those installs stay
    /// off until the person turns it on. New installs choose in onboarding (on by default).
    private static func keepExistingInstallsOffICloud(_ defaults: UserDefaults) {
        guard defaults.bool(forKey: Key.onboardingCompleted), !defaults.bool(forKey: Key.syncChoiceMade) else { return }
        defaults.set(false, forKey: Key.syncEnabled)
        defaults.set(true, forKey: Key.syncChoiceMade)
    }

    enum Key {
        static let syncChoiceMade = "syncChoiceMade"
        static let showInMenuBar = "showInMenuBar", showInDock = "showInDock"
        static let launchAtLogin = "launchAtLogin"
        static let animatePopover = "animatePopover", footerAutoHide = "footerAutoHide", showFooter = "showFooter"
        static let showDotNames = "showDotNames", appearance = "appearance"
        static let fontChoice = "fontChoice", customFontName = "customFontName", fontSize = "fontSize", lineHeight = "lineHeight"
        static let defaultRichText = "defaultRichText", smartBullets = "smartBullets", bulletGlyph = "bulletGlyph"
        static let dividerStyle = "dividerStyle", autoDetectLinks = "autoDetectLinks"
        static let syncEnabled = "syncEnabled", tintMenuBarIcon = "tintMenuBarIcon"
        static let notesInstantSend = "notesInstantSend", notesOpenAfterSending = "notesOpenAfterSending", notesFolder = "notesFolder"
        static let screenshotFormat = "screenshotFormat", screenshotDownscale = "screenshotDownscale", screenshotSound = "screenshotSound"
        static let backupRetentionCount = "backupRetentionCount", backupRetentionDays = "backupRetentionDays"
        static let panelWidth = "panelWidth", panelHeight = "panelHeight", panelPinned = "panelPinned", panelDetached = "panelDetached"
        static let pinnedOrigin = "pinnedOrigin"
        static let hotkeyToggle = "hotkeyToggle", hotkeyScreenshot = "hotkeyScreenshot"
        static let onboardingCompleted = "onboardingCompleted", lastSeenVersion = "lastSeenVersion"
        static let activeDotID = "activeDotID"
    }

    // Stored properties mirror UserDefaults so SwiftUI observation works; didSet persists.
    var showInMenuBar = true { didSet { guard !isLoading else { return }; defaults.set(showInMenuBar, forKey: Key.showInMenuBar) } }
    var showInDock = false { didSet { guard !isLoading else { return }; defaults.set(showInDock, forKey: Key.showInDock) } }
    var animatePopover = true { didSet { guard !isLoading else { return }; defaults.set(animatePopover, forKey: Key.animatePopover) } }
    var showFooter = true { didSet { guard !isLoading else { return }; defaults.set(showFooter, forKey: Key.showFooter) } }
    var footerAutoHide = true { didSet { guard !isLoading else { return }; defaults.set(footerAutoHide, forKey: Key.footerAutoHide) } }
    var showDotNames = false { didSet { guard !isLoading else { return }; defaults.set(showDotNames, forKey: Key.showDotNames) } }
    var appearance: Appearance = .system { didSet { guard !isLoading else { return }; defaults.set(appearance.rawValue, forKey: Key.appearance) } }
    var fontChoice: FontChoice = .system { didSet { guard !isLoading else { return }; defaults.set(fontChoice.rawValue, forKey: Key.fontChoice) } }
    var customFontName = "" { didSet { guard !isLoading else { return }; defaults.set(customFontName, forKey: Key.customFontName) } }
    var fontSize: Double = 14 { didSet { guard !isLoading else { return }; defaults.set(fontSize, forKey: Key.fontSize) } }
    var lineHeight: Double = 1.35 { didSet { guard !isLoading else { return }; defaults.set(lineHeight, forKey: Key.lineHeight) } }
    var defaultRichText = true { didSet { guard !isLoading else { return }; defaults.set(defaultRichText, forKey: Key.defaultRichText) } }
    var smartBullets = true { didSet { guard !isLoading else { return }; defaults.set(smartBullets, forKey: Key.smartBullets) } }
    var bulletGlyph = "•" { didSet { guard !isLoading else { return }; defaults.set(bulletGlyph, forKey: Key.bulletGlyph) } }
    var dividerStyle: DividerStyle = .thin { didSet { guard !isLoading else { return }; defaults.set(dividerStyle.rawValue, forKey: Key.dividerStyle) } }
    var autoDetectLinks = true { didSet { guard !isLoading else { return }; defaults.set(autoDetectLinks, forKey: Key.autoDetectLinks) } }
    var syncEnabled = true { didSet { guard !isLoading else { return }; defaults.set(syncEnabled, forKey: Key.syncEnabled); defaults.set(true, forKey: Key.syncChoiceMade) } }
    var tintMenuBarIcon = true { didSet { guard !isLoading else { return }; defaults.set(tintMenuBarIcon, forKey: Key.tintMenuBarIcon) } }
    var notesInstantSend = false { didSet { guard !isLoading else { return }; defaults.set(notesInstantSend, forKey: Key.notesInstantSend) } }
    var notesOpenAfterSending = false { didSet { guard !isLoading else { return }; defaults.set(notesOpenAfterSending, forKey: Key.notesOpenAfterSending) } }
    var notesFolder = "Notes" { didSet { guard !isLoading else { return }; defaults.set(notesFolder, forKey: Key.notesFolder) } }
    var screenshotFormat: ScreenshotFormat = .automatic { didSet { guard !isLoading else { return }; defaults.set(screenshotFormat.rawValue, forKey: Key.screenshotFormat) } }
    var screenshotDownscale = true { didSet { guard !isLoading else { return }; defaults.set(screenshotDownscale, forKey: Key.screenshotDownscale) } }
    var screenshotSound = true { didSet { guard !isLoading else { return }; defaults.set(screenshotSound, forKey: Key.screenshotSound) } }
    var backupRetentionCount = 50 { didSet { guard !isLoading else { return }; defaults.set(backupRetentionCount, forKey: Key.backupRetentionCount) } }
    var backupRetentionDays = 30 { didSet { guard !isLoading else { return }; defaults.set(backupRetentionDays, forKey: Key.backupRetentionDays) } }
    var panelSize = PanelSize.medium.size {
        didSet {
            guard !isLoading else { return }
            defaults.set(panelSize.width, forKey: Key.panelWidth)
            defaults.set(panelSize.height, forKey: Key.panelHeight)
        }
    }
    var isPinned = false { didSet { guard !isLoading else { return }; defaults.set(isPinned, forKey: Key.panelPinned) } }
    var isDetached = false { didSet { guard !isLoading else { return }; defaults.set(isDetached, forKey: Key.panelDetached) } }
    var toggleHotkey: Hotkey? = .defaultToggle { didSet { guard !isLoading else { return }; saveHotkey(toggleHotkey, Key.hotkeyToggle) } }
    var screenshotHotkey: Hotkey? { didSet { guard !isLoading else { return }; saveHotkey(screenshotHotkey, Key.hotkeyScreenshot) } }
    var onboardingCompleted = false { didSet { guard !isLoading else { return }; defaults.set(onboardingCompleted, forKey: Key.onboardingCompleted); defaults.set(true, forKey: Key.syncChoiceMade) } }
    var lastSeenVersion = "" { didSet { guard !isLoading else { return }; defaults.set(lastSeenVersion, forKey: Key.lastSeenVersion) } }
    var activeDotID: UUID? { didSet { guard !isLoading else { return }; defaults.set(activeDotID?.uuidString, forKey: Key.activeDotID) } }

    var pinnedOrigin: CGPoint? {
        get { defaults.string(forKey: Key.pinnedOrigin).map { NSPointFromString($0) } }
        set { defaults.set(newValue.map { NSStringFromPoint($0) }, forKey: Key.pinnedOrigin) }
    }

    private func load() {
        let d = defaults
        showInMenuBar = d.bool(forKey: Key.showInMenuBar)
        showInDock = d.bool(forKey: Key.showInDock)
        animatePopover = d.bool(forKey: Key.animatePopover)
        showFooter = d.bool(forKey: Key.showFooter)
        footerAutoHide = d.bool(forKey: Key.footerAutoHide)
        showDotNames = d.bool(forKey: Key.showDotNames)
        appearance = Appearance(rawValue: d.string(forKey: Key.appearance) ?? "") ?? .system
        fontChoice = FontChoice(rawValue: d.string(forKey: Key.fontChoice) ?? "") ?? .system
        customFontName = d.string(forKey: Key.customFontName) ?? ""
        fontSize = min(max(d.double(forKey: Key.fontSize), 9), 36)
        lineHeight = min(max(d.double(forKey: Key.lineHeight), 1.0), 2.2)
        defaultRichText = d.bool(forKey: Key.defaultRichText)
        smartBullets = d.bool(forKey: Key.smartBullets)
        bulletGlyph = d.string(forKey: Key.bulletGlyph) ?? "•"
        dividerStyle = DividerStyle(rawValue: d.string(forKey: Key.dividerStyle) ?? "") ?? .thin
        autoDetectLinks = d.bool(forKey: Key.autoDetectLinks)
        syncEnabled = d.bool(forKey: Key.syncEnabled)
        tintMenuBarIcon = d.bool(forKey: Key.tintMenuBarIcon)
        notesInstantSend = d.bool(forKey: Key.notesInstantSend)
        notesOpenAfterSending = d.bool(forKey: Key.notesOpenAfterSending)
        notesFolder = d.string(forKey: Key.notesFolder) ?? "Notes"
        screenshotFormat = ScreenshotFormat(rawValue: d.string(forKey: Key.screenshotFormat) ?? "") ?? .automatic
        screenshotDownscale = d.bool(forKey: Key.screenshotDownscale)
        screenshotSound = d.bool(forKey: Key.screenshotSound)
        backupRetentionCount = max(5, d.integer(forKey: Key.backupRetentionCount))
        backupRetentionDays = max(1, d.integer(forKey: Key.backupRetentionDays))
        panelSize = CGSize(width: max(d.double(forKey: Key.panelWidth), Self.minimumPanelSize.width),
                           height: max(d.double(forKey: Key.panelHeight), Self.minimumPanelSize.height))
        isPinned = d.bool(forKey: Key.panelPinned)
        isDetached = d.bool(forKey: Key.panelDetached)
        if d.object(forKey: Key.hotkeyToggle) != nil { toggleHotkey = loadHotkey(Key.hotkeyToggle) }
        screenshotHotkey = loadHotkey(Key.hotkeyScreenshot)
        onboardingCompleted = d.bool(forKey: Key.onboardingCompleted)
        lastSeenVersion = d.string(forKey: Key.lastSeenVersion) ?? ""
        activeDotID = d.string(forKey: Key.activeDotID).flatMap(UUID.init(uuidString:))
        isLoading = false
        if !showInMenuBar && !showInDock { showInMenuBar = true }
    }

    private func saveHotkey(_ key: Hotkey?, _ name: String) {
        if let key, let data = try? JSONEncoder().encode(key) {
            defaults.set(data, forKey: name)
        } else {
            // An explicit "cleared" marker so the default is not re-applied.
            defaults.set(Data(), forKey: name)
        }
    }

    private func loadHotkey(_ name: String) -> Hotkey? {
        guard let data = defaults.data(forKey: name), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(Hotkey.self, from: data)
    }

    // MARK: Derived typography

    var editorFont: NSFont { Typography.baseFont(choice: fontChoice, customName: customFontName, size: fontSize) }

    var textStyle: TextStyle {
        TextStyle(baseFont: editorFont, lineHeightMultiple: lineHeight, bulletGlyph: bulletGlyph)
    }

    var nsAppearance: NSAppearance? {
        switch appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
