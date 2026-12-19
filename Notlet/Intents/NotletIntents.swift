import AppIntents
import AppKit

// MARK: - Entity

/// A dot, as Shortcuts sees it: its name (or "Dot 3") and its color.
struct DotEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Dot"))
    static let defaultQuery = DotQuery()

    var id: UUID
    var name: String
    var colorName: String
    var index: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(colorName)", image: .init(systemName: "circle.fill"))
    }

    @MainActor
    init(_ dot: DotState) {
        id = dot.id
        name = dot.displayName
        colorName = dot.colorName
        index = dot.index
    }
}

struct DotQuery: EntityQuery {
    @Dependency private var model: AppModel

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [DotEntity] {
        model.dots.filter { identifiers.contains($0.id) }.map(DotEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [DotEntity] {
        model.dots.map(DotEntity.init)
    }
}

enum NoteTextFormat: String, AppEnum {
    case plain, markdown
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Text Format"))
    static let caseDisplayRepresentations: [NoteTextFormat: DisplayRepresentation] = [
        .plain: DisplayRepresentation(title: LocalizedStringResource("Plain Text")),
        .markdown: DisplayRepresentation(title: LocalizedStringResource("Markdown")),
    ]
}

enum CaptureModeOption: String, AppEnum {
    case region, window, display
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Capture"))
    static let caseDisplayRepresentations: [CaptureModeOption: DisplayRepresentation] = [
        .region: DisplayRepresentation(title: LocalizedStringResource("Region")),
        .window: DisplayRepresentation(title: LocalizedStringResource("Window")),
        .display: DisplayRepresentation(title: LocalizedStringResource("Entire Display")),
    ]
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case noDot
    var localizedStringResource: LocalizedStringResource {
        LocalizedStringResource("That dot doesn’t exist any more.")
    }
}

@MainActor
private func resolve(_ dot: DotEntity?, in model: AppModel) throws -> UUID {
    if let dot {
        guard model.dots.contains(where: { $0.id == dot.id }) else { throw IntentError.noDot }
        return dot.id
    }
    guard let id = model.activeDotID ?? model.dots.first?.id else { throw IntentError.noDot }
    return id
}

// MARK: - Intents

struct GetNoteTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Note Text"
    static let description = IntentDescription("Returns the text of a Notlet dot.")

    @Parameter(title: "Dot", description: "Leave empty for the active dot.") var dot: DotEntity?
    @Parameter(title: "Format", default: .plain) var format: NoteTextFormat
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Get text of \(\.$dot) as \(\.$format)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let id = try resolve(dot, in: model)
        model.editor.flushAll()
        let text = format == .markdown ? model.editor.markdown(of: id) : model.editor.readableText(of: id)
        return .result(value: text)
    }
}

struct SetNoteTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Note Text"
    static let description = IntentDescription("Replaces the text of a Notlet dot. The previous text is kept in Backups.")

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true)) var text: String
    @Parameter(title: "Dot", description: "Leave empty for the active dot.") var dot: DotEntity?
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Set \(\.$dot) to \(\.$text)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let id = try resolve(dot, in: model)
        model.writeBackup(dotID: id, reason: .beforeClear)
        model.setText(text, of: id)
        return .result()
    }
}

struct AppendToNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Append to Note"
    static let description = IntentDescription("Adds text to the end of a Notlet dot. Markdown is rendered in rich-text dots.")

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true)) var text: String
    @Parameter(title: "Dot", description: "Leave empty for the active dot.") var dot: DotEntity?
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Append \(\.$text) to \(\.$dot)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        model.append(text, to: try resolve(dot, in: model), atEnd: true)
        return .result()
    }
}

struct PrependToNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Prepend to Note"
    static let description = IntentDescription("Adds text to the beginning of a Notlet dot.")

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true)) var text: String
    @Parameter(title: "Dot", description: "Leave empty for the active dot.") var dot: DotEntity?
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Prepend \(\.$text) to \(\.$dot)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        model.append(text, to: try resolve(dot, in: model), atEnd: false)
        return .result()
    }
}

struct ClearNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Clear Note"
    static let description = IntentDescription("Empties a Notlet dot. A copy is saved to Backups first.")

    @Parameter(title: "Dot", description: "Leave empty for the active dot.") var dot: DotEntity?
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Clear \(\.$dot)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let id = try resolve(dot, in: model)
        model.clearDot(id)
        model.editor.flushAll()
        return .result()
    }
}

struct ShowNotletIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Notlet"
    static let description = IntentDescription("Opens Notlet, optionally on a specific dot.")
    static let openAppWhenRun = true

    @Parameter(title: "Dot") var dot: DotEntity?
    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult {
        if let dot { model.selectDot(id: try resolve(dot, in: model), animated: false) }
        model.showPanel()
        return .result()
    }
}

struct CaptureScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture Screenshot to Note"
    static let description = IntentDescription("Captures a region, window or display and inserts it into a Notlet dot. No Screen Recording permission is needed.")
    static let openAppWhenRun = true

    @Parameter(title: "Capture", default: .region) var mode: CaptureModeOption
    @Parameter(title: "Dot", description: "Leave empty for the active dot.") var dot: DotEntity?
    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult {
        if let dot { model.selectDot(id: try resolve(dot, in: model), animated: false) }
        let m: ScreenshotService.Mode = switch mode {
        case .region: .region
        case .window: .window
        case .display: .display
        }
        await model.commands?.performCapture(m)
        return .result()
    }
}

// MARK: - Siri & Spotlight phrases

struct NotletShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShowNotletIntent(), phrases: [
            "Show \(.applicationName)", "Open \(.applicationName)",
        ], shortTitle: "Show Notlet", systemImageName: "circle.grid.3x3.fill")
        AppShortcut(intent: AppendToNoteIntent(), phrases: [
            "Add to \(.applicationName)", "Append to \(.applicationName)",
        ], shortTitle: "Append to Note", systemImageName: "text.append")
        AppShortcut(intent: GetNoteTextIntent(), phrases: [
            "Get my \(.applicationName) note", "Read \(.applicationName)",
        ], shortTitle: "Get Note Text", systemImageName: "doc.plaintext")
        AppShortcut(intent: CaptureScreenshotIntent(), phrases: [
            "Capture a screenshot with \(.applicationName)", "Screenshot to \(.applicationName)",
        ], shortTitle: "Screenshot to Note", systemImageName: "camera.viewfinder")
    }
}
