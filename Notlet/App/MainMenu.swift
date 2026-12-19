import AppKit

/// The menu bar menus. Every shortcut from the keyboard map is here (also when Notlet runs as a
/// menu bar–only app: key equivalents still route through this menu).
@MainActor
enum MainMenu {
    static func build(commands c: AppCommands) -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appMenu(c)))
        main.addItem(submenu(fileMenu(c)))
        main.addItem(submenu(editMenu(c)))
        main.addItem(submenu(formatMenu(c)))
        main.addItem(submenu(dotMenu(c)))
        main.addItem(submenu(viewMenu(c)))
        let window = windowMenu()
        main.addItem(submenu(window))
        NSApp.windowsMenu = window
        let help = helpMenu(c)
        main.addItem(submenu(help))
        NSApp.helpMenu = help
        return main
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @discardableResult
    static func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "",
                    _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil, tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        item.target = target
        item.tag = tag
        menu.addItem(item)
        return item
    }

    private static func appMenu(_ c: AppCommands) -> NSMenu {
        let m = NSMenu(title: "Notlet")
        add(m, String(localized: "About Notlet"), #selector(AppCommands.showAbout(_:)), target: c)
        add(m, String(localized: "Check for Updates…"), #selector(AppCommands.checkForUpdates(_:)), target: c)
        add(m, String(localized: "What’s New…"), #selector(AppCommands.showWhatsNew(_:)), target: c)
        m.addItem(.separator())
        add(m, String(localized: "Settings…"), #selector(AppCommands.showSettings(_:)), ",", target: c)
        add(m, String(localized: "Show Welcome…"), #selector(AppCommands.showWelcome(_:)), target: c)
        m.addItem(.separator())
        let services = NSMenuItem(title: String(localized: "Services"), action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: String(localized: "Services"))
        services.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        m.addItem(services)
        m.addItem(.separator())
        add(m, String(localized: "Hide Notlet"), #selector(AppCommands.hidePanel(_:)), "h", target: c)
        add(m, String(localized: "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        add(m, String(localized: "Show All"), #selector(NSApplication.unhideAllApplications(_:)))
        m.addItem(.separator())
        add(m, String(localized: "Quit Notlet"), #selector(NSApplication.terminate(_:)), "q")
        return m
    }

    private static func fileMenu(_ c: AppCommands) -> NSMenu {
        let m = NSMenu(title: String(localized: "File"))
        add(m, String(localized: "New Dot"), #selector(AppCommands.newDot(_:)), "n", target: c)
        m.addItem(.separator())
        add(m, String(localized: "Import…"), #selector(AppCommands.importFile(_:)), "i", [.command, .shift], target: c)
        add(m, String(localized: "Export…"), #selector(AppCommands.exportActive(_:)), "e", [.command, .shift], target: c)
        m.addItem(.separator())
        add(m, String(localized: "Send to Apple Notes"), #selector(AppCommands.sendToNotes(_:)), "n", [.command, .shift], target: c)
        add(m, String(localized: "Send All Dots to Apple Notes"), #selector(AppCommands.sendAllToNotes(_:)), target: c)
        add(m, String(localized: "Capture Screenshot…"), #selector(AppCommands.captureScreenshot(_:)), "5", [.command, .shift], target: c)
        let shot = NSMenuItem(title: String(localized: "Capture"), action: nil, keyEquivalent: "")
        let shotMenu = NSMenu()
        add(shotMenu, String(localized: "Region…"), #selector(AppCommands.captureRegion(_:)), target: c)
        add(shotMenu, String(localized: "Window…"), #selector(AppCommands.captureWindow(_:)), target: c)
        add(shotMenu, String(localized: "Entire Display…"), #selector(AppCommands.captureDisplay(_:)), target: c)
        shot.submenu = shotMenu
        m.addItem(shot)
        m.addItem(.separator())
        add(m, String(localized: "Print…"), #selector(AppCommands.printActive(_:)), "p", target: c)
        add(m, String(localized: "Close"), #selector(AppCommands.hidePanel(_:)), "w", target: c)
        return m
    }

    private static func editMenu(_ c: AppCommands) -> NSMenu {
        let m = NSMenu(title: String(localized: "Edit"))
        add(m, String(localized: "Undo"), Selector(("undo:")), "z")
        add(m, String(localized: "Redo"), Selector(("redo:")), "z", [.command, .shift])
        m.addItem(.separator())
        add(m, String(localized: "Cut"), #selector(NSText.cut(_:)), "x")
        add(m, String(localized: "Copy"), #selector(NSText.copy(_:)), "c")
        add(m, String(localized: "Copy as Markdown"), #selector(NotletTextView.copyAsMarkdown(_:)), "c", [.command, .shift])
        add(m, String(localized: "Paste"), #selector(NSText.paste(_:)), "v")
        add(m, String(localized: "Paste and Match Style"), #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift])
        add(m, String(localized: "Delete"), #selector(NSText.delete(_:)))
        add(m, String(localized: "Select All"), #selector(NSText.selectAll(_:)), "a")
        m.addItem(.separator())
        let find = NSMenuItem(title: String(localized: "Find"), action: nil, keyEquivalent: "")
        let fm = NSMenu(title: String(localized: "Find"))
        add(fm, String(localized: "Find…"), #selector(NSTextView.performFindPanelAction(_:)), "f", tag: Int(NSTextFinder.Action.showFindInterface.rawValue))
        add(fm, String(localized: "Find and Replace…"), #selector(NSTextView.performFindPanelAction(_:)), "f", [.command, .option],
            tag: Int(NSTextFinder.Action.showReplaceInterface.rawValue))
        add(fm, String(localized: "Find Next"), #selector(NSTextView.performFindPanelAction(_:)), "g", tag: Int(NSTextFinder.Action.nextMatch.rawValue))
        add(fm, String(localized: "Find Previous"), #selector(NSTextView.performFindPanelAction(_:)), "g", [.command, .shift],
            tag: Int(NSTextFinder.Action.previousMatch.rawValue))
        add(fm, String(localized: "Use Selection for Find"), #selector(NSTextView.performFindPanelAction(_:)), "e",
            tag: Int(NSTextFinder.Action.setSearchString.rawValue))
        add(fm, String(localized: "Jump to Selection"), #selector(NSTextView.centerSelectionInVisibleArea(_:)), "j")
        find.submenu = fm
        m.addItem(find)
        let spelling = NSMenuItem(title: String(localized: "Spelling and Grammar"), action: nil, keyEquivalent: "")
        let sm = NSMenu(title: String(localized: "Spelling and Grammar"))
        add(sm, String(localized: "Show Spelling and Grammar"), #selector(NSText.showGuessPanel(_:)), ":")
        add(sm, String(localized: "Check Document Now"), #selector(NSText.checkSpelling(_:)), ";")
        sm.addItem(.separator())
        add(sm, String(localized: "Check Spelling While Typing"), #selector(NSTextView.toggleContinuousSpellChecking(_:)))
        add(sm, String(localized: "Check Grammar With Spelling"), #selector(NSTextView.toggleGrammarChecking(_:)))
        add(sm, String(localized: "Correct Spelling Automatically"), #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)))
        spelling.submenu = sm
        m.addItem(spelling)
        let subs = NSMenuItem(title: String(localized: "Substitutions"), action: nil, keyEquivalent: "")
        let subm = NSMenu(title: String(localized: "Substitutions"))
        add(subm, String(localized: "Show Substitutions"), #selector(NSTextView.orderFrontSubstitutionsPanel(_:)))
        subm.addItem(.separator())
        add(subm, String(localized: "Smart Copy/Paste"), #selector(NSTextView.toggleSmartInsertDelete(_:)))
        add(subm, String(localized: "Smart Quotes"), #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:)))
        add(subm, String(localized: "Smart Dashes"), #selector(NSTextView.toggleAutomaticDashSubstitution(_:)))
        add(subm, String(localized: "Smart Links"), #selector(NSTextView.toggleAutomaticLinkDetection(_:)))
        add(subm, String(localized: "Text Replacement"), #selector(NSTextView.toggleAutomaticTextReplacement(_:)))
        subs.submenu = subm
        m.addItem(subs)
        let transform = NSMenuItem(title: String(localized: "Transformations"), action: nil, keyEquivalent: "")
        let tm = NSMenu(title: String(localized: "Transformations"))
        add(tm, String(localized: "Make Upper Case"), #selector(NSResponder.uppercaseWord(_:)))
        add(tm, String(localized: "Make Lower Case"), #selector(NSResponder.lowercaseWord(_:)))
        add(tm, String(localized: "Capitalize"), #selector(NSResponder.capitalizeWord(_:)))
        transform.submenu = tm
        m.addItem(transform)
        let speech = NSMenuItem(title: String(localized: "Speech"), action: nil, keyEquivalent: "")
        let spm = NSMenu(title: String(localized: "Speech"))
        add(spm, String(localized: "Start Speaking"), #selector(NSTextView.startSpeaking(_:)))
        add(spm, String(localized: "Stop Speaking"), #selector(NSTextView.stopSpeaking(_:)))
        speech.submenu = spm
        m.addItem(speech)
        m.addItem(.separator())
        add(m, String(localized: "Clear Dot"), #selector(AppCommands.clearDot(_:)), "\u{8}", [.command, .option], target: c)
        add(m, String(localized: "Clear All Dots…"), #selector(AppCommands.clearAllDots(_:)), target: c)
        return m
    }

    private static func formatMenu(_ c: AppCommands) -> NSMenu {
        let m = NSMenu(title: String(localized: "Format"))
        add(m, String(localized: "Rich Text / Plain Text"), #selector(AppCommands.toggleRichText(_:)), "t", [.command, .shift], target: c)
        m.addItem(.separator())
        add(m, String(localized: "Bold"), #selector(NotletTextView.notletToggleBold(_:)), "b")
        add(m, String(localized: "Italic"), #selector(NotletTextView.notletToggleItalic(_:)), "i")
        add(m, String(localized: "Underline"), #selector(NSText.underline(_:)), "u")
        add(m, String(localized: "Strikethrough"), #selector(NotletTextView.notletToggleStrikethrough(_:)), "x", [.command, .shift])
        add(m, String(localized: "Code"), #selector(NotletTextView.notletToggleCode(_:)))
        let heading = NSMenuItem(title: String(localized: "Heading"), action: nil, keyEquivalent: "")
        let hm = NSMenu(title: String(localized: "Heading"))
        add(hm, String(localized: "Title"), #selector(NotletTextView.notletSetHeading(_:)), tag: 1)
        add(hm, String(localized: "Heading"), #selector(NotletTextView.notletSetHeading(_:)), tag: 2)
        add(hm, String(localized: "Subheading"), #selector(NotletTextView.notletSetHeading(_:)), tag: 3)
        add(hm, String(localized: "Body"), #selector(NotletTextView.notletSetHeading(_:)), tag: 0)
        heading.submenu = hm
        m.addItem(heading)
        m.addItem(.separator())
        add(m, String(localized: "Add Link…"), #selector(NotletTextView.editLink(_:)), "k")
        add(m, String(localized: "Checkbox"), #selector(NotletTextView.notletInsertCheckbox(_:)), "l", [.command, .shift])
        let divider = add(m, String(localized: "Divider"), #selector(NotletTextView.notletInsertDivider(_:)), "-", [.command, .shift])
        divider.tag = -1
        let styles = NSMenuItem(title: String(localized: "Divider Style"), action: nil, keyEquivalent: "")
        styles.submenu = DividerMenu.make()
        m.addItem(styles)
        m.addItem(.separator())
        add(m, String(localized: "Indent"), #selector(NSResponder.insertTab(_:)), "\t", [])
        add(m, String(localized: "Outdent"), #selector(NSResponder.insertBacktab(_:)), "\t", [.shift])
        m.addItem(.separator())
        add(m, String(localized: "Bigger"), #selector(AppCommands.zoomIn(_:)), "+", target: c)
        let alt = add(m, String(localized: "Bigger"), #selector(AppCommands.zoomIn(_:)), "=", target: c)
        alt.isAlternate = false
        alt.isHidden = true
        alt.allowsKeyEquivalentWhenHidden = true
        add(m, String(localized: "Smaller"), #selector(AppCommands.zoomOut(_:)), "-", target: c)
        add(m, String(localized: "Actual Size"), #selector(AppCommands.zoomReset(_:)), "0", target: c)
        return m
    }

    private static func dotMenu(_ c: AppCommands) -> NSMenu {
        let m = NSMenu(title: String(localized: "Dot"))
        for i in 0..<9 {
            add(m, String(localized: "Dot \(i + 1)"), #selector(AppCommands.selectDotByTag(_:)), "\(i + 1)", target: c, tag: i)
        }
        m.addItem(.separator())
        add(m, String(localized: "Previous Dot"), #selector(AppCommands.previousDot(_:)), "[", target: c)
        add(m, String(localized: "Next Dot"), #selector(AppCommands.nextDot(_:)), "]", target: c)
        let prevTab = add(m, String(localized: "Previous Dot"), #selector(AppCommands.previousDot(_:)), "\t", [.control, .shift], target: c)
        prevTab.isHidden = true
        prevTab.allowsKeyEquivalentWhenHidden = true
        let nextTab = add(m, String(localized: "Next Dot"), #selector(AppCommands.nextDot(_:)), "\t", [.control], target: c)
        nextTab.isHidden = true
        nextTab.allowsKeyEquivalentWhenHidden = true
        m.addItem(.separator())
        add(m, String(localized: "New Dot"), #selector(AppCommands.newDot(_:)), target: c)
        add(m, String(localized: "Rename Dot…"), #selector(AppCommands.renameDot(_:)), "r", target: c)
        let color = NSMenuItem(title: String(localized: "Change Color"), action: nil, keyEquivalent: "")
        let cm = NSMenu()
        for (i, id) in DotColorID.allCases.enumerated() {
            let item = add(cm, id.localizedName.capitalized, #selector(AppCommands.setColorByTag(_:)), target: c, tag: i)
            item.image = ColorSwatch.image(id.nsColor)
        }
        cm.addItem(.separator())
        add(cm, String(localized: "Custom…"), #selector(AppCommands.customColorForActiveDot(_:)), target: c)
        color.submenu = cm
        m.addItem(color)
        add(m, String(localized: "Show Dot Names"), #selector(AppCommands.toggleDotNames(_:)), target: c)
        m.addItem(.separator())
        add(m, String(localized: "Delete Dot…"), #selector(AppCommands.deleteDot(_:)), "\u{8}", target: c)
        return m
    }

    private static func viewMenu(_ c: AppCommands) -> NSMenu {
        let m = NSMenu(title: String(localized: "View"))
        add(m, String(localized: "Pin on Top"), #selector(AppCommands.togglePin(_:)), "p", [.command, .shift], target: c)
        add(m, String(localized: "Open as Window"), #selector(AppCommands.toggleDetach(_:)), "d", [.command, .option], target: c)
        m.addItem(.separator())
        for (i, preset) in AppSettings.PanelSize.allCases.enumerated() {
            add(m, preset.title, #selector(AppCommands.setSizePreset(_:)), "\(i + 1)", [.command, .option], target: c, tag: i)
        }
        m.addItem(.separator())
        add(m, String(localized: "Show Word Count"), #selector(AppCommands.toggleFooter(_:)), target: c)
        add(m, String(localized: "Keyboard Shortcuts"), #selector(AppCommands.showCheatSheet(_:)), "/", target: c)
        return m
    }

    private static func windowMenu() -> NSMenu {
        let m = NSMenu(title: String(localized: "Window"))
        add(m, String(localized: "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m")
        add(m, String(localized: "Zoom"), #selector(NSWindow.performZoom(_:)))
        return m
    }

    private static func helpMenu(_ c: AppCommands) -> NSMenu {
        let m = NSMenu(title: String(localized: "Help"))
        add(m, String(localized: "Notlet Keyboard Shortcuts"), #selector(AppCommands.showHelp(_:)), target: c)
        add(m, String(localized: "Welcome Tour"), #selector(AppCommands.showWelcome(_:)), target: c)
        m.addItem(.separator())
        add(m, String(localized: "Report a Problem…"), #selector(AppCommands.reportProblem(_:)), target: c)
        return m
    }
}

extension AppCommands: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(selectDotByTag(_:)):
            let dots = model.dots
            guard dots.indices.contains(menuItem.tag) else { menuItem.title = String(localized: "Dot \(menuItem.tag + 1)"); return false }
            let dot = dots[menuItem.tag]
            menuItem.title = dot.displayName
            menuItem.image = ColorSwatch.image(dot.nsColor)
            menuItem.state = dot.id == model.activeDotID ? .on : .off
        case #selector(togglePin(_:)):
            menuItem.title = model.settings.isPinned ? String(localized: "Unpin") : String(localized: "Pin on Top")
            return !model.settings.isDetached
        case #selector(toggleDetach(_:)):
            menuItem.title = model.settings.isDetached ? String(localized: "Return to Menu Bar") : String(localized: "Open as Window")
        case #selector(toggleRichText(_:)):
            menuItem.title = (model.activeDot?.isRichText ?? true) ? String(localized: "Make Plain Text") : String(localized: "Make Rich Text")
        case #selector(toggleDotNames(_:)):
            menuItem.state = model.settings.showDotNames ? .on : .off
        case #selector(toggleFooter(_:)):
            menuItem.state = model.settings.showFooter ? .on : .off
        case #selector(checkForUpdates(_:)):
            return macloving.updates.canCheckForUpdates
        case #selector(newDot(_:)):
            return model.dots.count < NoteStore.hardCap
        case #selector(deleteDot(_:)):
            return model.dots.count > 1
        case #selector(setColorByTag(_:)):
            let color = DotColorID.allCases[menuItem.tag]
            menuItem.state = model.activeDot?.colorID == color && model.activeDot?.customHex == nil ? .on : .off
        case #selector(setSizePreset(_:)):
            let preset = AppSettings.PanelSize.allCases[menuItem.tag]
            menuItem.state = model.settings.panelSize == preset.size ? .on : .off
        default:
            break
        }
        return true
    }
}
