import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A key-recorder control: click, press a shortcut. Rejects modifier-only chords and shortcuts
/// without ⌘/⌥/⌃ (with an explanation), refuses system-reserved chords like ⌘Space, and warns
/// when another app already owns the shortcut. ⌫ clears, ⎋ cancels.
struct HotkeyRecorder: View {
    @Environment(AppModel.self) private var model
    @Binding var hotkey: Hotkey?
    var slot: HotkeyManager.Slot
    @State private var message: String?
    @State private var isWarning = false
    @State private var recording = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                RecorderField(display: hotkey?.displayString, recording: $recording) { event in
                    handle(event)
                } onCancel: {
                    recording = false
                }
                .frame(width: 150, height: 26)
                .accessibilityLabel(String(localized: "Shortcut"))
                .accessibilityValue(hotkey?.displayString ?? String(localized: "None"))
                if hotkey != nil {
                    Button {
                        hotkey = nil
                        message = nil
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .help(String(localized: "Clear shortcut"))
                    .accessibilityLabel(String(localized: "Clear shortcut"))
                }
            }
            if let message {
                Label(message, systemImage: isWarning ? "exclamationmark.triangle.fill" : "info.circle")
                    .font(.caption)
                    .foregroundStyle(isWarning ? .orange : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let conflict = HotkeyConflicts.warning(for: hotkey) {
                Label(conflict, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 320, alignment: .leading)
            }
        }
        .onChange(of: recording) { _, isRecording in model.suspendHotkeys(isRecording) }
    }

    private func handle(_ event: NSEvent) {
        let code = Int(event.keyCode)
        if code == kVK_Escape && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            recording = false
            return
        }
        if (code == kVK_Delete || code == kVK_ForwardDelete) && event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            hotkey = nil
            message = nil
            recording = false
            return
        }
        let candidate = Hotkey(keyCode: UInt32(event.keyCode),
                               modifiers: event.modifierFlags.intersection([.command, .option, .control, .shift]).rawValue)
        if let reason = candidate.validation.message {
            message = reason
            isWarning = true
            return
        }
        let otherSlot: HotkeyManager.Slot = slot == .toggle ? .screenshot : .toggle
        let other = otherSlot == .toggle ? model.settings.toggleHotkey : model.settings.screenshotHotkey
        if other == candidate {
            message = String(localized: "That shortcut is already used by another Notlet action.")
            isWarning = true
            return
        }
        hotkey = candidate
        message = nil
        isWarning = false
        recording = false
    }
}

private struct RecorderField: NSViewRepresentable {
    var display: String?
    @Binding var recording: Bool
    var onKey: (NSEvent) -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> RecorderNSView {
        let v = RecorderNSView()
        v.onKey = onKey
        v.onRecordingChange = { recording = $0 }
        return v
    }

    func updateNSView(_ nsView: RecorderNSView, context: Context) {
        nsView.display = display
        nsView.onKey = onKey
        if !recording && nsView.isRecording { nsView.stopRecording() }
        nsView.needsDisplay = true
    }
}

final class RecorderNSView: NSView {
    var display: String?
    var onKey: ((NSEvent) -> Void)?
    var onRecordingChange: ((Bool) -> Void)?
    private(set) var isRecording = false
    private var liveModifiers: NSEvent.ModifierFlags = []

    override var acceptsFirstResponder: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill() }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityRole(.button)
        focusRingType = .exterior
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func mouseDown(with event: NSEvent) {
        isRecording ? stopRecording() : startRecording()
    }

    override func accessibilityPerformPress() -> Bool {
        isRecording ? stopRecording() : startRecording()
        return true
    }

    func startRecording() {
        window?.makeFirstResponder(self)
        isRecording = true
        onRecordingChange?(true)
        needsDisplay = true
    }

    func stopRecording() {
        isRecording = false
        liveModifiers = []
        onRecordingChange?(false)
        needsDisplay = true
    }

    override func resignFirstResponder() -> Bool {
        if isRecording { stopRecording() }
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return super.performKeyEquivalent(with: event) }
        onKey?(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            if event.keyCode == UInt16(kVK_Space) || event.keyCode == UInt16(kVK_Return) { startRecording(); return }
            super.keyDown(with: event)
            return
        }
        onKey?(event)
    }

    override func flagsChanged(with event: NSEvent) {
        guard isRecording else { return }
        liveModifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()
        let text: String
        if isRecording {
            let mods = Hotkey(keyCode: 0, modifiers: liveModifiers.rawValue).modifierSymbols
            text = mods.isEmpty ? String(localized: "Type shortcut…") : mods
        } else {
            text = display ?? String(localized: "Click to record")
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: display != nil && !isRecording ? .medium : .regular),
            .foregroundColor: (display == nil || isRecording) ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }
}

/// A big key-cap rendering of a shortcut (onboarding "Ready" page).
struct KeyCaps: View {
    let hotkey: Hotkey?

    var body: some View {
        HStack(spacing: 8) {
            if let hotkey {
                ForEach(Array(caps(hotkey).enumerated()), id: \.offset) { _, cap in
                    Text(cap)
                        .font(.system(size: 22, weight: .medium, design: .rounded))
                        .frame(minWidth: 48, minHeight: 48)
                        .padding(.horizontal, cap.count > 1 ? 10 : 0)
                        .glassEffect(.regular, in: .rect(cornerRadius: 12))
                }
            } else {
                Text(String(localized: "No shortcut")).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hotkey?.displayString ?? String(localized: "No shortcut"))
    }

    private func caps(_ h: Hotkey) -> [String] {
        h.modifierSymbols.map(String.init) + [h.keyName]
    }
}
