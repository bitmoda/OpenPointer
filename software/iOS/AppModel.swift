import Combine
import SwiftUI
import UIKit

@MainActor
final class AppModel: ObservableObject {
    let settings: SettingsStore
    let history: PreviewHistoryStore
    let connection: ConnectionManager
    let airMouse: AirMouseController
    let touchMouse: TouchMouseController
    let voice: VoiceController
    let keyboard: KeyboardController

    @Published var showConnect = false
    @Published var showSettings = false
    @Published var showCalibration = false
    @Published var showPointingCalibration = false
    @Published var pointingCalibrationIds: [String] = []
    @Published var launchPhase: LaunchPhase

    private var cancellables = Set<AnyCancellable>()
    private var didStart = false
    private var launchTimeoutTask: Task<Void, Never>?
    /// Set when the computer manager starts a connection to a computer that was not already connected.
    private var pendingConnectCloseId: String?
    private static let launchTimeout: Duration = .seconds(16)

    enum LaunchPhase {
        case connecting
        case unavailable
        case remote
    }

    init() {
        let settings = SettingsStore()
        let history = PreviewHistoryStore()
        let connection = ConnectionManager(settings: settings)
        self.settings = settings
        self.history = history
        self.connection = connection
        self.airMouse = AirMouseController(settings: settings, connection: connection)
        self.touchMouse = TouchMouseController(connection: connection)
        self.voice = VoiceController(connection: connection, history: history)
        self.keyboard = KeyboardController(connection: connection)
        self.launchPhase = settings.hasSavedComputer ? .connecting : .unavailable
        connection.onMachineSwitch = { [weak self] in
            self?.airMouse.noteMachineSwitch()
        }

        // Nested @Published values notify in willSet. Refresh on the next turn so
        // RemoteView reads the cleared transcript instead of the text that was just sent.
        forwardChanges(from: connection)
        forwardChanges(from: settings)
        forwardChanges(from: history)
        forwardChanges(from: voice)
        forwardChanges(from: airMouse)

        updateIdleTimer()

        connection.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.updateIdleTimer()
                self?.handleLaunchConnection(state)
            }
            .store(in: &cancellables)
    }

    var isConnected: Bool {
        if case .connected = connection.state { return true }
        return false
    }

    /// Start motion and the saved connection after the first screen is up.
    func startAfterLaunch() {
        guard !didStart else { return }
        didStart = true
        refreshInput()
        if settings.hasSavedComputer {
            beginLaunchConnection()
        } else {
            launchPhase = .unavailable
        }
    }

    private func beginLaunchConnection() {
        launchPhase = .connecting
        startLaunchTimeout()
        connection.connectToSavedComputers()
    }

    private func startLaunchTimeout() {
        launchTimeoutTask?.cancel()
        launchTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: Self.launchTimeout)
            guard let self, !Task.isCancelled else { return }
            guard self.launchPhase == .connecting, !self.isConnected else { return }
            self.connection.disconnect()
            self.showScanner()
        }
    }

    private func handleLaunchConnection(_ state: ConnectionState) {
        switch state {
        case .connected:
            launchTimeoutTask?.cancel()
            launchTimeoutTask = nil
            launchPhase = .remote
            if let pending = pendingConnectCloseId,
               connection.isConnected(to: pending) || connection.activeComputerId.caseInsensitiveCompare(pending) == .orderedSame {
                showConnect = false
                pendingConnectCloseId = nil
            }
        case .disconnected:
            // Wi-Fi and Bluetooth handoff keeps seeking, so the scanner stays closed.
            guard didStart, !connection.isSeekingConnection else { return }
            pendingConnectCloseId = nil
            showScanner()
        case .connecting, .authenticating, .reconnecting:
            break
        }
    }

    private func showScanner() {
        guard !connection.isSeekingConnection else { return }
        launchTimeoutTask?.cancel()
        launchTimeoutTask = nil
        showConnect = false
        showSettings = false
        showCalibration = false
        showPointingCalibration = false
        pendingConnectCloseId = nil
        launchPhase = .unavailable
    }

    func refreshInput() {
        endPointingHold()
        airMouse.start()
    }

    var activeMachineName: String {
        if case .connected(let name) = connection.state, !name.isEmpty {
            return name
        }
        return settings.savedComputer?.name ?? "Computer"
    }

    func beginPointingHold() {
        airMouse.start()
        airMouse.setClutch(true)
    }

    func endPointingHold() {
        airMouse.setClutch(false)
    }

    func recenterAirMouse() {
        airMouse.recenter()
        Haptics.tick()
    }

    func calibrateAirMouse() {
        airMouse.calibrate()
        Haptics.tick()
    }

    func beginPointingCalibration(ids: [String]? = nil) {
        let targets = ids ?? settings.savedComputers.map(\.computerId)
        guard !targets.isEmpty else { return }
        pointingCalibrationIds = targets
        showConnect = false
        showSettings = false
        showCalibration = false
        showPointingCalibration = true
        connection.aimSwitchingEnabled = false
        airMouse.start()
    }

    func finishPointingCalibration() {
        showPointingCalibration = false
        connection.aimSwitchingEnabled = true
    }

    func capturePointingCalibration(for computerId: String) async -> PointingCaptureResult {
        airMouse.start()
        var ready = false
        for _ in 0..<20 {
            if airMouse.currentAim() != nil {
                ready = true
                break
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard ready else { return .notReady }
        var samples: [SIMD3<Double>] = []
        for _ in 0..<16 {
            if let aim = airMouse.currentAim() {
                samples.append(aim)
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard samples.count >= 10, let mean = AimMath.average(samples) else { return .notReady }
        if AimMath.spread(samples, around: mean) > 0.12 { return .moved }
        settings.setAim(AimPose(mean), for: computerId)
        Haptics.tick()
        return .saved
    }

    func selectComputer(_ computerId: String) {
        connection.switchToComputer(computerId)
        Haptics.tick()
    }

    /// Computer manager tap. Stay open when that computer is already connected.
    /// Close only after a computer that was not connected finishes connecting.
    func chooseComputerFromManager(_ computerId: String) {
        let alreadyConnected = connection.isConnected(to: computerId)
        selectComputer(computerId)
        pendingConnectCloseId = alreadyConnected ? nil : computerId
    }

    func selectAdjacentComputer(step: Int) {
        let computers = settings.savedComputers
        guard computers.count > 1, step != 0 else { return }
        let current = computers.firstIndex { $0.computerId == settings.activeComputerId } ?? 0
        let next = (current + step % computers.count + computers.count) % computers.count
        selectComputer(computers[next].computerId)
    }

    func forgetComputer(_ computerId: String) {
        pendingConnectCloseId = nil
        let wasActive = settings.activeComputerId == computerId
        settings.forgetComputer(id: computerId)
        if settings.savedComputers.isEmpty {
            connection.disconnect()
            return
        }
        if wasActive, let next = settings.savedComputer {
            connection.switchToComputer(next.computerId)
        }
        connection.refreshAfterSavedComputersChanged()
    }

    func handleInterruption() {
        touchMouse.cancelPendingInput()
        touchMouse.endDrag()
        endPointingHold()
        voice.cancel()
        connection.sendZoom(false)
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isConnected
    }

    private func forwardChanges(from object: some ObservableObject) {
        object.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }
}
