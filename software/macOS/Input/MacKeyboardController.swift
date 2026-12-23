import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

final class MacKeyboardController {
    private let work = DispatchQueue(label: "com.openpointer.companion.keyboard")
    private var lastInsert: LastInsert?

    func type(_ text: String, mode: TextInsertMode = .type) {
        let payload = text
        work.async { [weak self] in
            guard let self else { return }
            if mode == .replace {
                self.replace(payload)
            } else {
                self.insert(payload)
            }
        }
    }

    func undoInsert() {
        work.async { [weak self] in
            self?.wipeLastInsert()
        }
    }

    func pasteImage(_ data: Data) {
        work.async { [weak self] in
            self?.insertImage(data)
        }
    }

    /// Command-Space opens Spotlight.
    func openSearch() {
        press("SPACE", modifiers: [.meta])
    }

    func press(_ key: String, modifiers: [ModifierName] = []) {
        work.async { [weak self] in
            guard let self else { return }
            if key.uppercased() == "DELETE_WORD" || (key.uppercased() == "BACKSPACE" && modifiers == [.alt]) {
                self.chord(virtualKey: 51, flags: .maskAlternate)
                self.lastInsert = nil
                return
            }
            let flags = self.modifierFlags(modifiers)
            guard let virtualKey = self.virtualKey(for: key) else {
                if key.count == 1 {
                    self.typeUnicode(key)
                    self.appendInsert(key)
                }
                return
            }
            self.chord(virtualKey: virtualKey, flags: flags)
            if key.uppercased() == "BACKSPACE", flags.isEmpty {
                self.noteManualBackspace()
            }
        }
    }

    private func insert(_ text: String) {
        if text.count <= 24 {
            typeUnicode(text)
            appendInsert(text)
            return
        }

        let inserted = onMain { self.insertViaFocusedApp(text) }
        if !inserted {
            typeUnicode(text)
        }
        appendInsert(text)
    }

    private func insertImage(_ data: Data) {
        guard let image = NSImage(data: data), image.isValid else { return }
        onMain {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([image])
        }
        Thread.sleep(forTimeInterval: 0.08)
        onMain {
            self.chord(virtualKey: 9, flags: .maskCommand)
        }
    }

    private func replace(_ text: String) {
        onMain {
            self.chord(virtualKey: 0, flags: .maskCommand)
        }
        Thread.sleep(forTimeInterval: 0.06)
        let backup: [[NSPasteboard.PasteboardType: Data]] = onMain {
            self.writePasteboard(text)
        }
        Thread.sleep(forTimeInterval: 0.12)
        onMain {
            self.chord(virtualKey: 9, flags: .maskCommand)
        }
        rememberInsertion(text, kind: .replace)
        // Leave the keyboard queue free so a following Enter is not stuck behind the pasteboard restore.
        work.asyncAfter(deadline: .now() + 1.12) { [weak self] in
            guard let self else { return }
            self.onMain {
                if NSPasteboard.general.string(forType: .string) == text {
                    self.restorePasteboard(backup)
                }
            }
        }
    }

    private func wipeLastInsert() {
        guard let record = lastInsert else { return }
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        guard record.identity.pid == 0 || record.identity.pid == frontmost else { return }

        if record.kind == .replace {
            chord(virtualKey: 6, flags: .maskCommand)
            lastInsert = nil
            return
        }

        for _ in record.text {
            chord(virtualKey: 51, flags: [])
        }
        lastInsert = nil
    }

    private func rememberInsertion(_ text: String, kind: LastEdit = .insert) {
        appendInsert(text, kind: kind)
    }

    private func appendInsert(_ text: String, kind: LastEdit = .insert) {
        guard !text.isEmpty else { return }
        if kind == .insert, var record = lastInsert, record.kind == .insert {
            record.text += text
            lastInsert = record
            return
        }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        lastInsert = LastInsert(text: text, identity: FieldIdentity(pid: pid, key: ""), kind: kind)
    }

    private func noteManualBackspace() {
        guard var record = lastInsert, record.kind == .insert else { return }
        if record.text.isEmpty {
            lastInsert = nil
            return
        }
        record.text.removeLast()
        lastInsert = record.text.isEmpty ? nil : record
    }

    private func insertViaFocusedApp(_ text: String) -> Bool {
        let system = AXUIElementCreateSystemWide()
        var appRef: CFTypeRef?
        var app: AXUIElement
        if AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &appRef) == .success,
           let appRef {
            app = appRef as! AXUIElement
        } else if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            app = AXUIElementCreateApplication(pid)
        } else {
            return false
        }
        AXUIElementSetMessagingTimeout(app, 0.2)

        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef
        else {
            return false
        }
        let focused = focusedRef as! AXUIElement
        AXUIElementSetMessagingTimeout(focused, 0.2)

        let before = stringAttribute(focused, kAXValueAttribute as CFString)
        if AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString, text as CFTypeRef) == .success {
            let after = stringAttribute(focused, kAXValueAttribute as CFString)
            if after != before { return true }
        }

        return false
    }

    private func stringAttribute(_ element: AXUIElement, _ name: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else { return nil }
        return value as? String
    }

    private func typeUnicode(_ text: String) {
        let units = Array(text.utf16)
        guard !units.isEmpty else { return }
        units.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            postUnicode(base, length: buffer.count, down: true)
            postUnicode(base, length: buffer.count, down: false)
        }
    }

    private func postUnicode(_ chars: UnsafePointer<UniChar>, length: Int, down: Bool) {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { return }
        event.keyboardSetUnicodeString(stringLength: length, unicodeString: chars)
        event.post(tap: .cghidEventTap)
    }

    private func writePasteboard(_ text: String) -> [[NSPasteboard.PasteboardType: Data]] {
        let pasteboard = NSPasteboard.general
        let backup = snapshot(pasteboard)
        pasteboard.clearContents()
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(text, forType: .string)
        return backup
    }

    private func restorePasteboard(_ items: [[NSPasteboard.PasteboardType: Data]]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        for contents in items {
            let item = NSPasteboardItem()
            for (type, data) in contents {
                item.setData(data, forType: type)
            }
            pasteboard.writeObjects([item])
        }
    }

    private func snapshot(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        pasteboard.pasteboardItems?.map { item in
            var contents: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    contents[type] = data
                }
            }
            return contents
        } ?? []
    }

    private func chord(virtualKey: CGKeyCode, flags: CGEventFlags) {
        if flags.contains(.maskCommand) { postKey(55, flags: flags, down: true) }
        if flags.contains(.maskShift) { postKey(56, flags: flags, down: true) }
        if flags.contains(.maskAlternate) { postKey(58, flags: flags, down: true) }
        if flags.contains(.maskControl) { postKey(59, flags: flags, down: true) }

        postKey(virtualKey, flags: flags, down: true)
        postKey(virtualKey, flags: flags, down: false)

        if flags.contains(.maskControl) { postKey(59, flags: [], down: false) }
        if flags.contains(.maskAlternate) { postKey(58, flags: [], down: false) }
        if flags.contains(.maskShift) { postKey(56, flags: [], down: false) }
        if flags.contains(.maskCommand) { postKey(55, flags: [], down: false) }
    }

    private func postKey(_ key: CGKeyCode, flags: CGEventFlags, down: Bool) {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    private func modifierFlags(_ modifiers: [ModifierName]) -> CGEventFlags {
        var flags: CGEventFlags = []
        for modifier in modifiers {
            switch modifier {
            case .ctrl: flags.insert(.maskControl)
            case .alt: flags.insert(.maskAlternate)
            case .shift: flags.insert(.maskShift)
            case .meta: flags.insert(.maskCommand)
            }
        }
        return flags
    }

    @discardableResult
    private func onMain<T>(_ work: () -> T) -> T {
        if Thread.isMainThread {
            return work()
        }
        return DispatchQueue.main.sync(execute: work)
    }

    private func virtualKey(for key: String) -> CGKeyCode? {
        switch key.uppercased() {
        case "ENTER": return 36
        case "ESCAPE": return 53
        case "TAB": return 48
        case "BACKSPACE": return 51
        case "SPACE": return 49
        case "META": return 55
        case "ARROW_LEFT": return 123
        case "ARROW_RIGHT": return 124
        case "ARROW_DOWN": return 125
        case "ARROW_UP": return 126
        case "HOME": return 115
        case "END": return 119
        case "PAGE_UP": return 116
        case "PAGE_DOWN": return 121
        case "DELETE": return 117
        case "A": return 0
        case "C": return 8
        case "V": return 9
        case "X": return 7
        case "Z": return 6
        case "F1": return 122
        case "F2": return 120
        case "F3": return 99
        case "F4": return 118
        case "F5": return 96
        case "F6": return 97
        case "F7": return 98
        case "F8": return 100
        case "F9": return 101
        case "F10": return 109
        case "F11": return 103
        case "F12": return 111
        default:
            return nil
        }
    }
}

private enum LastEdit {
    case insert
    case replace
}

private struct LastInsert {
    var text: String
    let identity: FieldIdentity
    let kind: LastEdit
}

private struct FieldIdentity: Equatable {
    let pid: pid_t
    let key: String
}
