import AppKit
import SwiftUI

struct SettingsWindow: View {
    @EnvironmentObject private var model: CompanionModel
    @AppStorage("settingsPane") private var paneRaw = Pane.pairing.rawValue
    @State private var portWhenOpened = 0

    private let qrSide: CGFloat = 280

    private var pane: Pane {
        Pane(rawValue: paneRaw) ?? .pairing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topBar
            paneContent
            if let error = model.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: qrSide + 44, alignment: .topLeading)
        .background(SettingsWindowChrome(title: pane.windowTitle))
        .onAppear {
            portWhenOpened = model.settings.port
            model.refreshPermissions()
        }
        .onDisappear {
            let name = model.settings.normalizedComputerName()
            if model.settings.computerName != name {
                model.settings.computerName = name
            }
            let port = min(max(model.settings.port, 1), 65_535)
            if model.settings.port != port {
                model.settings.port = port
            }
            if port != portWhenOpened {
                model.restart()
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 8) {
            CompanionBrandLockup(detail: headerDetail)
            Spacer(minLength: 8)
            paneButton(.pairing, "qrcode", "Pairing")
            paneButton(.computer, "desktopcomputer", "Computer")
            paneButton(.general, "gearshape", "General")
        }
    }

    private var headerDetail: String {
        if model.hasClient, !model.clientName.isEmpty {
            return "\(pane.windowTitle) · \(model.clientName)"
        }
        return "\(pane.windowTitle) · \(model.statusLine)"
    }

    @ViewBuilder
    private var paneContent: some View {
        switch pane {
        case .pairing:
            pairingPane
        case .computer:
            computerPane
        case .general:
            generalPane
        }
    }

    private var pairingPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            PairingQRView(
                settings: model.settings,
                port: model.listeningPort,
                side: qrSide
            )
            .frame(maxWidth: .infinity)
            settingsRow("Status", model.statusLine)
            if model.hasClient, !model.clientName.isEmpty {
                settingsRow("iPhone", model.clientName)
            }
            VStack(alignment: .leading, spacing: 8) {
                actionButton("Generate New Pairing Code") {
                    model.regeneratePIN()
                }
                if model.hasClient {
                    actionButton("Disconnect iPhone") {
                        model.disconnectClient()
                    }
                }
            }
        }
    }

    private var computerPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            labeledField("Computer Name") {
                TextField("Computer Name", text: Binding(
                    get: { model.settings.computerName },
                    set: { model.settings.computerName = $0 }
                ))
                .textFieldStyle(.roundedBorder)
            }
            labeledField("Port") {
                TextField("Port", value: Binding(
                    get: { model.settings.port },
                    set: { model.settings.port = $0 }
                ), format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
            }
            Text("The connected iPhone uses this name. A new port starts working when you close this window.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            settingsRow("Port in Use", String(model.listeningPort))
            actionButton("Restart Listener") {
                model.restart()
            }
        }
    }

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Open at Login", isOn: Binding(
                get: { model.settings.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            settingsRow("Accessibility", model.canControlInput ? "Allowed" : "Needed")
            Text("OpenPointer Companion needs Accessibility permission to move the mouse and type.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            actionButton("Open Accessibility Settings") {
                model.revealAccessibilitySettings()
            }
        }
    }

    private func paneButton(_ pane: Pane, _ systemName: String, _ label: String) -> some View {
        Button {
            paneRaw = pane.rawValue
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(self.pane == pane ? CompanionChrome.accent : Color.primary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(self.pane == pane ? .isSelected : [])
    }

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
    }

    private func settingsRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .font(.body)
    }

    private func labeledField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            content()
        }
    }
}

private enum Pane: String {
    case pairing
    case computer
    case general

    var windowTitle: String {
        switch self {
        case .pairing: return "Pairing"
        case .computer: return "Computer"
        case .general: return "General"
        }
    }
}

private struct SettingsWindowChrome: NSViewRepresentable {
    var title: String

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            apply(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            apply(to: nsView.window)
        }
    }

    private func apply(to window: NSWindow?) {
        guard let window else { return }
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        window.standardWindowButton(.zoomButton)?.isEnabled = false
    }
}
