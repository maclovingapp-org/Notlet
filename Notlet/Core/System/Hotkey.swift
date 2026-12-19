import AppKit
import Carbon.HIToolbox

/// A global keyboard shortcut. Stored as a virtual key code + device-independent modifiers.
struct Hotkey: Codable, Hashable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt

    static let defaultToggle = Hotkey(keyCode: UInt32(kVK_Space), modifiers: NSEvent.ModifierFlags.option.rawValue)

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers).intersection([.command, .option, .control, .shift])
    }

    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        let f = modifierFlags
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    enum Validation: Equatable {
        case valid
        case modifierOnly
        case needsModifier
        case reserved(String)

        var message: String? {
            switch self {
            case .valid: nil
            case .modifierOnly:
                String(localized: "Modifier keys alone can’t be a shortcut. Hold ⌘, ⌥, ⌃ or ⇧ and press another key.")
            case .needsModifier:
                String(localized: "Add at least one of ⌘, ⌥ or ⌃ so the shortcut doesn’t fire while you type.")
            case .reserved(let why): why
            }
        }
    }

    static let modifierKeyCodes: Set<Int> = [kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift, kVK_Option,
                                             kVK_RightOption, kVK_Control, kVK_RightControl, kVK_CapsLock, kVK_Function]

    var validation: Validation {
        if Self.modifierKeyCodes.contains(Int(keyCode)) { return .modifierOnly }
        let f = modifierFlags
        let isFunctionKey = [kVK_F20, kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7,
                                                                           kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13,
                                                                           kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19].contains(Int(keyCode))
        if f.intersection([.command, .option, .control]).isEmpty && !isFunctionKey { return .needsModifier }
        for (reserved, why) in Self.reserved where reserved == self { return .reserved(why) }
        return .valid
    }

    /// System shortcuts that Notlet refuses to take over.
    static let reserved: [(Hotkey, String)] = [
        (Hotkey(keyCode: UInt32(kVK_Space), modifiers: NSEvent.ModifierFlags.command.rawValue),
         String(localized: "⌘Space opens Spotlight. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_Space), modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue),
         String(localized: "⌥⌘Space opens a Finder search window. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_Space), modifiers: NSEvent.ModifierFlags.control.rawValue),
         String(localized: "⌃Space switches input sources. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_Space), modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue),
         String(localized: "⌃⌥Space switches input sources. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_Space), modifiers: NSEvent.ModifierFlags([.control, .command]).rawValue),
         String(localized: "⌃⌘Space opens Emoji & Symbols. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_Tab), modifiers: NSEvent.ModifierFlags.command.rawValue),
         String(localized: "⌘Tab switches apps. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_ANSI_Q), modifiers: NSEvent.ModifierFlags.command.rawValue),
         String(localized: "⌘Q quits apps. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_ANSI_Q), modifiers: NSEvent.ModifierFlags([.command, .control]).rawValue),
         String(localized: "⌃⌘Q locks the screen. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_ANSI_3), modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
         String(localized: "⇧⌘3 takes a screenshot. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_ANSI_4), modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
         String(localized: "⇧⌘4 takes a screenshot. Choose another shortcut.")),
        (Hotkey(keyCode: UInt32(kVK_ANSI_5), modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
         String(localized: "⇧⌘5 opens the Screenshot toolbar. Choose another shortcut.")),
    ]

    // MARK: Display

    var displayString: String { modifierSymbols + keyName }

    var modifierSymbols: String {
        let f = modifierFlags
        var s = ""
        if f.contains(.control) { s += "⌃" }
        if f.contains(.option) { s += "⌥" }
        if f.contains(.shift) { s += "⇧" }
        if f.contains(.command) { s += "⌘" }
        return s
    }

    var keyName: String {
        if let special = Self.specialKeyNames[Int(keyCode)] { return special }
        return Self.character(for: keyCode)?.uppercased() ?? "#\(keyCode)"
    }

    static let specialKeyNames: [Int: String] = [
        kVK_Space: String(localized: "Space"), kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    /// The character this key produces on the current keyboard layout (so ⌥Z shows "Z" on QWERTZ).
    static func character(for keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}

/// Registers global hotkeys with Carbon's `RegisterEventHotKey`, which needs no Accessibility or
/// Input Monitoring permission (unlike event taps or global event monitors, which Notlet never uses).
@MainActor
final class HotkeyManager {
    enum Slot: UInt32 { case toggle = 1, screenshot = 2 }
    enum RegistrationError: Error, Equatable { case alreadyInUse, failed(OSStatus) }

    private var refs: [Slot: EventHotKeyRef] = [:]
    private var handlers: [Slot: @MainActor () -> Void] = [:]
    private var eventHandler: EventHandlerRef?
    private static let signature: OSType = 0x4E_4C_54_31 // 'NLT1'

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == HotkeyManager.signature else { return OSStatus(eventNotHandledErr) }
            let id = hotKeyID.id
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                if let slot = Slot(rawValue: id) { manager.handlers[slot]?() }
            }
            return noErr
        }, 1, &spec, selfPtr, &eventHandler)
    }

    @discardableResult
    func register(_ hotkey: Hotkey?, for slot: Slot, handler: @escaping @MainActor () -> Void) -> Result<Void, RegistrationError> {
        unregister(slot)
        guard let hotkey, hotkey.validation == .valid else { return .success(()) }
        handlers[slot] = handler
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(hotkey.keyCode, hotkey.carbonModifiers,
                                         EventHotKeyID(signature: Self.signature, id: slot.rawValue),
                                         GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs[slot] = ref
            return .success(())
        }
        handlers[slot] = nil
        return .failure(status == OSStatus(eventHotKeyExistsErr) ? .alreadyInUse : .failed(status))
    }

    func unregister(_ slot: Slot) {
        if let ref = refs.removeValue(forKey: slot) { UnregisterEventHotKey(ref) }
        handlers[slot] = nil
    }
}

/// Carbon lets several apps register the same global shortcut and delivers it to only one of
/// them, so conflicts can't be detected by registering. Instead we warn when a running app is
/// known to claim the same chord by default.
enum HotkeyConflicts {
    private static let optionSpace = Hotkey(keyCode: UInt32(kVK_Space), modifiers: NSEvent.ModifierFlags.option.rawValue)
    /// Apps that claim ⌥Space by default (bundle IDs, plus the app name as a fallback).
    private static let known: [(bundleIDs: Set<String>, name: String, hotkey: Hotkey)] = [
        (["com.openai.chat", "com.openai.codex"], "ChatGPT", optionSpace),
        (["com.runningwithcrayons.Alfred"], "Alfred", optionSpace),
        (["com.raycast.macos"], "Raycast", optionSpace),
    ]

    @MainActor
    static func warning(for hotkey: Hotkey?) -> String? {
        guard let hotkey else { return nil }
        let apps = NSWorkspace.shared.runningApplications
        let running = Set(apps.compactMap(\.bundleIdentifier))
        let names = Set(apps.compactMap(\.localizedName))
        guard let app = known.first(where: { $0.hotkey == hotkey && (!$0.bundleIDs.isDisjoint(with: running) || names.contains($0.name)) }) else {
            return nil
        }
        return String(localized: "\(app.name) may also use \(hotkey.displayString). If it opens \(app.name) instead of Notlet, pick another shortcut here or in \(app.name).")
    }
}
