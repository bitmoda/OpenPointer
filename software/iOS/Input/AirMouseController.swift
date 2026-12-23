import Combine
import CoreMotion
import Foundation
import simd
import UIKit

final class AirMouseController: ObservableObject, @unchecked Sendable {
    @Published private(set) var isClutching = false

    private let settings: SettingsStore
    private let connection: ConnectionManager
    private let motion = CMMotionManager()
    private let queue = OperationQueue()
    private let snapshotLock = NSLock()
    private var lastTimestamp: TimeInterval?
    private var filteredDX = 0.0
    private var filteredDY = 0.0
    private var pausedUntilStill = false
    private var started = false
    private var clutchEngaged = false
    private var motionPaused = false
    private var snapshot = MotionSettings()
    private var screenUp = SIMD3<Double>(0, 1, 0)
    private var latestAim: SIMD3<Double>?
    private var magnetic = CMMagneticField(x: 0, y: 0, z: 0)
    private var usingMagneticNorth = false
    private var orientationObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()

    @MainActor
    init(settings: SettingsStore, connection: ConnectionManager) {
        self.settings = settings
        self.connection = connection
        queue.name = "com.openpointer.motion"
        queue.qualityOfService = .userInteractive
        queue.maxConcurrentOperationCount = 1
        refreshSnapshot()
        Publishers.CombineLatest(
            Publishers.CombineLatest3(settings.$sensitivity, settings.$acceleration, settings.$smoothing),
            Publishers.CombineLatest3(settings.$deadZone, settings.$invertX, settings.$invertY)
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            self?.refreshSnapshot()
        }
        .store(in: &cancellables)
        beginOrientationTracking()
    }

    func refreshInterfaceOrientation() {
        refreshScreenUp()
    }

    func start() {
        refreshScreenUp()
        guard motion.isDeviceMotionAvailable else { return }
        startMagnetometer()
        if started, motion.isDeviceMotionActive { return }
        if started {
            motion.stopDeviceMotionUpdates()
        }
        started = true
        snapshotLock.lock()
        lastTimestamp = nil
        snapshotLock.unlock()
        motion.deviceMotionUpdateInterval = 1.0 / 90.0
        let frames = CMMotionManager.availableAttitudeReferenceFrames()
        let frame: CMAttitudeReferenceFrame = frames.contains(.xMagneticNorthZVertical)
            ? .xMagneticNorthZVertical
            : .xArbitraryZVertical
        snapshotLock.lock()
        usingMagneticNorth = frame == .xMagneticNorthZVertical
        snapshotLock.unlock()
        motion.startDeviceMotionUpdates(using: frame, to: queue) { [weak self] data, _ in
            guard let data else { return }
            self?.process(data)
        }
    }

    private func startMagnetometer() {
        guard motion.isMagnetometerAvailable, !motion.isMagnetometerActive else { return }
        motion.magnetometerUpdateInterval = 1.0 / 60.0
        motion.startMagnetometerUpdates(to: queue) { [weak self] data, _ in
            guard let self, let data else { return }
            self.snapshotLock.lock()
            self.magnetic = data.magneticField
            self.snapshotLock.unlock()
        }
    }

    private func magneticField(from data: CMDeviceMotion) -> CMMagneticField {
        let motionField = data.magneticField.field
        let motionLength = sqrt(motionField.x * motionField.x + motionField.y * motionField.y + motionField.z * motionField.z)
        if motionLength > 8 {
            return motionField
        }
        return magnetic
    }

    func setClutch(_ engaged: Bool) {
        if engaged {
            refreshScreenUp()
            start()
        }
        snapshotLock.lock()
        let changed = clutchEngaged != engaged
        clutchEngaged = engaged
        if engaged && changed {
            filteredDX = 0
            filteredDY = 0
        }
        if !engaged {
            motionPaused = false
        }
        snapshotLock.unlock()
        guard changed else { return }
        DispatchQueue.main.async {
            self.isClutching = engaged
        }
    }

    func setMotionPaused(_ paused: Bool) {
        snapshotLock.lock()
        let changed = motionPaused != paused
        motionPaused = paused
        if changed {
            filteredDX = 0
            filteredDY = 0
            lastTimestamp = nil
        }
        snapshotLock.unlock()
    }

    func recenter() {
        snapshotLock.lock()
        pausedUntilStill = true
        lastTimestamp = nil
        resetFilters()
        snapshotLock.unlock()
    }

    func calibrate() {
        recenter()
    }

    func currentAim() -> SIMD3<Double>? {
        snapshotLock.lock()
        defer { snapshotLock.unlock() }
        return latestAim
    }

    func noteMachineSwitch() {
        snapshotLock.lock()
        pausedUntilStill = true
        lastTimestamp = nil
        resetFilters()
        snapshotLock.unlock()
    }

    private func refreshSnapshot() {
        let next = MotionSettings(
            sensitivity: settings.sensitivity,
            acceleration: settings.acceleration,
            smoothing: settings.smoothing,
            deadZone: settings.deadZone,
            invertX: settings.invertX,
            invertY: settings.invertY
        )
        snapshotLock.lock()
        snapshot = next
        snapshotLock.unlock()
    }

    private func process(_ data: CMDeviceMotion) {
        snapshotLock.lock()
        let settings = snapshot
        let engaged = clutchEngaged
        let paused = motionPaused
        let pointing = screenUp
        if let sample = currentSample(from: data, screenUp: pointing) {
            latestAim = AimMath.blend(latestAim, toward: sample, amount: 0.16)
        }
        guard engaged, !paused else {
            lastTimestamp = data.timestamp
            snapshotLock.unlock()
            return
        }

        let omega = SIMD3(data.rotationRate.x, data.rotationRate.y, data.rotationRate.z)
        let gyro = simd_length(omega)

        if pausedUntilStill {
            if gyro < 0.08 {
                pausedUntilStill = false
                lastTimestamp = data.timestamp
            }
            snapshotLock.unlock()
            return
        }

        guard let lastTimestamp else {
            self.lastTimestamp = data.timestamp
            snapshotLock.unlock()
            return
        }

        let rawDt = data.timestamp - lastTimestamp
        self.lastTimestamp = data.timestamp
        guard rawDt > 0 else {
            snapshotLock.unlock()
            return
        }
        let dt = min(rawDt, 1.0 / 30.0)

        let rates = Self.pointerRates(gravity: data.gravity, rotation: omega, pointing: pointing)
        let yaw = Self.deadZone(rates.yaw, threshold: settings.deadZone)
        let pitch = Self.deadZone(rates.pitch, threshold: settings.deadZone)

        // Tilt the top of the screen up → cursor up (negative screen Y).
        let gain = 3_600.0 * settings.sensitivity
        var dx = Self.ballistics(yaw, dt: dt, gain: gain, acceleration: settings.acceleration)
        var dy = Self.ballistics(pitch, dt: dt, gain: gain, acceleration: settings.acceleration)

        if settings.invertX { dx = -dx }
        if settings.invertY { dy = -dy }

        let alpha = min(max(1.0 - settings.smoothing, 0.18), 1.0)
        filteredDX = filteredDX * (1 - alpha) + dx * alpha
        filteredDY = filteredDY * (1 - alpha) + dy * alpha
        let sendX = filteredDX
        let sendY = filteredDY
        snapshotLock.unlock()

        if sendX.isFinite, sendY.isFinite {
            // Sub-pixel steps stay in the Mac remainder. Dropping them here made the cursor hitch.
            connection.sendMouseMove(dx: sendX, dy: sendY)
        }
    }

    /// Caller holds `snapshotLock`.
    private func currentSample(from data: CMDeviceMotion, screenUp: SIMD3<Double>) -> SIMD3<Double>? {
        if usingMagneticNorth, data.heading >= 0,
           let fused = AimMath.pointingVector(attitude: data.attitude, screenUp: screenUp) {
            return fused
        }
        return AimMath.pointingVector(gravity: data.gravity, magnetic: magneticField(from: data), screenUp: screenUp)
    }

    /// Caller holds `snapshotLock`.
    private func resetFilters() {
        filteredDX = 0
        filteredDY = 0
        lastTimestamp = nil
    }

    private func beginOrientationTracking() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            self.refreshScreenUp()
            guard self.orientationObserver == nil else { return }
            self.orientationObserver = NotificationCenter.default.addObserver(
                forName: UIDevice.orientationDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshScreenUp()
                // Interface orientation can lag the device notification, including a flip
                // between the two landscape directions where the canvas size stays the same.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    self?.refreshScreenUp()
                }
            }
        }
    }

    private func refreshScreenUp() {
        let apply = { [weak self] in
            guard let self else { return }
            guard let axis = Self.screenUpAxis(for: Self.currentInterfaceOrientation()) else { return }
            self.snapshotLock.lock()
            let changed = self.screenUp != axis
            self.screenUp = axis
            if changed {
                self.filteredDX = 0
                self.filteredDY = 0
                self.lastTimestamp = nil
                self.latestAim = nil
            }
            self.snapshotLock.unlock()
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    private static func currentInterfaceOrientation() -> UIInterfaceOrientation {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.interfaceOrientation ?? .portrait
    }

    /// Device axis that points toward the top of the screen in the current interface orientation.
    private static func screenUpAxis(for orientation: UIInterfaceOrientation) -> SIMD3<Double>? {
        switch orientation {
        case .portrait:
            return SIMD3(0, 1, 0)
        case .portraitUpsideDown:
            return SIMD3(0, -1, 0)
        case .landscapeLeft:
            return SIMD3(-1, 0, 0)
        case .landscapeRight:
            return SIMD3(1, 0, 0)
        default:
            return nil
        }
    }

    /// Project gyro onto gravity-relative yaw/pitch so the top of the screen aims like a remote.
    private static func pointerRates(
        gravity: CMAcceleration,
        rotation: SIMD3<Double>,
        pointing: SIMD3<Double>
    ) -> (yaw: Double, pitch: Double) {
        let gravityVector = SIMD3(gravity.x, gravity.y, gravity.z)
        let gravityLength = simd_length(gravityVector)
        guard gravityLength > 0.35 else { return (0, 0) }

        let down = gravityVector / gravityLength
        let up = -down

        var right = simd_cross(up, pointing)
        let rightLength = simd_length(right)
        if rightLength < 0.12 {
            right = simd_cross(pointing, SIMD3<Double>(0, 0, 1))
            let fallbackLength = simd_length(right)
            right = fallbackLength > 0.12 ? right / fallbackLength : SIMD3(1, 0, 0)
        } else {
            right /= rightLength
        }

        let yaw = simd_dot(rotation, down)
        let pitch = simd_dot(rotation, right)
        return (yaw, pitch)
    }

    private static func deadZone(_ value: Double, threshold: Double) -> Double {
        let magnitude = abs(value)
        guard magnitude > threshold else { return 0 }
        return copysign(magnitude - threshold, value)
    }

    /// Pointer ballistics: slow wrist moves stay precise, faster flicks cover a wide desktop.
    private static func ballistics(_ rate: Double, dt: Double, gain: Double, acceleration: Double) -> Double {
        let speed = abs(rate)
        guard speed > 0 else { return 0 }
        let excess = max(0, speed - 0.10)
        let curve = 1.0 + max(0.35, acceleration) * (0.75 * excess + 1.15 * excess * excess)
        return copysign(speed * curve * dt * gain, rate)
    }
}

private struct MotionSettings {
    var sensitivity = 1.0
    var acceleration = 1.0
    var smoothing = 0.36
    var deadZone = 0.03
    var invertX = false
    var invertY = false
}
