import AppKit
import UniformTypeIdentifiers

extension AppModel {
    /// Imports files into a dot: text/Markdown/RTF content is appended, images become attachments.
    func importFiles(_ urls: [URL], into dotID: UUID?) {
        guard let dotID = dotID ?? activeDotID, let page = editor.page(for: dotID) else { return }
        var imported = 0
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let fragment = editor.fragment(forFile: url, rich: page.isRichText, dotID: dotID) {
                editor.insert(fragment: fragment, into: dotID, atEnd: true)
                imported += 1
            }
        }
        editor.flushAll()
        guard imported > 0 else {
            showToast(String(localized: "Notlet can import .md, .txt, .rtf and images."), symbol: "doc.badge.ellipsis")
            return
        }
        let name = dots.first { $0.id == dotID }?.displayName ?? ""
        showToast(imported == 1 ? String(localized: "Imported into \(name)") : String(localized: "Imported \(imported) files into \(name)"),
                  symbol: "square.and.arrow.down")
    }

    /// Drops onto a dot in the dot bar. Item providers call back on background queues, so the
    /// completion handlers are built by nonisolated helpers and hop back to the main actor.
    func handleDrop(_ providers: [NSItemProvider], into dotID: UUID) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self, completionHandler: Self.onMain { [weak self] (url: URL) in
                    self?.importFiles([url], into: dotID)
                })
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier, completionHandler: Self.onMain { [weak self] (data: Data) in
                    guard let self, let page = self.editor.page(for: dotID),
                          let fragment = self.editor.imageFragment(data: data, suggestedName: String(localized: "Dropped Image"),
                                                                   rich: page.isRichText, dotID: dotID) else { return }
                    self.editor.insert(fragment: fragment, into: dotID, atEnd: true)
                    self.editor.flushAll()
                })
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self, completionHandler: Self.onMain { [weak self] (text: String) in
                    self?.append(text, to: dotID)
                    self?.showToast(String(localized: "Added to \(self?.dots.first { $0.id == dotID }?.displayName ?? "")"), symbol: "tray.and.arrow.down")
                })
            }
        }
    }

    private nonisolated static func onMain<T: Sendable>(_ body: @escaping @MainActor @Sendable (T) -> Void) -> @Sendable (T?, (any Error)?) -> Void {
        { value, _ in
            guard let value else { return }
            Task { @MainActor in body(value) }
        }
    }
}
