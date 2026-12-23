import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

enum MacPermissions {
    static var canControlInput: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func request() -> Bool {
        if !CGPreflightPostEventAccess() {
            CGRequestPostEventAccess()
        }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        return canControlInput
    }

    static func openAccessibilitySettings() {
        open(panes: [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ])
    }

    private static func open(panes: [String]) {
        for raw in panes {
            if let url = URL(string: raw) {
                NSWorkspace.shared.open(url)
                return
            }
        }
    }
}
