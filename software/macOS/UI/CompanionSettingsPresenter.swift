import AppKit
import SwiftUI

@MainActor
enum CompanionSettingsPresenter {
    private static var window: NSWindow?
    private static var closeObserver: NSObjectProtocol?

    static func show(model: CompanionModel) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()

        if let window {
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            return
        }

        let root = SettingsWindow()
            .environmentObject(model)
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 324, height: 520),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "OpenPointer Companion Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.center()
        window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.makeFirstResponder(nil)
        self.window = window
        observeClose()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private static func observeClose() {
        guard closeObserver == nil else { return }
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let closing = notification.object as? NSWindow else { return }
            Task { @MainActor in
                guard closing === window else { return }
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
