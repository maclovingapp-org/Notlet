import AppKit
import Testing
@testable import Notlet

/// Very large notes and hostile text. Limits are generous: they catch quadratic work, not slow Macs.
@MainActor
@Suite(.serialized)
struct StressTests {
    private let style = TextStyle(fontSize: 14, lineHeightMultiple: 1.35, bulletGlyph: "•")

    private func ms(_ name: String, _ body: () throws -> Void) rethrows -> Double {
        let d = try ContinuousClock().measure(body)
        let value = Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
        print("STRESS \(name): \(String(format: "%.1f", value)) ms")
        return value
    }

    /// One line each; a paste or a synced note can contain any of these.
    @Test(arguments: [
        "[", "`a``b", "*a ", "**a", "a* ", "<u>", "[a](", "![", "\\[", "~~a", "_a", "<", "[[a](b)",
    ])
    func hostileLineIsParsedInBoundedTime(_ unit: String) {
        let line = String(repeating: unit, count: 20_000 / unit.count)
        #expect(ms("line \(unit)") { _ = MarkdownParser.parse(line) } < 1500)
    }

    @Test func deepNestingDoesNotOverflowTheStack() {
        let n = 20_000
        let tags = String(repeating: "<u>", count: n) + "x" + String(repeating: "</u>", count: n)
        let links = String(repeating: "[", count: n) + "x" + String(repeating: "](u)", count: n)
        for text in [tags, links] {
            #expect(ms("nested") { _ = MarkdownParser.parse(text) } < 3000)
        }
        // Ordinary nesting still works.
        #expect(MarkdownParser.parse("<b><i><u>x</u></i></b>")[0].spans == [.text("x", [.bold, .italic, .underline])])
    }

    @Test func headingWithManySpaces() {
        let text = "# x" + String(repeating: " ", count: 50_000) + "y"
        #expect(ms("heading spaces") { _ = MarkdownParser.parse(text) } < 1500)
        #expect(MarkdownParser.parse("# Title ##  ")[0].spans == [.text("Title")])
        #expect(MarkdownParser.parse("# C#")[0].spans == [.text("C#")])
    }

    @Test func veryLargeNote() throws {
        let unit = "# Heading\nA line with **bold**, *italic* and a [link](https://example.com) in it.\n- [ ] a task\n- a bullet — ünïcode 🦊\n\n"
        let markdown = String(repeating: unit, count: 4_000)
        print("STRESS note: \(markdown.utf8.count) bytes")
        var live = NSMutableAttributedString()
        var encoded = (Data(), "")
        _ = ms("markdown to rich") { live = AttributedMarkdown.attributedString(fromMarkdown: markdown, style: style) }
        _ = ms("encode (background)") { encoded = EditorController.encode(NSAttributedString(attributedString: live), rich: true) }
        _ = ms("open from storage") { live = RichTextCodec.decode(encoded.0, style: style) }
        let again = AttributedMarkdown.markdown(from: NSAttributedString(attributedString: live))
        #expect(again == encoded.1)

        let suite = "NotletTests.stress.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(settings: AppSettings(defaults: defaults), inMemory: true)
        model.start()
        let id = try #require(model.dots.first?.id)
        let dot = try #require(model.dotModel(id))
        model.store.updateNote(of: dot, rtf: encoded.0, markdown: encoded.1)
        let page = try #require(model.editor.page(for: id))
        model.editor.hostView.show(page.scrollView, animated: false)   // the size it has in the panel
        page.scrollView.layoutSubtreeIfNeeded()
        page.textView.setSelectedRange(NSRange(location: page.textView.textStorage?.length ?? 0, length: 0))
        _ = ms("first keystroke") { page.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        let typing = ms("20 keystrokes") {
            for _ in 0..<20 { page.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
        #expect(typing < 500)
        model.editor.flushAll()
        // Every save posts a store change, which checks each open note against the store.
        let checks = ms("store change after own save") { model.handleRemoteChange() }
        #expect(checks < 500)
    }
}
