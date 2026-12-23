import AppKit
import ApplicationServices
import Foundation

final class MacFocusTracker: @unchecked Sendable {
    var onChange: (([FocusTarget]) -> Void)?

    private let mouse: MacMouseController
    private var entries: [Entry] = []
    private var iconCache: [String: Data] = [:]
    private var lastKey = ""
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var pendingRestore: (key: String, until: Date)?
    private var restoreGeneration = 0

    init(mouse: MacMouseController) {
        self.mouse = mouse
    }

    func start() {
        stop()
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                self?.poll()
            },
            workspace.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                self?.poll()
            },
            workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                self?.removeTerminated(note)
            },
            workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.poll()
            }
        ]
        let timer = Timer(timeInterval: 0.7, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
    }

    func snapshots() -> [FocusTarget] {
        entries.map { $0.snapshot(current: $0.key == lastKey) }
    }

    func resetHistory() {
        entries.removeAll()
        lastKey = ""
        pendingRestore = nil
        restoreGeneration += 1
        poll()
    }

    func activate(id: String) {
        guard let resolved = resolveID(id),
              let entry = entries.first(where: { $0.id == resolved })
        else { return }
        restoreGeneration += 1
        let generation = restoreGeneration
        lastKey = entry.key
        if let index = entries.firstIndex(where: { $0.id == resolved }) {
            entries[index].lastUsed = Date()
            sortByRecency()
        }
        pendingRestore = (entry.key, Date().addingTimeInterval(1.2))
        onChange?(snapshots())
        focusEntry(entry, clickWindow: false)
        settleFocus(id: resolved, generation: generation, attempt: 1)
    }

    private func resolveID(_ token: String) -> String? {
        entries.first { $0.id == token || $0.key == token }?.id
    }

    private func settleFocus(id: String, generation: Int, attempt: Int) {
        let delays: [TimeInterval] = [0.24, 0.4]
        guard attempt <= delays.count else {
            finishRestore(id: id, generation: generation)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delays[attempt - 1]) { [weak self] in
            guard let self, self.restoreGeneration == generation else { return }
            guard let entry = self.entries.first(where: { $0.id == id }) else { return }
            if self.isTargetFront(entry) {
                self.finishRestore(id: id, generation: generation)
                return
            }
            self.focusEntry(entry, clickWindow: attempt >= 1)
            self.settleFocus(id: id, generation: generation, attempt: attempt + 1)
        }
    }

    private func finishRestore(id: String, generation: Int) {
        guard restoreGeneration == generation else { return }
        if let entry = entries.first(where: { $0.id == id }), isTargetFront(entry) {
            restoreField(id: id)
        }
        pendingRestore = nil
    }

    /// A quit app leaves the switcher immediately.
    private func removeTerminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            pruneClosedApps()
            return
        }
        let pid = app.processIdentifier
        let bundle = app.bundleIdentifier
        let before = entries.count
        entries.removeAll { entry in
            if entry.pid == pid { return true }
            guard let bundle, entry.bundleId == bundle else { return false }
            return runningApp(for: entry) == nil
        }
        guard entries.count != before else { return }
        forgetMissingCurrent()
        onChange?(snapshots())
    }

    private func pruneClosedApps() {
        let before = entries.count
        entries.removeAll { runningApp(for: $0) == nil }
        guard entries.count != before else { return }
        forgetMissingCurrent()
        onChange?(snapshots())
    }

    private func forgetMissingCurrent() {
        if !entries.contains(where: { $0.key == lastKey }) {
            lastKey = ""
        }
        if let pending = pendingRestore, !entries.contains(where: { $0.key == pending.key }) {
            pendingRestore = nil
            restoreGeneration += 1
        }
    }

    private func poll() {
        if let pending = pendingRestore, pending.until <= Date() {
            pendingRestore = nil
        }
        let listChanged = syncOpenApps()
        if pendingRestore != nil {
            if listChanged { onChange?(snapshots()) }
            return
        }
        guard MacPermissions.canControlInput else {
            if listChanged { onChange?(snapshots()) }
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular,
              app.bundleIdentifier != Bundle.main.bundleIdentifier,
              !app.isTerminated
        else {
            if listChanged { onChange?(snapshots()) }
            return
        }

        let appName = (app.localizedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !appName.isEmpty else {
            if listChanged { onChange?(snapshots()) }
            return
        }

        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        let focused = copyElement(axApp, kAXFocusedUIElementAttribute as CFString)
        let role = focused.flatMap { stringAttribute($0, kAXRoleAttribute as CFString) } ?? ""
        let ignored = Self.ignoredRoles.contains(role)
        let isField = !ignored && Self.fieldRoles.contains(role)
        let label = focused.flatMap { fieldLabel($0) }
        let window = focused.flatMap { copyElement($0, kAXWindowAttribute as CFString) }
            ?? copyElement(axApp, kAXFocusedWindowAttribute as CFString)
        let windowTitle = window.flatMap { stringAttribute($0, kAXTitleAttribute as CFString) } ?? ""

        let bundleId = app.bundleIdentifier ?? "pid.\(app.processIdentifier)"
        let browser = BrowserIdentity.resolve(
            bundleId: bundleId,
            pid: app.processIdentifier,
            windowTitle: windowTitle
        )
        let detail: String = {
            if let browser { return truncate(browser.detail) }
            if isField, let label, !label.isEmpty { return truncate(label) }
            if !windowTitle.isEmpty, windowTitle.caseInsensitiveCompare(appName) != .orderedSame {
                return truncate(windowTitle)
            }
            if isField {
                return stringAttribute(focused!, kAXRoleDescriptionAttribute as CFString) ?? "Text field"
            }
            return ""
        }()
        let key = applicationKey(for: app)
        if key == lastKey {
            refresh(
                key: key,
                focused: focused,
                window: window,
                pid: app.processIdentifier,
                detail: detail,
                role: role,
                label: label ?? "",
                windowTitle: windowTitle,
                isField: focused != nil && !ignored
            )
            if listChanged { onChange?(snapshots()) }
            return
        }
        lastKey = key
        recordFrontmost(
            key: key,
            app: app,
            bundleId: bundleId,
            appName: appName,
            detail: detail,
            role: role,
            label: label ?? "",
            windowTitle: windowTitle,
            isField: focused != nil && !ignored,
            focused: focused,
            window: window
        )
        onChange?(snapshots())
    }

    /// Every open app, most recently used first. Apps that have not come forward yet
    /// keep their launch time so a newer launch still sorts ahead of an older one.
    private func syncOpenApps() -> Bool {
        let apps = openApplications()
        var seen = Set<String>()
        var changed = false
        for app in apps {
            let key = applicationKey(for: app)
            if seen.contains(key) { continue }
            seen.insert(key)
            let name = (app.localizedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if let index = entries.firstIndex(where: { $0.key == key }) {
                let stillRunning = apps.contains { $0.processIdentifier == entries[index].pid }
                if !stillRunning {
                    entries[index].pid = app.processIdentifier
                    changed = true
                }
                if entries[index].icon == nil, let icon = icon(for: app, key: key) {
                    entries[index].icon = icon
                    changed = true
                }
            } else {
                entries.append(Entry(
                    id: UUID().uuidString,
                    key: key,
                    bundleId: app.bundleIdentifier ?? "pid.\(app.processIdentifier)",
                    pid: app.processIdentifier,
                    appName: name,
                    detail: "",
                    role: "",
                    label: "",
                    windowTitle: "",
                    isField: false,
                    element: nil,
                    window: nil,
                    icon: icon(for: app, key: key),
                    lastUsed: app.launchDate ?? .distantPast
                ))
                changed = true
            }
        }
        let before = entries.count
        entries.removeAll { !seen.contains($0.key) }
        if entries.count != before {
            changed = true
            forgetMissingCurrent()
        }
        if changed {
            sortByRecency()
        }
        return changed
    }

    private func recordFrontmost(
        key: String,
        app: NSRunningApplication,
        bundleId: String,
        appName: String,
        detail: String,
        role: String,
        label: String,
        windowTitle: String,
        isField: Bool,
        focused: AXUIElement?,
        window: AXUIElement?
    ) {
        if let index = entries.firstIndex(where: { $0.key == key }) {
            entries[index].pid = app.processIdentifier
            entries[index].element = focused
            entries[index].window = window
            entries[index].detail = detail
            entries[index].role = role
            entries[index].label = label
            entries[index].windowTitle = windowTitle
            entries[index].isField = isField
            entries[index].appName = appName
            entries[index].lastUsed = Date()
            if entries[index].icon == nil {
                entries[index].icon = icon(for: app, key: key)
            }
        } else {
            entries.append(Entry(
                id: UUID().uuidString,
                key: key,
                bundleId: bundleId,
                pid: app.processIdentifier,
                appName: appName,
                detail: detail,
                role: role,
                label: label,
                windowTitle: windowTitle,
                isField: isField,
                element: focused,
                window: window,
                icon: icon(for: app, key: key),
                lastUsed: Date()
            ))
        }
        sortByRecency()
    }

    private func sortByRecency() {
        entries.sort { lhs, rhs in
            if lhs.lastUsed != rhs.lastUsed {
                return lhs.lastUsed > rhs.lastUsed
            }
            return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
        }
    }

    private func openApplications() -> [NSRunningApplication] {
        let ownBundle = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular
                && !app.isTerminated
                && app.bundleIdentifier != ownBundle
        }
    }

    /// One switcher row per app. A browser with more than one profile keeps a row per profile.
    private func applicationKey(for app: NSRunningApplication) -> String {
        let bundleId = app.bundleIdentifier ?? ""
        if !bundleId.isEmpty,
           let profile = BrowserIdentity.resolve(bundleId: bundleId, pid: app.processIdentifier, windowTitle: "") {
            return "\(bundleId)|profile|\(profile.token)"
        }
        if !bundleId.isEmpty { return bundleId }
        return "pid.\(app.processIdentifier)"
    }

    private func refresh(
        key: String,
        focused: AXUIElement?,
        window: AXUIElement?,
        pid: pid_t,
        detail: String,
        role: String,
        label: String,
        windowTitle: String,
        isField: Bool
    ) {
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return }
        let detailChanged = entries[index].detail != detail
            || entries[index].windowTitle != windowTitle
            || entries[index].label != label
            || entries[index].role != role
            || entries[index].isField != isField
        entries[index].element = focused ?? entries[index].element
        entries[index].window = window ?? entries[index].window
        entries[index].pid = pid
        entries[index].detail = detail
        entries[index].role = role
        entries[index].label = label
        entries[index].windowTitle = windowTitle
        entries[index].isField = isField
        if detailChanged {
            onChange?(snapshots())
        }
    }

    private func focusEntry(_ entry: Entry, clickWindow: Bool) {
        let running = runningApp(for: entry)
        let pid = running?.processIdentifier ?? entry.pid
        let axApp = AXUIElementCreateApplication(pid)
        let window = resolveWindow(entry, in: axApp)

        if let window {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        }
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        running?.unhide()
        running?.activate(options: [.activateIgnoringOtherApps])

        if clickWindow, let window, let frame = axFrame(window) {
            clickTitleBar(frame)
        }
    }

    private func restoreField(id: String) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        let pid = runningApp(for: entry)?.processIdentifier ?? entry.pid
        let axApp = AXUIElementCreateApplication(pid)
        guard let element = resolveElement(entry, in: axApp) else { return }
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(axApp, kAXFocusedUIElementAttribute as CFString, element)
    }

    private func clickTitleBar(_ frame: CGRect) {
        guard frame.width > 80, frame.height > 16 else { return }
        let point = CGPoint(
            x: frame.minX + min(max(frame.width * 0.55, 88), frame.width - 28),
            y: frame.minY + min(14, max(frame.height * 0.08, 8))
        )
        mouse.click(at: point)
    }

    private func resolveWindow(_ entry: Entry, in app: AXUIElement) -> AXUIElement? {
        if let window = entry.window, isAlive(window) {
            return window
        }
        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success {
           let windows = axElements(windowsRef)
            if !entry.windowTitle.isEmpty,
               let match = windows.first(where: { stringAttribute($0, kAXTitleAttribute as CFString) == entry.windowTitle }) {
                return match
            }
            if let first = windows.first {
                return first
            }
        }
        return copyElement(app, kAXFocusedWindowAttribute as CFString)
    }

    private func resolveElement(_ entry: Entry, in app: AXUIElement) -> AXUIElement? {
        if let element = entry.element, isAlive(element) {
            return element
        }
        guard let window = resolveWindow(entry, in: app) else { return nil }
        var remaining = 80
        return search(window, depth: 0, remaining: &remaining) { candidate in
            let role = stringAttribute(candidate, kAXRoleAttribute as CFString) ?? ""
            if !entry.role.isEmpty, role != entry.role { return false }
            if entry.label.isEmpty { return Self.fieldRoles.contains(role) }
            return fieldLabel(candidate) == entry.label
        }
    }

    private func search(
        _ element: AXUIElement,
        depth: Int,
        remaining: inout Int,
        match: (AXUIElement) -> Bool
    ) -> AXUIElement? {
        guard depth < 10, remaining > 0 else { return nil }
        remaining -= 1
        if match(element) { return element }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success else {
            return nil
        }
        let children = axElements(childrenRef)
        guard !children.isEmpty else {
            return nil
        }
        for child in children {
            if let found = search(child, depth: depth + 1, remaining: &remaining, match: match) {
                return found
            }
        }
        return nil
    }

    private func axFrame(_ element: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionValue = positionRef,
              let sizeValue = sizeRef
        else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }

    private func isAlive(_ element: AXUIElement) -> Bool {
        stringAttribute(element, kAXRoleAttribute as CFString) != nil
    }

    private func axElements(_ value: CFTypeRef?) -> [AXUIElement] {
        guard let array = value as? NSArray else { return [] }
        return (0..<array.count).map { array[$0] as! AXUIElement }
    }

    private func runningApp(for entry: Entry) -> NSRunningApplication? {
        let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        if let exact = apps.first(where: { $0.processIdentifier == entry.pid }) {
            return exact
        }
        if let token = profileToken(of: entry) {
            let sameBundle = apps.filter { $0.bundleIdentifier == entry.bundleId }
            if let match = sameBundle.first(where: { candidate in
                BrowserIdentity.resolve(
                    bundleId: entry.bundleId,
                    pid: candidate.processIdentifier,
                    windowTitle: entry.windowTitle
                )?.token == token
            }) {
                return match
            }
        }
        guard !entry.bundleId.hasPrefix("pid.") else { return nil }
        return apps.first { $0.bundleIdentifier == entry.bundleId }
    }

    private func isTargetFront(_ entry: Entry) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        if let target = runningApp(for: entry), front.processIdentifier == target.processIdentifier {
            return true
        }
        if let token = profileToken(of: entry),
           front.bundleIdentifier == entry.bundleId,
           BrowserIdentity.resolve(
            bundleId: entry.bundleId,
            pid: front.processIdentifier,
            windowTitle: frontmostWindowTitle(pid: front.processIdentifier)
           )?.token == token {
            return true
        }
        return false
    }

    private func profileToken(of entry: Entry) -> String? {
        let parts = entry.key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts[1] == "profile" else { return nil }
        return String(parts[2])
    }

    private func frontmostWindowTitle(pid: pid_t) -> String {
        let app = AXUIElementCreateApplication(pid)
        return copyElement(app, kAXFocusedWindowAttribute as CFString)
            .flatMap { stringAttribute($0, kAXTitleAttribute as CFString) } ?? ""
    }

    private func fieldLabel(_ element: AXUIElement) -> String? {
        firstNonEmpty(
            stringAttribute(element, kAXPlaceholderValueAttribute as CFString),
            stringAttribute(element, kAXTitleAttribute as CFString),
            stringAttribute(element, kAXDescriptionAttribute as CFString)
        )
    }

    private func copyElement(_ parent: AXUIElement, _ name: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, name, &value) == .success, let value else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func stringAttribute(_ element: AXUIElement, _ name: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success, let value else {
            return nil
        }
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let text = value as? NSAttributedString {
            let trimmed = text.string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    private func icon(for app: NSRunningApplication, key: String) -> Data? {
        if let cached = iconCache[key] { return cached }
        guard let image = app.icon else { return nil }
        let data = png(image, size: 32)
        if let data {
            iconCache[key] = data
        }
        return data
    }

    private func png(_ image: NSImage, size: CGFloat) -> Data? {
        let pixels = Int(size)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private func firstNonEmpty(_ values: String?...) -> String? {
        values.first { text in
            guard let text else { return false }
            return !text.isEmpty
        } ?? nil
    }

    private func truncate(_ text: String) -> String {
        if text.count <= 42 { return text }
        return String(text.prefix(41)) + "…"
    }

    private static let fieldRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField",
        "AXSecureTextField"
    ]

    private static let ignoredRoles: Set<String> = [
        "AXMenu",
        "AXMenuItem",
        "AXMenuBar",
        "AXMenuBarItem"
    ]
}

private struct Entry {
    let id: String
    let key: String
    let bundleId: String
    var pid: pid_t
    var appName: String
    var detail: String
    var role: String
    var label: String
    var windowTitle: String
    var isField: Bool
    var element: AXUIElement?
    var window: AXUIElement?
    var icon: Data?
    var lastUsed: Date

    func snapshot(current: Bool) -> FocusTarget {
        FocusTarget(id: id, key: key, app: appName, detail: detail, isField: isField, isCurrent: current, icon: icon)
    }
}
