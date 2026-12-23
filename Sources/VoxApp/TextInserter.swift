import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Puts dictated text where the user is typing, by pasting it. The only code that touches the clipboard or
/// sends keys for dictation.
enum TextInserter {
    enum Outcome: Equatable, Sendable { case pasted, copied, copiedNeedsPermission }

    /// Slow apps read the clipboard long after they receive the keys.
    private static let restoreDelay = Duration.seconds(2)
    /// What to put back on the clipboard, unless someone changes it first.
    private static var pending: (clipboard: Clipboard, changeCount: Int)?
    private static var restoring: Task<Void, Never>?

    static func insert(_ text: String) async -> Outcome {
        guard Accessibility.isAllowed else {
            write(text)
            Accessibility.askOnce()
            return .copiedNeedsPermission
        }
        await waitForModifiers()
        var focus = await Focus.read()
        var saved: Clipboard?
        if focus == .input {
            let started = ContinuousClock.now
            saved = await clipboardToRestore()
            // macOS can ask the user before Vox may read the clipboard, and they may have moved on since.
            if ContinuousClock.now - started > .seconds(0.5) { focus = await Focus.read() }
        }
        guard focus == .input || focus == .unknown else {
            write(text)
            return .copied
        }
        if focus == .unknown { saved = nil }
        write(text, isTemporary: saved != nil)
        guard pressPaste() else {
            write(text)
            return .copied
        }
        if let saved { restore(saved) }
        return .pasted
    }

    // MARK: Clipboard

    /// If an earlier text is still waiting to be replaced, this is what was there before it.
    private static func clipboardToRestore() async -> Clipboard? {
        while true {
            let count = NSPasteboard.general.changeCount
            if let pending, pending.changeCount == count { return pending.clipboard }
            let clipboard = await Clipboard.read()
            if NSPasteboard.general.changeCount == count { return clipboard }
        }
    }

    private static func write(_ text: String, isTemporary: Bool = false) {
        restoring?.cancel()
        pending = nil
        let pasteboard = NSPasteboard.general
        // Temporary text also stays off the user's other devices.
        pasteboard.prepareForNewContents(with: isTemporary ? .currentHostOnly : [])
        pasteboard.setString(text, forType: .string)
        // Clipboard managers skip text marked like this. See nspasteboard.org.
        if isTemporary { pasteboard.setData(Data(), forType: .init("org.nspasteboard.TransientType")) }
    }

    private static func restore(_ clipboard: Clipboard) {
        let count = NSPasteboard.general.changeCount
        pending = (clipboard, count)
        restoring = Task {
            try? await Task.sleep(for: restoreDelay)
            guard !Task.isCancelled else { return }
            pending = nil
            if NSPasteboard.general.changeCount == count { clipboard.write() }
        }
    }

    // MARK: Keys

    /// The user may still be holding the shortcut. Some apps look at the real keys, not only at the event.
    /// Reads the hardware, because the session state also has the keys that apps send.
    private static func waitForModifiers() async {
        let held: CGEventFlags = [.maskSecondaryFn, .maskAlternate, .maskControl, .maskShift, .maskCommand]
        let deadline = ContinuousClock.now + .milliseconds(250)
        while !CGEventSource.flagsState(.hidSystemState).isDisjoint(with: held), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private static func pressPaste() -> Bool {
        let source = CGEventSource(stateID: .privateState), key = pasteKey()
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false),
              let release = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Command), keyDown: false) else { return false }
        for event in [down, up] {
            event.flags = .maskCommand
            event.post(tap: .cgSessionEventTap)
        }
        // Without this, macOS goes on reporting Command as held until the user next presses a key.
        release.flags = CGEventSource.flagsState(.hidSystemState)
        release.post(tap: .cgSessionEventTap)
        return true
    }

    /// The key that types V while Command is down. It moves with the layout, such as on Dvorak.
    /// Layouts without a V, such as Turkmen, take shortcuts from the user's Latin layout.
    private static func pasteKey() -> CGKeyCode {
        for source in [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()] {
            if let source = source?.takeRetainedValue(), let key = key(typing: "v", in: source) { return key }
        }
        return CGKeyCode(kVK_ANSI_V)
    }

    static func key(typing character: String, in source: TISInputSource) -> CGKeyCode? {
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            return (0..<128).first { code in
                var deadKeys: UInt32 = 0, length = 0
                var typed = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, typed.count, &length, &typed
                )
                return status == noErr && String(decoding: typed.prefix(length), as: UTF16.self).lowercased() == character
            }
        }
    }
}

/// The Accessibility permission, shared by everything that needs it.
enum Accessibility {
    private static var hasAsked = false

    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows the macOS prompt, with a button that opens the right settings. At most once per launch.
    static func askOnce() {
        guard !hasAsked else { return }
        hasAsked = true
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}

/// Everything on the clipboard, in every type. Read away from the main thread, because the app that copied it
/// may only make the data when asked.
private nonisolated struct Clipboard: Sendable {
    private let items: [[(type: NSPasteboard.PasteboardType, data: Data)]]

    /// Nil if there is something on the clipboard but it cannot be read, so it cannot be put back either.
    @concurrent static func read() async -> Clipboard? {
        let pasteboard = NSPasteboard.general
        let items = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        if items.allSatisfy(\.isEmpty), pasteboard.types?.isEmpty == false { return nil }
        return Clipboard(items: items)
    }

    @MainActor func write() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(items.map { types in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        })
        // AppKit hands over an item's data when it is first read, and only safely on the main thread.
        // Read it now, because the next dictation reads it on another one.
        for item in pasteboard.pasteboardItems ?? [] {
            for type in item.types { _ = item.data(forType: type) }
        }
    }
}

/// What has the keyboard.
private nonisolated enum Focus: Sendable {
    case input, password, nothing
    /// Chromium and Electron apps hide their page, and apps that draw their own window say little about it.
    /// Setting `AXEnhancedUserInterface` would reveal a page, but it slows the app down and stays on, so Vox does not.
    case unknown

    /// Controls that take the keyboard but no text. Tables and groups are missing, because a spreadsheet's cells
    /// and some editors look like them.
    private static let controls: Set<String> = [
        kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXSliderRole,
        kAXImageRole, kAXListRole, kAXOutlineRole, kAXBrowserRole, kAXTabGroupRole, "AXLink", "AXWebArea",
    ]

    /// Away from the main thread, because the app can be slow to reply.
    @concurrent static func read() async -> Focus {
        // Also on while a password field in a web page has focus.
        if IsSecureEventInputEnabled() { return .password }

        // On this element the timeout applies to every request Vox makes, so set it back after.
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        defer { AXUIElementSetMessagingTimeout(system, 0) }

        // Not always the app in front: a panel such as Spotlight takes the keyboard without coming forward.
        guard let app = element(system, kAXFocusedApplicationAttribute) else { return .unknown }
        guard let focused = element(app, kAXFocusedUIElementAttribute) else {
            return (value(app, kAXWindowsAttribute) as? [AXUIElement])?.isEmpty == true ? .nothing : .unknown
        }
        if value(focused, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return .password }
        guard let role = value(focused, kAXRoleAttribute) as? String else { return .unknown }
        if [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) {
            // A terminal says its text cannot be changed, just like text that is only for reading.
            return isSettable(focused, kAXValueAttribute) ? .input : .unknown
        }
        if element(focused, "AXHighestEditableAncestor") != nil { return .input }
        return controls.contains(role) || isFinder(app) ? .nothing : .unknown
    }

    private static func isFinder(_ app: AXUIElement) -> Bool {
        var pid: pid_t = 0
        AXUIElementGetPid(app, &pid)
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder"
    }

    private static func isSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var isSettable: DarwinBoolean = false
        AXUIElementIsAttributeSettable(element, name as CFString, &isSettable)
        return isSettable.boolValue
    }

    private static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = value(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }
}
