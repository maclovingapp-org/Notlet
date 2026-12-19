import AppKit
import UniformTypeIdentifiers

/// Sends notes to Apple Notes.
///
/// Default (no permission): the system share extension `com.apple.Notes.SharingExtension` with the
/// note as an attributed string (images inline). Opt-in "Send instantly": Apple Events to Notes,
/// which macOS gates behind a one-time Automation prompt the user explicitly asked for.
@MainActor
final class AppleNotesExporter: NSObject, NSSharingServiceDelegate {
    static let shareServiceName = NSSharingService.Name("com.apple.Notes.SharingExtension")
    private weak var model: AppModel?
    private var retainedService: NSSharingService?

    init(model: AppModel) {
        self.model = model
    }

    struct Payload {
        var title: String
        var attributed: NSAttributedString
    }

    /// Title = first non-empty line (≤ 80 chars); body = the rest.
    static func payload(from attributed: NSAttributedString) -> Payload {
        let ns = attributed.string as NSString
        var titleRange = NSRange(location: NSNotFound, length: 0)
        var searchStart = 0
        while searchStart < ns.length {
            let line = ns.lineRange(for: NSRange(location: searchStart, length: 0))
            let text = ns.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\u{FFFC}", with: "")
            if !text.isEmpty { titleRange = line; break }
            searchStart = NSMaxRange(line)
        }
        guard titleRange.location != NSNotFound else {
            return Payload(title: String(localized: "Notlet"), attributed: attributed)
        }
        var title = AttributedMarkdown.readableText(from: attributed.attributedSubstring(from: titleRange))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for marker in ["☐ ", "☑ ", "• ", "◦ ", "▪ ", "– ", "‣ ", "→ "] where title.hasPrefix(marker) { title.removeFirst(marker.count) }
        if title.count > 80 { title = String(title.prefix(79)) + "…" }
        let bodyStart = NSMaxRange(titleRange)
        let body = attributed.attributedSubstring(from: NSRange(location: bodyStart, length: ns.length - bodyStart))
        return Payload(title: title, attributed: body)
    }

    // MARK: Share-sheet route (no permission)

    func sendViaShareService(_ attributed: NSAttributedString, from view: NSView?) {
        let items = shareItems(attributed)
        if let service = NSSharingService(named: Self.shareServiceName), service.canPerform(withItems: items) {
            service.delegate = self
            retainedService = service
            model?.panel?.suppressAutoHide += 1
            service.perform(withItems: items)
            return
        }
        // Fallback: the standard share picker.
        guard let view = view ?? model?.panel?.activeWindow?.contentView else { return }
        let picker = NSSharingServicePicker(items: items)
        picker.delegate = self
        model?.panel?.suppressAutoHide += 1
        picker.show(relativeTo: NSRect(x: view.bounds.maxX - 60, y: view.bounds.maxY - 30, width: 1, height: 1), of: view, preferredEdge: .minY)
    }

    /// The attributed string with image attachments carrying real image data.
    private func shareItems(_ attributed: NSAttributedString) -> [Any] {
        let out = NSMutableAttributedString(attributedString: attributed)
        out.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: out.length))
        var replacements: [(NSRange, NSAttributedString)] = []
        out.enumerateAttribute(.attachment, in: NSRange(location: 0, length: out.length)) { value, range, _ in
            switch value {
            case let image as ImageAttachment:
                if let data = model?.attachments.data(for: image.attachmentID), let nsImage = NSImage(data: data) {
                    let a = NSTextAttachment()
                    a.image = nsImage
                    let maxW: CGFloat = 480
                    let size = nsImage.size
                    let scale = size.width > maxW ? maxW / size.width : 1
                    a.bounds = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
                    replacements.append((range, NSAttributedString(attachment: a)))
                }
            case let box as CheckboxAttachment:
                replacements.append((range, NSAttributedString(string: box.isChecked ? "☑" : "☐")))
            case is DividerAttachment:
                replacements.append((range, NSAttributedString(string: "———————")))
            default: break
            }
        }
        for (range, replacement) in replacements.reversed() { out.replaceCharacters(in: range, with: replacement) }
        return [out]
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        MainActor.assumeIsolated {
            finishShare()
            model?.showToast(String(localized: "Sent to Apple Notes"), symbol: "checkmark.circle")
            if model?.settings.notesOpenAfterSending == true { openNotes() }
        }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        let cancelled = (error as NSError).code == NSUserCancelledError
        MainActor.assumeIsolated {
            finishShare()
            if !cancelled { model?.showToast(String(localized: "Couldn’t send to Notes."), symbol: "exclamationmark.triangle") }
        }
    }

    private func finishShare() {
        retainedService = nil
        if let panel = model?.panel, panel.suppressAutoHide > 0 { panel.suppressAutoHide -= 1 }
    }

    func openNotes() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Notes") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    // MARK: Instant route (Apple Events, opt-in)

    enum AutomationStatus: Equatable { case notDetermined, allowed, denied, notesMissing }

    /// Checks (and with `askUserIfNeeded`, requests) permission to control Notes.
    nonisolated static func automationStatus(askUserIfNeeded: Bool) -> AutomationStatus {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Notes") != nil else { return .notesMissing }
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.Notes")
        guard let aeDesc = target.aeDesc else { return .notDetermined }
        let status = AEDeterminePermissionToAutomateTarget(aeDesc, typeWildCard, typeWildCard, askUserIfNeeded)
        switch Int(status) {
        case Int(noErr): return .allowed
        case -1743: return .denied            // errAEEventNotPermitted
        case -1744: return .notDetermined     // errAEEventWouldRequireUserConsent
        case -600: return askUserIfNeeded ? .notDetermined : .notDetermined // procNotFound: Notes not running
        default: return .notDetermined
        }
    }

    /// Creates the note directly in Notes. Runs off the main thread (AppleScript can block).
    func sendInstantly(title: String, html: String, folder: String) async -> Result<Void, NotesError> {
        let script = Self.appleScript(title: title, html: html, folder: folder)
        return await Task.detached(priority: .userInitiated) { () -> Result<Void, NotesError> in
            var error: NSDictionary?
            guard let apple = NSAppleScript(source: script) else { return .failure(.scriptFailed("compile")) }
            apple.executeAndReturnError(&error)
            if let error {
                let code = error[NSAppleScript.errorNumber] as? Int ?? 0
                if code == -1743 { return .failure(.notPermitted) }
                return .failure(.scriptFailed(error[NSAppleScript.errorMessage] as? String ?? "\(code)"))
            }
            return .success(())
        }.value
    }

    enum NotesError: Error, Equatable {
        case notPermitted
        case scriptFailed(String)
    }

    nonisolated static func appleScript(title: String, html: String, folder: String) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        let body = "<h1>\(HTMLRenderer.escape(title))</h1>" + html
        return """
        tell application "Notes"
            set targetFolder to missing value
            try
                set targetFolder to folder "\(esc(folder))" of default account
            end try
            if targetFolder is missing value then
                set newNote to make new note with properties {body:"\(esc(body))"}
            else
                set newNote to make new note at targetFolder with properties {body:"\(esc(body))"}
            end if
        end tell
        """
    }
}

/// Minimal HTML for Apple Notes' `body`: bold/italic/underline/strike, links, code, headings,
/// lists, checklists (as Notes checklists), dividers (`<hr>`) and inline images (data URLs).
enum HTMLRenderer {
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    @MainActor
    static func html(from blocks: [MDBlock], imageData: (UUID) -> (Data, String)?) -> String {
        var out = ""
        var openList: String?
        func closeList() { if let l = openList { out += "</\(l)>"; openList = nil } }
        for block in blocks {
            let inline = blockInline(block.spans, imageData: imageData)
            switch block.kind {
            case .divider:
                closeList(); out += "<hr>"
            case .heading(let level):
                closeList(); out += "<h\(level + 1)>\(inline)</h\(level + 1)>"
            case .list(let marker):
                let tag: String
                var item = inline
                switch marker {
                case .number: tag = "ol"
                case .bullet: tag = "ul"
                case .checkbox(let checked):
                    tag = "ul"
                    item = (checked ? "☑ " : "☐ ") + inline
                }
                if openList != tag { closeList(); out += "<\(tag)>"; openList = tag }
                let indent = block.level > 0 ? " style=\"margin-left:\(block.level * 24)px\"" : ""
                out += "<li\(indent)>\(item)</li>"
            case .paragraph:
                closeList()
                out += block.spans.isEmpty ? "<div><br></div>" : "<div>\(inline)</div>"
            }
        }
        closeList()
        return out
    }

    @MainActor
    private static func blockInline(_ spans: [MDSpan], imageData: (UUID) -> (Data, String)?) -> String {
        var out = ""
        for span in spans {
            var piece: String
            switch span.content {
            case .text(let t): piece = escape(t)
            case .image(let id, _):
                guard let (data, mime) = imageData(id) else { continue }
                piece = "<img src=\"data:\(mime);base64,\(data.base64EncodedString())\" style=\"max-width:100%\">"
            }
            if span.style.contains(.code) { piece = "<tt>\(piece)</tt>" }
            if span.style.contains(.bold) { piece = "<b>\(piece)</b>" }
            if span.style.contains(.italic) { piece = "<i>\(piece)</i>" }
            if span.style.contains(.underline) { piece = "<u>\(piece)</u>" }
            if span.style.contains(.strike) { piece = "<s>\(piece)</s>" }
            if let link = span.link { piece = "<a href=\"\(escape(link))\">\(piece)</a>" }
            out += piece
        }
        return out
    }
}

extension AppleNotesExporter: NSSharingServicePickerDelegate {
    nonisolated func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                                          delegateFor sharingService: NSSharingService) -> (any NSSharingServiceDelegate)? {
        self
    }

    nonisolated func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        if service == nil { MainActor.assumeIsolated { finishPicker() } }
    }

    /// Notes first, then the rest of the share picker.
    nonisolated func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                                          sharingServicesForItems items: [Any],
                                          proposedSharingServices proposedServices: [NSSharingService]) -> [NSSharingService] {
        let notes = proposedServices.filter { $0.title.localizedCaseInsensitiveContains("Notes") }
        return notes + proposedServices.filter { !notes.contains($0) }
    }

    private func finishPicker() {
        if let panel = model?.panel, panel.suppressAutoHide > 0 { panel.suppressAutoHide -= 1 }
    }
}
