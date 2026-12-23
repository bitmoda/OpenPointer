import SwiftUI
import UIKit

struct TouchPadView: UIViewRepresentable {
    var controller: TouchMouseController
    var zoomHolding: Bool = false
    var pointerLive: Bool = false
    var excludedFrames: [CGRect] = []
    var onAirClutch: (Bool) -> Void
    var onFingerSteering: (Bool) -> Void
    var onFingerShift: (CGSize) -> Void = { _ in }

    func makeUIView(context: Context) -> TouchSurfaceView {
        let view = TouchSurfaceView()
        view.controller = controller
        view.zoomHolding = zoomHolding
        view.pointerLive = pointerLive
        view.excludedFrames = excludedFrames
        view.onAirClutch = onAirClutch
        view.onFingerSteering = onFingerSteering
        view.onFingerShift = onFingerShift
        return view
    }

    func updateUIView(_ uiView: TouchSurfaceView, context: Context) {
        uiView.controller = controller
        uiView.onAirClutch = onAirClutch
        uiView.onFingerSteering = onFingerSteering
        uiView.onFingerShift = onFingerShift
        uiView.zoomHolding = zoomHolding
        uiView.pointerLive = pointerLive
        uiView.excludedFrames = excludedFrames
        if zoomHolding {
            uiView.stopFingerSteering()
        }
    }
}

final class TouchSurfaceView: UIView {
    var controller: TouchMouseController?
    var zoomHolding = false
    var pointerLive = false
    var onAirClutch: ((Bool) -> Void)?
    var onFingerSteering: ((Bool) -> Void)?
    var onFingerShift: ((CGSize) -> Void)?
    var excludedFrames: [CGRect] = []
    private var airClutchOn = false
    private var fingerSteering = false
    private var fingerStillWork: DispatchWorkItem?
    private var airMaxTouches = 0
    private var airScrolling = false
    /// Second tap landed before the first tap's click was sent.
    private var doubleHoldArmed = false
    /// Mouse button is down from a double tap that was held.
    private var clickHolding = false
    private var clickHoldTimer: Timer?

    private let slop: CGFloat = 14
    /// A release this soon after touch-down is a click. Pointing can already be on.
    private let quickTapLimit: TimeInterval = 0.28
    /// A second tap held this long presses the mouse button until the finger lifts.
    private let clickHoldDelay: TimeInterval = 0.18
    private var airTouchBeganAt: TimeInterval = 0

    private var active: [UITouch: CGPoint] = [:]
    private var startPoints: [UITouch: CGPoint] = [:]
    private var moved = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        fingerStillWork?.cancel()
        clickHoldTimer?.invalidate()
        if clickHolding {
            withMouse { $0.endDrag() }
        }
        if clickHolding || doubleHoldArmed || !active.isEmpty {
            withMouse { $0.cancelTapAnchor() }
        }
        if airClutchOn {
            onAirClutch?(false)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard bounds.contains(point) else { return false }
        if excludedFrames.contains(where: { $0.insetBy(dx: -4, dy: -4).contains(point) }) {
            return false
        }
        return true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let starting = active.isEmpty
        if starting {
            moved = false
            airScrolling = false
            airMaxTouches = 0
            airTouchBeganAt = ProcessInfo.processInfo.systemUptime
            Haptics.prepare()
            Haptics.tap()
        }
        for touch in touches {
            let point = touch.location(in: self)
            active[touch] = point
            startPoints[touch] = point
        }
        airMaxTouches = max(airMaxTouches, active.count)
        if active.count >= 2 {
            if airClutchOn {
                setAirClutch(false)
            }
            releaseClickHold()
            withMouse { $0.cancelScheduledClick() }
        } else if active.count == 1 {
            if starting {
                if claimSecondTap() {
                    doubleHoldArmed = true
                    // The first tap already put the cursor back. Remember that point again
                    // so wrist motion during the second tap cannot move the click.
                    armTapAnchor()
                    scheduleClickHold()
                } else {
                    armTapAnchor()
                }
            }
            engageAirClutch()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if active.count >= 2 {
            var total = CGPoint.zero
            var samples = 0
            for touch in touches {
                guard let previous = active[touch] else { continue }
                let point = touch.location(in: self)
                total.x += point.x - previous.x
                total.y += point.y - previous.y
                samples += 1
                active[touch] = point
                if let start = startPoints[touch], hypot(point.x - start.x, point.y - start.y) > slop {
                    noteTapMoved()
                }
            }
            guard samples > 0, moved else { return }
            airScrolling = true
            withMouse { $0.cancelScheduledClick() }
            let dx = (total.x / CGFloat(samples)) * 0.35
            let dy = -(total.y / CGFloat(samples)) * 0.35
            withMouse { $0.scroll(dx: dx, dy: dy) }
            return
        }
        for touch in touches {
            let previous = active[touch] ?? touch.location(in: self)
            let point = touch.location(in: self)
            let delta = CGPoint(x: point.x - previous.x, y: point.y - previous.y)
            active[touch] = point
            if let start = startPoints[touch], hypot(point.x - start.x, point.y - start.y) > slop {
                noteTapMoved()
            }
            // The second tap stays a double click or a hold at the first tap.
            // Sliding starts a drag only after that hold has pressed the button.
            if !zoomHolding, pointerLive, delta != .zero, !(doubleHoldArmed && !clickHolding) {
                let speed = hypot(delta.x, delta.y)
                if speed > 0.45 {
                    beginFingerSteering()
                }
                if fingerSteering {
                    onFingerShift?(CGSize(width: delta.x, height: delta.y))
                }
                withMouse { $0.steer(dx: delta.x, dy: delta.y) }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        releaseAirTouches(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        releaseAirTouches(touches)
    }

    private func releaseAirTouches(_ touches: Set<UITouch>) {
        let countAtEnd = active.count
        for touch in touches {
            active[touch] = nil
            startPoints[touch] = nil
        }
        fingerStillWork?.cancel()
        fingerStillWork = nil

        let duration = ProcessInfo.processInfo.systemUptime - airTouchBeganAt
        if active.isEmpty {
            setFingerSteering(false)
            setAirClutch(false)
        }

        guard active.isEmpty else { return }
        if clickHolding || (doubleHoldArmed && duration >= clickHoldDelay) {
            // A second tap held past the drag threshold stays a hold, even if the
            // press timer has not run yet. The press restores the first tap's point.
            if !clickHolding {
                withMouse { $0.beginDrag() }
            }
            clickHolding = false
            doubleHoldArmed = false
            clickHoldTimer?.invalidate()
            clickHoldTimer = nil
            withMouse { $0.endDrag() }
            airMaxTouches = 0
            airScrolling = false
            return
        }
        if doubleHoldArmed {
            doubleHoldArmed = false
            clickHoldTimer?.invalidate()
            clickHoldTimer = nil
            defer {
                airMaxTouches = 0
                airScrolling = false
            }
            // A quick second tap is still a double click, even if the finger drifted.
            // The click restores the cursor to where the first tap began.
            withMouse { $0.doubleClick() }
            return
        }
        defer {
            airMaxTouches = 0
            airScrolling = false
        }
        if airScrolling {
            cancelTapAnchor()
            return
        }
        if !moved, airMaxTouches >= 3 || countAtEnd >= 3 {
            withMouse {
                $0.cancelScheduledClick()
                $0.threeFingerTap()
            }
            return
        }
        guard !moved else {
            cancelTapAnchor()
            return
        }
        if airMaxTouches == 2 || countAtEnd == 2 {
            withMouse {
                $0.cancelScheduledClick()
                $0.rightClick()
            }
            return
        }
        // Pointing starts on touch-down. A quick release is still a click.
        // A longer hold is aiming, so the movement stays.
        guard duration < quickTapLimit else {
            cancelTapAnchor()
            return
        }
        // Schedule before the next touch can arrive, so a fast second tap can claim it.
        withMouse { $0.scheduleLeftClick() }
    }

    func stopFingerSteering() {
        fingerStillWork?.cancel()
        fingerStillWork = nil
        setFingerSteering(false)
    }

    /// Touch handling and the mouse handler both run on the main actor.
    /// Doing the call now keeps a click, restore, and the next tap in order.
    private func withMouse(_ body: @MainActor (TouchMouseController) -> Void) {
        guard let controller else { return }
        MainActor.assumeIsolated {
            body(controller)
        }
    }

    /// The finger has gone down on a gesture that can still be a click.
    private func armTapAnchor() {
        withMouse { $0.armTapAnchor() }
    }

    /// Sliding past the tap slop keeps the cursor where the finger moved it.
    /// A double tap keeps the first tap's point, so a little drift still clicks there.
    private func noteTapMoved() {
        if doubleHoldArmed || clickHolding {
            return
        }
        if !moved {
            cancelTapAnchor()
        }
        moved = true
    }

    private func cancelTapAnchor() {
        withMouse { $0.cancelTapAnchor() }
    }

    /// True when this touch-down is the second tap of a double tap.
    private func claimSecondTap() -> Bool {
        guard let controller else { return false }
        return MainActor.assumeIsolated {
            controller.consumePendingTap()
        }
    }

    private func scheduleClickHold() {
        clickHoldTimer?.invalidate()
        clickHoldTimer = Timer.scheduledTimer(withTimeInterval: clickHoldDelay, repeats: false) { [weak self] _ in
            self?.beginClickHold()
        }
    }

    /// Press the mouse button and keep it down until the finger lifts.
    private func beginClickHold() {
        guard doubleHoldArmed, !clickHolding, active.count == 1 else { return }
        clickHolding = true
        clickHoldTimer?.invalidate()
        clickHoldTimer = nil
        withMouse { $0.beginDrag() }
    }

    private func releaseClickHold() {
        clickHoldTimer?.invalidate()
        clickHoldTimer = nil
        let holding = clickHolding
        clickHolding = false
        doubleHoldArmed = false
        guard holding else { return }
        withMouse { $0.endDrag() }
    }

    private func beginFingerSteering() {
        setFingerSteering(true)
        fingerStillWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.setFingerSteering(false)
        }
        fingerStillWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func setFingerSteering(_ on: Bool) {
        guard fingerSteering != on else { return }
        fingerSteering = on
        onFingerSteering?(on)
    }

    private func engageAirClutch() {
        setAirClutch(true)
    }

    private func setAirClutch(_ on: Bool) {
        guard airClutchOn != on else { return }
        airClutchOn = on
        onAirClutch?(on)
    }
}
