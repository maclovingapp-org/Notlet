import AppKit
import SwiftData
import Testing
@testable import Notlet

/// Ways a note's text or pictures could be lost.
@MainActor
@Suite(.serialized)
struct DataSafetyTests {
    private func makeModel() -> (AppModel, () -> Void) {
        let name = "NotletTests.safety.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        let model = AppModel(settings: AppSettings(defaults: suite), inMemory: true)
        model.start()
        return (model, { suite.removePersistentDomain(forName: name) })
    }

    private func type(_ text: String, in page: EditorPage) {
        page.textView.setSelectedRange(NSRange(location: page.textView.textStorage?.length ?? 0, length: 0))
        page.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    @Test func slowBackgroundSaveNeverOverwritesANewerOne() async throws {
        let (model, cleanup) = makeModel()
        defer { cleanup() }
        let id = try #require(model.dots.first?.id)
        let page = try #require(model.editor.page(for: id))
        type(String(repeating: "A long line of text to make encoding slow.\n", count: 4_000), in: page)
        let background = Task { await model.editor.save(page) }
        await Task.yield()                       // the old text is now being encoded
        type("LAST WORDS", in: page)
        model.editor.flushAll()                  // panel hidden, app quit…
        await background.value
        #expect(model.dotModel(id)?.note?.plainText.hasSuffix("LAST WORDS") == true)
        #expect(!page.isDirty)
    }

    @Test func overlappingSavesEndWithTheLatestText() async throws {
        let (model, cleanup) = makeModel()
        defer { cleanup() }
        let id = try #require(model.dots.first?.id)
        let page = try #require(model.editor.page(for: id))
        var saves: [Task<Void, Never>] = []
        for i in 0..<20 {
            type("edit \(i)\n", in: page)
            saves.append(Task { await model.editor.save(page) })
            if i % 3 == 0 { await Task.yield() }
        }
        for save in saves { await save.value }
        model.editor.flushAll()
        #expect(model.dotModel(id)?.note?.plainText == page.textView.string)
        #expect(!page.isDirty)
    }

    @Test func aSyncedVersionIsKeptWhenALocalSaveLandsFirst() async throws {
        let (model, cleanup) = makeModel()
        defer { cleanup() }
        let id = try #require(model.dots.first?.id)
        let page = try #require(model.editor.page(for: id))
        type("shared", in: page)
        model.editor.flushAll()
        type(" and local", in: page)
        // iCloud updates the note, and the pending save runs before the app hears about it.
        let note = try #require(model.dotModel(id)?.note)
        note.plainText = "typed on the other Mac"
        note.rtfData = nil
        note.updatedAt = .now
        note.deviceID = "another-mac"
        model.editor.flushAll()
        #expect(note.plainText == "shared and local")
        var copies: [String] = []
        for _ in 0..<100 where copies.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
            for snapshot in await BackupStore.shared.list(dotID: id) where snapshot.reason == .conflictRemote {
                copies.append(await BackupStore.shared.contents(of: snapshot).markdown)
            }
        }
        #expect(copies == ["typed on the other Mac"])
    }

    @Test func unreadableRichTextFallsBackToTheMarkdownCopy() throws {
        let (model, cleanup) = makeModel()
        defer { cleanup() }
        let id = try #require(model.dots.first?.id)
        let note = try #require(model.dotModel(id)?.note)
        note.rtfData = Data("damaged".utf8)
        note.plainText = "**still** here"
        let page = try #require(model.editor.page(for: id))
        #expect(page.textView.string == "still here")
    }

    // MARK: iCloud delivers a dot, its note and its pictures separately and in any order

    @Test func dotsWaitingForTheirNoteAreLeftAlone() throws {
        let (model, cleanup) = makeModel()
        defer { cleanup() }
        let store = model.store
        let later = Date.now.addingTimeInterval(3600)
        let arriving = DotColorID.defaults.enumerated().map { i, color in
            let dot = Dot(order: 10 + i, colorID: color, isRichText: true)
            dot.createdAt = later
            store.context.insert(dot)
            return dot
        }
        store.save()
        #expect(store.removeDuplicateDefaultDots() == 0)
        let dots = store.normalize(createMissingNotes: false)
        #expect(Set(arriving.map(\.id)).isSubset(of: Set(dots.map(\.id))))
        #expect(arriving.allSatisfy { $0.note == nil }, "an empty note would replace the one still on its way")
    }

    @Test func cleanUpKeepsPicturesThatAreStillNeeded() throws {
        let (model, cleanup) = makeModel()
        defer { cleanup() }
        let store = model.store
        let first = try #require(model.dots.first?.id)
        let dot = try #require(model.dotModel(first))
        func old(_ name: String) throws -> UUID {
            let id = store.addAttachment(to: dot, data: Data(name.utf8), utType: "public.png", filename: "\(name).png")
            try #require(store.attachment(id: id)).createdAt = .now.addingTimeInterval(-90 * 86_400)
            return id
        }
        let shown = try old("shown"), inBackup = try old("backup"), waiting = try old("waiting"), unused = try old("unused")
        store.attachment(id: waiting)?.note = nil
        dot.note?.plainText = "![](\(NotletLinkScheme.attachmentURL(shown)))"
        store.save()
        #expect(store.hasGarbageCandidates(retentionDays: 30))
        store.collectGarbage(retentionDays: 30, alsoReferenced: [inBackup], keepUnlinked: true)
        #expect(store.attachment(id: shown) != nil)
        #expect(store.attachment(id: inBackup) != nil)
        #expect(store.attachment(id: waiting) != nil)
        #expect(store.attachment(id: unused) == nil)
    }

    @Test func backupsReportThePicturesTheyUse() async {
        let picture = UUID(), dot = UUID()
        await BackupStore.shared.write(dotID: dot, dotName: "x", markdown: "a ![](\(NotletLinkScheme.attachmentURL(picture)))", rtf: nil)
        #expect(await BackupStore.shared.referencedAttachmentIDs().contains(picture))
    }

    @Test func damagedStoreIsMovedAsideWithItsPictures() throws {
        let fm = FileManager.default
        let store = PersistenceController.storeURL
        let support = PersistenceController.externalDataURL
        #expect(store.path.contains("NotletTests-"), "never the real notes")
        let picture = Data((0..<2_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        do {
            let first = PersistenceController(syncEnabled: false)
            let notes = NoteStore(context: first.container.mainContext)
            let dot = try #require(notes.prepare(defaultRichText: true).first)
            _ = notes.addAttachment(to: dot, data: picture, utType: "public.png", filename: "p.png")
        }
        #expect(fm.fileExists(atPath: support.path))
        for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: store.path + suffix) }
        try Data(repeating: 0x41, count: 100_000).write(to: store)
        let second = PersistenceController(syncEnabled: false)
        let recovered = try #require(second.recoveredStoreURL)
        #expect(fm.fileExists(atPath: recovered.appendingPathComponent(store.lastPathComponent).path))
        #expect(fm.fileExists(atPath: recovered.appendingPathComponent(support.lastPathComponent).path))
    }
}

struct UntrustedInputTests {
    private func file(_ name: String, _ data: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NotletInput-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    @Test func linksOpenOnlyWhatIsSafe() throws {
        func action(_ s: String) -> LinkPolicy.Action { LinkPolicy.action(for: URL(string: s)!) }
        #expect(action("https://example.com") == .open)
        #expect(action("mailto:a@example.com") == .open)
        #expect(action("message://abc") == .open)
        #expect(action("javascript:alert(1)") == .ignore)
        #expect(action("data:text/html,x") == .ignore)
        #expect(action("file:///System/Applications/Calculator.app") == .reveal)
        #expect(action("file:///System/Applications/Calculator.app/") == .reveal)
        #expect(action("file:///bin/ls") == .reveal)
        #expect(LinkPolicy.action(for: try file("run.command", Data("#!/bin/sh".utf8))) == .reveal)
        #expect(LinkPolicy.action(for: try file("x.fileloc", Data())) == .reveal)
        let document = try file("notes.pdf", Data())
        #expect(LinkPolicy.action(for: document) == .open)
        let disguised = document.deletingLastPathComponent().appendingPathComponent("report.pdf")
        try FileManager.default.createSymbolicLink(at: disguised, withDestinationURL: URL(fileURLWithPath: "/bin/ls"))
        #expect(LinkPolicy.action(for: disguised) == .reveal)
    }

    @Test func textFilesKeepTheirCharacters() throws {
        func text(_ data: Data) throws -> String? {
            guard case .markdown(let s) = FileImporter.read(try file("a.txt", data)) else { return nil }
            return s
        }
        #expect(try text(Data("héllo 🦊".utf8)) == "héllo 🦊")
        #expect(try text(Data([0x63, 0x61, 0x66, 0xE9])) == "café")           // Windows / Latin-1, even length
        #expect(try text("snö".data(using: .utf16)!) == "snö")                 // with byte-order mark
    }

    @Test func rtfFilesAreNeverReadAsWebPages() throws {
        let page = "<html><body><b>hi</b><img src=\"https://example.invalid/track.png\"></body></html>"
        guard case .markdown(let text) = FileImporter.read(try file("a.rtf", Data(page.utf8))) else { Issue.record("parsed as rich text"); return }
        #expect(text == page)
        guard case .rich(let rich) = FileImporter.read(try file("b.rtf", Data(#"{\rtf1\ansi {\b Hello}}"#.utf8))) else { Issue.record(); return }
        #expect(rich.string.hasPrefix("Hello"))
    }

    @Test func enormousTextFilesAreNotLoaded() throws {
        #expect(FileImporter.read(try file("big.log.txt", Data(count: FileImporter.maxBytes + 1))) == nil)
    }

    @MainActor @Test func pictureNamesCannotLeaveTheirFolder() {
        #expect(AttachmentStore.fileName(for: "../../Library/x.png", ext: "png") == "..-..-Library-x.png")
        #expect(AttachmentStore.fileName(for: "Screenshot 12/24.png", ext: "png") == "Screenshot 12-24.png")
        #expect(AttachmentStore.fileName(for: "", ext: "png") == nil)
    }
}
