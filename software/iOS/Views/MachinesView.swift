import SwiftUI

struct MachinesView: View {
    @EnvironmentObject private var model: AppModel
    var showsClose: Bool = false
    var onClose: (() -> Void)? = nil
    var onScan: (() -> Void)? = nil

    var body: some View {
        List {
            Section {
                ForEach(model.settings.savedComputers) { computer in
                    machineRow(computer)
                }
                Button("Scan to pair") {
                    if let onScan {
                        onScan()
                    }
                }
                if model.connection.state.isActive || model.connection.isSeekingConnection {
                    Button("Disconnect", role: .destructive) {
                        model.connection.disconnect()
                    }
                }
            } header: {
                Text("Computers")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let error = model.connection.lastError, !error.isEmpty {
                        Text(error)
                            .foregroundStyle(Theme.mic)
                    }
                    Text(footer)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(Theme.row)
        .background(GlassBackground())
        .navigationTitle("Computers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { onClose?() }
                }
            }
        }
    }

    private var footer: String {
        if model.settings.savedComputers.count > 1 {
            return "Use the arrows at the top of the remote to switch computers."
        }
        return "Scan another computer to control more than one machine from this phone."
    }

    private func machineRow(_ computer: SavedComputer) -> some View {
        let active = computer.computerId == model.settings.activeComputerId
        let connected = model.connection.isConnected(to: computer.computerId)
        return Button {
            model.chooseComputerFromManager(computer.computerId)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(connected ? Theme.connected : Theme.secondary)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(computer.name)
                        .foregroundStyle(Theme.text)
                    Text(detail(computer, connected: connected, active: active))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if active {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Forget", role: .destructive) {
                model.forgetComputer(computer.computerId)
            }
        }
        .contextMenu {
            Button("Forget", role: .destructive) {
                model.forgetComputer(computer.computerId)
            }
        }
    }

    private func detail(_ computer: SavedComputer, connected: Bool, active: Bool) -> String {
        var parts: [String] = []
        if active { parts.append("Controlling") }
        parts.append(connected ? "Connected" : "Not connected")
        return parts.joined(separator: " · ")
    }
}
