#if DEBUG
import AppKit

/// DEBUG-only automation via `notlet://debug/<command>?…` URLs, used to script the verification
/// screenshots and measurements without synthesizing system-wide keystrokes. Compiled out of
/// Release builds.
@MainActor
enum DebugAutomation {
    static func handle(_ url: URL, model: AppModel, commands: AppCommands) -> Bool {
        guard url.host() == "debug" else { return false }
        let command = url.pathComponents.dropFirst().first ?? ""
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                               uniquingKeysWith: { $1 })
        let tv = model.editor.activeTextView
        switch command {
        case "show": model.showPanel()
        case "hide": model.panel?.hide()
        case "type":
            // Types character by character so smart bullets and IME-free paths are exercised.
            guard let tv, let text = query["text"] else { break }
            tv.window?.makeFirstResponder(tv)
            for ch in text {
                switch ch {
                case "\n": tv.insertNewline(nil)
                case "\t": tv.insertTab(nil)
                case "⇤": tv.insertBacktab(nil)
                default: tv.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0))
                }
            }
        case "paste":
            guard let tv, let text = query["text"] else { break }
            let pb = NSPasteboard(name: NSPasteboard.Name("notlet.debug"))
            pb.clearContents()
            pb.setString(text, forType: .string)
            tv.insertContents(of: pb, preferPlain: false)
        case "ime":
            // Simulates an input-method session: marked text, then commit. Smart bullets and
            // autosave must leave composition alone.
            guard let tv else { break }
            tv.window?.makeFirstResponder(tv)
            let marked = query["marked"] ?? "にほんご"
            tv.setMarkedText(marked, selectedRange: NSRange(location: (marked as NSString).length, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
            if query["commit"] != "0" {
                tv.insertText(query["text"] ?? "日本語", replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        case "select": model.selectDot(index: Int(query["index"] ?? "0") ?? 0)
        case "selectall": tv?.selectAll(nil)
        case "selectrange":
            let loc = Int(query["loc"] ?? "0") ?? 0, len = Int(query["len"] ?? "0") ?? 0
            tv?.setSelectedRange(NSRange(location: loc, length: len))
        case "bold": tv?.notletToggleBold(nil)
        case "italic": tv?.notletToggleItalic(nil)
        case "strike": tv?.notletToggleStrikethrough(nil)
        case "divider":
            let item = NSMenuItem(); item.tag = Int(query["style"] ?? "-1") ?? -1
            tv?.notletInsertDivider(item)
        case "checkbox": tv?.notletInsertCheckbox(nil)
        case "togglecheck":
            if let tv, let storage = tv.textStorage {
                var target: Int?
                storage.enumerateAttribute(.notletCheckbox, in: NSRange(location: 0, length: storage.length)) { v, r, stop in
                    if v != nil { target = r.location; stop.pointee = true }
                }
                if let target { tv.toggleCheckbox(at: target) }
            }
        case "undo": model.editor.activePage?.undoManager.undo()
        case "rich": model.toggleRichText()
        case "clear": model.clearDot()
        case "newdot": model.addDot()
        case "rename": if let id = model.activeDotID { model.renameDot(id, to: query["name"] ?? "") }
        case "overlay":
            switch query["name"] {
            case "cheatSheet": model.overlay = .cheatSheet
            case "sync": model.overlay = .syncDetails
            case "rename": model.overlay = model.activeDotID.map { .rename($0) }
            case "clearAll": model.overlay = .confirmClearAll
            default: model.overlay = nil
            }
        case "hover": model.hoveredDotID = model.dots[safe: Int(query["index"] ?? "0") ?? 0]?.id
        case "toast": model.showToast(query["text"] ?? "Captured", symbol: "camera.viewfinder",
                                      actions: [("Copy", {}), ("Send to Notes", {})], duration: 30)
        case "pin":
            let want = query["on"].map { $0 == "1" } ?? !model.settings.isPinned
            if model.settings.isPinned != want { model.panel?.togglePin() }
        case "detach": model.panel?.toggleDetach()
        case "size":
            if let preset = AppSettings.PanelSize(rawValue: query["preset"] ?? "") { model.panel?.setSize(preset) }
        case "appearance":
            model.settings.appearance = AppSettings.Appearance(rawValue: query["mode"] ?? "system") ?? .system
        case "setting":
            if let key = query["key"], let value = query["value"] { UserDefaults.standard.set(value, forKey: key) }
        case "names": model.settings.showDotNames = query["on"] == "1"
        case "footer": model.settings.showFooter = query["on"] != "0"
        case "longnote":
            let words = Int(query["words"] ?? "20000") ?? 20000
            let lorem = "Notlet keeps a tiny scratchpad in your menu bar with colored dots for quick notes and lists "
                .split(separator: " ").map(String.init)
            var md = "# Long note\n"
            var n = 0
            while n < words {
                var line = ""
                for _ in 0..<14 { line += lorem[n % lorem.count] + " "; n += 1 }
                md += (n % 280 == 0 ? "- " : "") + line + "\n"
            }
            if let id = model.activeDotID { model.setText(md, of: id) }
        case "dump":
            if let id = model.activeDotID {
                model.editor.flushAll()
                let out = FileManager.default.temporaryDirectory.appendingPathComponent("debug-dump.md")
                try? model.editor.markdown(of: id).write(to: out, atomically: true, encoding: .utf8)
            }
        case "importtmp":
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(query["dir"] ?? "bench-images")
            let urls = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            model.importFiles(urls, into: model.activeDotID)
        case "cycle":
            let n = Int(query["n"] ?? "100") ?? 100
            Task { @MainActor in
                for _ in 0..<n {
                    model.panel?.show()
                    try? await Task.sleep(for: .milliseconds(40))
                    model.panel?.hide()
                    try? await Task.sleep(for: .milliseconds(240))
                }
                LaunchMetrics.report("cycleDone", milliseconds: LaunchMetrics.residentMemoryMB())
            }
        case "factoryreset":
            // Hands the app over clean after verification: moves (never deletes) the local store
            // and backups into an archive folder, clears preferences, and quits.
            model.editor.flushAll()
            let fm = FileManager.default
            let base = PersistenceController.applicationSupportURL
            let archive = base.appendingPathComponent("Verification-Archive-\(Int(Date().timeIntervalSince1970))", isDirectory: true)
            try? fm.createDirectory(at: archive, withIntermediateDirectories: true)
            for item in (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
            where !item.lastPathComponent.hasPrefix("Verification-Archive") {
                try? fm.moveItem(at: item, to: archive.appendingPathComponent(item.lastPathComponent))
            }
            let caches = AttachmentStore.cacheDirectory
            try? fm.moveItem(at: caches, to: archive.appendingPathComponent("AttachmentCache"))
            if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
            UserDefaults.standard.synchronize()
            exit(0)
        case "metrics":
            LaunchMetrics.report("residentMB", milliseconds: LaunchMetrics.residentMemoryMB())
        case "onboardingnext": NotificationCenter.default.post(name: .init("NotletDebugOnboardingNext"), object: nil)
        case "restorelatest":
            Task {
                if let id = model.activeDotID,
                   let snap = await BackupStore.shared.list(dotID: id).first(where: { $0.reason == .autosave }) {
                    await model.restore(snap)
                }
            }
        case "whatsnew": commands.showWhatsNew(nil)
        case "welcome": commands.showWelcome(nil)
        case "settings":
            commands.showSettings(pane: SettingsPane(rawValue: query["pane"] ?? "general"))
        case "capture":
            commands.capture(ScreenshotService.Mode(rawValue: query["mode"] ?? "region") ?? .region)
        case "notes": commands.sendToNotes(nil)
        default: return false
        }
        return true
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
#endif
