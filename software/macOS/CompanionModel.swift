import AppKit
import Combine
import Foundation
import ServiceManagement

@MainActor
final class CompanionModel: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var listeningPort = 48123
    @Published private(set) var hasClient = false
    @Published private(set) var clientName = ""
    @Published private(set) var lastAction = ""
    @Published private(set) var canControlInput = false
    @Published var lastError: String?

    let settings: CompanionSettings
    let server: ControlServer
    private let router: InputRouter
    private let lens = ScreenLens()
    private let focus: MacFocusTracker

    init() {
        let settings = CompanionSettings()
        self.settings = settings
        self.server = ControlServer(settings: settings)
        settings.onComputerNameChange = { [weak server] name in
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            server?.sendToClient(ProtocolCodec.computerName(String(trimmed.prefix(64))))
        }
        let mouse = MacMouseController()
        let router = InputRouter(mouse: mouse)
        self.router = router
        let focus = MacFocusTracker(mouse: mouse)
        self.focus = focus
        server.onClientChange = { [weak self] name, resetFocus in
            Task { @MainActor in
                guard let self else { return }
                if resetFocus {
                    self.focus.resetHistory()
                }
                self.hasClient = name != nil
                self.clientName = name ?? ""
                // A replacement hello never reports the old client as gone, so clear
                // leftover zoom, mute, and held buttons for both drop and replace.
                self.router.releaseHeldInput()
                self.router.restoreAudio()
                self.lens.hide()
                if name != nil {
                    self.server.sendToClient(ProtocolCodec.focusTargets(self.focus.snapshots()))
                }
            }
        }
        server.onCommand = { [weak self, router, focus] command in
            if case .zoom(let on, let amount) = command {
                Task { @MainActor in
                    self?.lens.set(on: on, amount: amount) { message in
                        self?.lastError = message
                    }
                }
                return
            }
            if case .focusTarget(let id) = command {
                DispatchQueue.main.async {
                    focus.activate(id: id)
                    self?.lastAction = "Restored focus"
                }
                return
            }
            router.handle(command)
            if Self.shouldNote(command) {
                DispatchQueue.main.async {
                    self?.note(command)
                }
            }
        }
        server.onError = { [weak self] message in
            Task { @MainActor in
                self?.lastError = message
            }
        }

        focus.onChange = { [weak self] items in
            Task { @MainActor in
                self?.server.sendToClient(ProtocolCodec.focusTargets(items))
            }
        }
        focus.start()

        refreshPermissions()
        MacPermissions.request()
        start()
    }

    var statusLine: String {
        if hasClient {
            return "iPhone connected"
        }
        if isListening {
            return "iPhone not connected"
        }
        return "Server stopped"
    }

    func start() {
        do {
            let port = min(max(settings.port, 1), 65_535)
            if settings.port != port {
                settings.port = port
            }
            listeningPort = port
            try server.start(port: UInt16(port))
            isListening = true
            lastError = nil
        } catch {
            // Bluetooth is already advertising, so the phone can still connect off Wi-Fi.
            isListening = true
            lastError = error.localizedDescription
        }
    }

    func stop() {
        server.stop()
        isListening = false
        hasClient = false
        clientName = ""
    }

    func restart() {
        stop()
        start()
    }

    func disconnectClient() {
        server.disconnectClient(notifyingPhone: true)
    }

    func regeneratePIN() {
        settings.regeneratePIN()
        server.disconnectClient()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func revealAccessibilitySettings() {
        MacPermissions.request()
        MacPermissions.openAccessibilitySettings()
        refreshPermissions()
    }

    func refreshPermissions() {
        canControlInput = MacPermissions.canControlInput
        if !canControlInput {
            lastError = "Enable OpenPointer Companion in Privacy → Accessibility. Moving the cursor is not enough for clicks and typing."
        } else if lastError?.contains("Accessibility") == true {
            lastError = nil
        }
    }

    func quit() {
        lens.hide()
        router.restoreAudio()
        stop()
        NSApplication.shared.terminate(nil)
    }

    nonisolated private static func shouldNote(_ command: Command) -> Bool {
        switch command {
        case .mouseMove, .scroll, .mute, .zoom:
            return false
        case .text(let text, _) where text.count <= 2:
            return false
        default:
            return true
        }
    }

    private func note(_ command: Command) {
        switch command {
        case .mouseClick:
            lastAction = "Received click"
        case .mouseDown:
            lastAction = "Received mouse down"
        case .mouseUp:
            lastAction = "Received mouse up"
        case .text(let text, let mode):
            lastAction = mode == .replace ? "Replace text: \(text)" : "Received text: \(text)"
        case .key(let key, _):
            lastAction = "Received key: \(key)"
        case .undoInsert:
            lastAction = "Received undo insert"
        case .image:
            lastAction = "Received image"
        case .search:
            lastAction = "Opened search"
        default:
            break
        }
    }
}
