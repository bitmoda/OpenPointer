import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.settings.savedComputers) { computer in
                        Button {
                            model.selectComputer(computer.computerId)
                        } label: {
                            HStack {
                                Circle()
                                    .fill(model.connection.isConnected(to: computer.computerId) ? Theme.connected : Theme.secondary)
                                    .frame(width: 10, height: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(computer.name)
                                        .foregroundStyle(Theme.text)
                                    Text(machineDetail(computer))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if computer.computerId == model.settings.activeComputerId {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Forget", role: .destructive) {
                                model.forgetComputer(computer.computerId)
                            }
                        }
                    }
                    Button("Scan to pair") {
                        model.connection.beginPairScan()
                        scanning = true
                    }
                    Button("Disconnect", role: .destructive) {
                        model.connection.disconnect()
                    }
                } header: {
                    Text("Computers")
                } footer: {
                    Text(model.settings.savedComputers.count > 1
                         ? "Use the arrows at the top of the remote to switch computers."
                         : "Scan another computer to control more than one machine from this phone.")
                }

                Section("Air mouse") {
                    slider("Sensitivity", value: bind(\.sensitivity), range: 0.4...3.0)
                    slider("Acceleration", value: bind(\.acceleration), range: 0.4...2.4)
                    slider("Smoothing", value: bind(\.smoothing), range: 0...0.72)
                    slider("Dead zone", value: bind(\.deadZone), range: 0...0.12)
                    Toggle("Invert X", isOn: bind(\.invertX))
                    Toggle("Invert Y", isOn: bind(\.invertY))
                    Button("Calibrate") {
                        dismiss()
                        model.showCalibration = true
                    }
                }

                Section("About") {
                    LabeledContent("App", value: "OpenPointer")
                    LabeledContent("Protocol", value: "v\(ProtocolVersion.current)")
                    Text("Hold the phone like a remote, point at the screen, and move your wrist. Three-finger tap recenters the pointer.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .listRowBackground(Theme.row)
            .background(GlassBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $scanning) {
                PairScanView(
                    onClose: { scanning = false },
                    onPaired: {
                        scanning = false
                        dismiss()
                    }
                )
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func bind(_ keyPath: ReferenceWritableKeyPath<SettingsStore, Double>) -> Binding<Double> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { model.settings[keyPath: keyPath] = $0 }
        )
    }

    private func bind(_ keyPath: ReferenceWritableKeyPath<SettingsStore, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { model.settings[keyPath: keyPath] = $0 }
        )
    }

    private func machineDetail(_ computer: SavedComputer) -> String {
        var parts: [String] = []
        if computer.computerId == model.settings.activeComputerId { parts.append("Controlling") }
        parts.append(model.connection.isConnected(to: computer.computerId) ? "Connected" : "Not connected")
        return parts.joined(separator: " · ")
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue, format: .number.precision(.fractionLength(2)))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
                .tint(Theme.accent)
        }
    }
}
