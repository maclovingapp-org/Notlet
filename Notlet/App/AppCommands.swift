import AppKit
import MaclovingKit
import SwiftUI
import UniformTypeIdentifiers

/// App-level actions: the target of menu items, toolbar buttons, hotkeys, Services and intents.
/// Text formatting commands go to the first responder (the editor) instead.
@MainActor
final class AppCommands: NSObject {
    let model: AppModel
    weak var windows: WindowManager?
    let screenshots = ScreenshotService()
    /// Sparkle updates from macloving.app (Notlet is a free app: no sign-in, no licence).
    let macloving = Macloving(appSlug: "notlet")
    lazy var notes = AppleNotesExporter(model: model)
    private var colorTargetDot: UUID?

    init(model: AppModel) {
        self.model = model
    }

    // MARK: Panel

    @objc func togglePanel(_ sender: Any?) { model.togglePanel() }
    @objc func showPanel(_ sender: Any?) { model.showPanel() }
    @objc func hidePanel(_ sender: Any?) { model.hidePanel() }
    @objc func togglePin(_ sender: Any?) { model.panel?.togglePin() }
    @objc func toggleDetach(_ sender: Any?) { model.panel?.toggleDetach() }
    @objc func setSizePreset(_ sender: NSMenuItem) {
        let presets = AppSettings.PanelSize.allCases
        if presets.indices.contains(sender.tag) { model.panel?.setSize(presets[sender.tag]) }
    }
    @objc func showCheatSheet(_ sender: Any?) {
        if !(model.panel?.isVisible ?? false) { model.showPanel() }
        Motion.animate(Motion.spring) { model.overlay = model.overlay == .cheatSheet ? nil : .cheatSheet }
    }
    @objc func toggleFooter(_ sender: Any?) { model.settings.showFooter.toggle() }

    // MARK: Dots

    @objc func newDot(_ sender: Any?) { model.addDot() }
    @objc func renameDot(_ sender: Any?) {
        if let id = model.activeDotID { Motion.animate(Motion.spring) { model.overlay = .rename(id) } }
    }
    @objc func deleteDot(_ sender: Any?) { model.requestDelete() }
    @objc func selectDotByTag(_ sender: NSMenuItem) { model.selectDot(index: sender.tag) }
    @objc func previousDot(_ sender: Any?) { model.selectPreviousDot() }
    @objc func nextDot(_ sender: Any?) { model.selectNextDot() }
    @objc func toggleDotNames(_ sender: Any?) { model.settings.showDotNames.toggle() }
    @objc func toggleRichText(_ sender: Any?) { model.toggleRichText() }
    @objc func clearDot(_ sender: Any?) { model.clearDot() }
    @objc func clearAllDots(_ sender: Any?) {
        if !(model.panel?.isVisible ?? false) { model.showPanel() }
        model.overlay = .confirmClearAll
    }
    @objc func zoomIn(_ sender: Any?) { model.zoom(1) }
    @objc func zoomOut(_ sender: Any?) { model.zoom(-1) }
    @objc func zoomReset(_ sender: Any?) { model.zoom(nil) }

    @objc func setColorByTag(_ sender: NSMenuItem) {
        guard let id = model.activeDotID, DotColorID.allCases.indices.contains(sender.tag) else { return }
        model.setColor(id, colorID: DotColorID.allCases[sender.tag])
    }

    @objc func customColorForActiveDot(_ sender: Any?) {
        if let id = model.activeDotID { pickCustomColor(for: id) }
    }

    func pickCustomColor(for dotID: UUID) {
        colorTargetDot = dotID
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = model.dots.first { $0.id == dotID }?.nsColor ?? .systemBlue
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        panel.isContinuous = true
        panel.level = .floating
        panel.orderFront(nil)
    }

    @objc private func colorPanelChanged(_ sender: NSColorPanel) {
        guard let id = colorTargetDot else { return }
        model.setColor(id, colorID: nil, customHex: sender.color.hexString)
    }

    // MARK: Windows

    @objc func showSettings(_ sender: Any?) { showSettings(pane: nil) }
    func showSettings(pane: SettingsPane?) { windows?.showSettings(pane: pane) }
    @objc func showAbout(_ sender: Any?) { MaclovingAbout.show() }
    @objc func checkForUpdates(_ sender: Any?) { macloving.updates.checkForUpdates() }
    @objc func reportProblem(_ sender: Any?) { NSWorkspace.shared.open(macloving.baseURL.appendingPathComponent("support")) }
    @objc func showWhatsNew(_ sender: Any?) { windows?.showWhatsNew() }
    @objc func showWelcome(_ sender: Any?) { windows?.showOnboarding() }
    @objc func showHelp(_ sender: Any?) {
        model.showPanel()
        model.overlay = .cheatSheet
    }

    // MARK: Import / export / print

    @objc func importFile(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText, .rtf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.title = String(localized: "Import into Dot")
        model.runModalPanel {
            if panel.runModal() == .OK {
                model.importFiles(panel.urls, into: model.activeDotID)
            }
        }
    }

    @objc func exportActive(_ sender: Any?) {
        guard let id = model.activeDotID else { return }
        model.editor.flushAll()
        FileExporter.export(dotID: id, model: model)
    }

    @objc func printActive(_ sender: Any?) {
        guard let id = model.activeDotID else { return }
        NotePrinter.print(dotID: id, model: model)
    }

    // MARK: Screenshots

    @objc func captureScreenshot(_ sender: Any?) { capture(.region) }
    @objc func captureRegion(_ sender: Any?) { capture(.region) }
    @objc func captureWindow(_ sender: Any?) { capture(.window) }
    @objc func captureDisplay(_ sender: Any?) { capture(.display) }

    func capture(_ mode: ScreenshotService.Mode) {
        Task { await performCapture(mode) }
    }

    func performCapture(_ mode: ScreenshotService.Mode) async {
        guard let panel = model.panel else { return }
        let wasVisible = panel.isVisible
        if wasVisible {
            panel.hide()
            try? await Task.sleep(for: .milliseconds(220))
        }
        let image = await screenshots.capture(mode)
        guard let image else {
            if wasVisible { panel.show() }
            return
        }
        if model.settings.screenshotSound { ScreenshotService.playShutter() }
        var final = image
        if model.settings.screenshotDownscale, let screen = NSScreen.main {
            let maxWidth = screen.frame.width * 2
            if CGFloat(image.width) > maxWidth, let scaled = ImageEncoder.scaled(image, by: maxWidth / CGFloat(image.width)) {
                final = scaled
            }
        }
        let format = model.settings.screenshotFormat
        let sendable = SendableImage(image: final)
        guard let encoded = await Task.detached(priority: .userInitiated, operation: { ImageEncoder.encode(sendable.image, format: format) }).value else {
            model.showToast(String(localized: "Couldn’t save the screenshot."), symbol: "exclamationmark.triangle")
            return
        }
        guard let dotID = model.activeDotID, let dot = model.dotModel(dotID) else { return }
        if !panel.isVisible { panel.show() }
        model.editor.show(dotID: dotID, animated: false)
        let name = String(localized: "Screenshot \(Date.now.formatted(date: .abbreviated, time: .shortened))")
        let ext = encoded.type.preferredFilenameExtension ?? "png"
        let attachmentID = model.store.addAttachment(to: dot, data: encoded.data, utType: encoded.type.identifier, filename: "\(name).\(ext)")
        let rich = model.editor.activePage?.isRichText ?? true
        let fragment = model.editor.fragment(forAttachment: attachmentID, data: encoded.data, pixelSize: encoded.pixelSize, name: name, rich: rich)
        let line = NSMutableAttributedString(attributedString: fragment)
        line.append(NSAttributedString(string: "\n", attributes: model.editor.activeTextView?.baseAttributes() ?? [:]))
        model.editor.insertAtCursor(line)
        model.editor.flushAll()
        model.showToast(String(localized: "Captured"), symbol: "camera.viewfinder", actions: [
            (String(localized: "Copy"), { [weak self] in self?.model.editor.copyImage(attachmentID: attachmentID) }),
            (String(localized: "Send to Notes"), { [weak self] in self?.sendToNotes(nil) }),
        ], duration: 6)
    }

    // MARK: Apple Notes

    @objc func sendToNotes(_ sender: Any?) {
        guard let id = model.activeDotID else { return }
        model.editor.flushAll()
        var attributed = model.editor.attributedText(of: id) ?? NSAttributedString()
        if let tv = model.editor.activeTextView, tv.selectedRange().length > 0, let storage = tv.textStorage {
            let sel = storage.attributedSubstring(from: tv.selectedRange())
            attributed = tv.isRichMode ? sel : AttributedMarkdown.attributedString(fromMarkdown: sel.string, style: model.editor.textStyle,
                                                                                    imageProvider: { [weak self] in self?.model.editor.imageAttachment(id: $0) })
        }
        guard attributed.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            model.showToast(String(localized: "Nothing to send yet."), symbol: "note.text")
            return
        }
        send(attributed)
    }

    @objc func sendAllToNotes(_ sender: Any?) {
        model.editor.flushAll()
        let out = NSMutableAttributedString()
        let style = model.editor.textStyle
        for dot in model.dots where !dot.isEmpty {
            guard let text = model.editor.attributedText(of: dot.id) else { continue }
            if out.length > 0 {
                out.append(NSAttributedString(string: "\n"))
                out.append(AttributedMarkdown.attributedString(from: [MDBlock(kind: .divider(.thin))], style: style))
                out.append(NSAttributedString(string: "\n"))
            }
            out.append(AttributedMarkdown.attributedString(from: [MDBlock(kind: .heading(2), spans: [.text(dot.displayName)])], style: style))
            out.append(NSAttributedString(string: "\n"))
            out.append(text)
        }
        guard out.length > 0 else {
            model.showToast(String(localized: "All dots are empty."), symbol: "note.text")
            return
        }
        let titled = NSMutableAttributedString(attributedString: AttributedMarkdown.attributedString(
            from: [MDBlock(kind: .heading(1), spans: [.text(String(localized: "Notlet — \(Date.now.formatted(date: .abbreviated, time: .shortened))"))])],
            style: style))
        titled.append(NSAttributedString(string: "\n"))
        titled.append(out)
        send(titled)
    }

    private func send(_ attributed: NSAttributedString) {
        if model.settings.notesInstantSend {
            Task { await sendInstantly(attributed) }
        } else {
            notes.sendViaShareService(attributed, from: model.panel?.activeWindow?.contentView)
        }
    }

    private func sendInstantly(_ attributed: NSAttributedString) async {
        let status = await Task.detached { AppleNotesExporter.automationStatus(askUserIfNeeded: false) }.value
        guard status == .allowed || status == .notDetermined else {
            model.showToast(String(localized: "Notlet isn’t allowed to control Notes. Using the share sheet instead."),
                            symbol: "hand.raised", actions: [(String(localized: "Fix…"), { [weak self] in self?.showSettings(pane: .appleNotes) })])
            notes.sendViaShareService(attributed, from: model.panel?.activeWindow?.contentView)
            return
        }
        let payload = AppleNotesExporter.payload(from: attributed)
        let blocks = AttributedMarkdown.blocks(from: payload.attributed, source: .live)
        let html = HTMLRenderer.html(from: blocks) { [weak self] id in
            guard let a = self?.model.store.attachment(id: id), let data = a.cloudAssetData else { return nil }
            return (data, UTType(a.utType)?.preferredMIMEType ?? "image/png")
        }
        let result = await notes.sendInstantly(title: payload.title, html: html, folder: model.settings.notesFolder)
        switch result {
        case .success:
            model.showToast(String(localized: "Sent to Apple Notes"), symbol: "checkmark.circle")
            if model.settings.notesOpenAfterSending { notes.openNotes() }
        case .failure(.notPermitted):
            model.showToast(String(localized: "Notes access was denied. Using the share sheet instead."), symbol: "hand.raised")
            notes.sendViaShareService(attributed, from: model.panel?.activeWindow?.contentView)
        case .failure(.scriptFailed(let message)):
            model.showToast(String(localized: "Couldn’t send to Notes: \(message)"), symbol: "exclamationmark.triangle")
        }
    }

    // MARK: Services ("Add to Notlet") — also handles text dropped on the Dock icon

    @objc func addToNotlet(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        if let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            model.importFiles(urls, into: model.activeDotID)
            return
        }
        if let rtf = pboard.data(forType: .rtf), let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            model.append(AttributedMarkdown.markdown(from: attributed, source: .foreign))
            return
        }
        if let text = pboard.string(forType: .string) {
            model.append(text)
            return
        }
        if let url = pboard.readObjects(forClasses: [NSURL.self], options: nil)?.first as? URL {
            model.append(url.absoluteString)
            return
        }
        error.pointee = String(localized: "Notlet couldn’t read the selection.") as NSString
    }
}

struct SendableImage: @unchecked Sendable {
    let image: CGImage
}
