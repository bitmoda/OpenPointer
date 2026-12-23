import Foundation
import UIKit

@MainActor
final class TouchMouseController: ObservableObject {
    var onThreeFingerTap: (() -> Void)?

    private let connection: ConnectionManager
    private var dragging = false
    private var pendingTap: DispatchWorkItem?
    /// A finger is down on a gesture that may still be a tap. The computer remembers the cursor.
    private var tapArmed = false
    private var pendingX: CGFloat = 0
    private var pendingY: CGFloat = 0
    private var smoothedSpeed: CGFloat = 0
    private var drainLink: CADisplayLink?

    init(connection: ConnectionManager) {
        self.connection = connection
    }

    /// Finger fine-tune while holding to point. Gain follows a smoothed speed, and the
    /// travel is paid out over the next frames so a noisy touch sample cannot jump the cursor.
    func steer(dx: CGFloat, dy: CGFloat) {
        guard dx != 0 || dy != 0 else { return }
        enqueue(dx: dx, dy: dy, steered: true)
    }

    /// Remember the cursor as the finger lands, before the tap can move it.
    func armTapAnchor() {
        guard !tapArmed else { return }
        tapArmed = true
        connection.sendTapAnchor()
    }

    /// The gesture is a drag or a scroll, so the movement stands.
    func cancelTapAnchor() {
        guard tapArmed else { return }
        tapArmed = false
        connection.sendTapCancel()
    }

    /// A second tap inside the double-tap window becomes a double click. The timer
    /// lives here so a pad view rebuild cannot cancel a click that already started.
    func scheduleLeftClick() {
        if pendingTap != nil {
            pendingTap?.cancel()
            pendingTap = nil
            doubleClick()
            return
        }
        prepareClick()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingTap = nil
            self?.connection.sendMouseClick(button: .left)
        }
        pendingTap = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    func cancelScheduledClick() {
        pendingTap?.cancel()
        pendingTap = nil
    }

    /// Drop motion that has not been sent yet, including a click still waiting to fire.
    func cancelPendingInput() {
        cancelScheduledClick()
        discardPending()
        cancelTapAnchor()
    }

    /// The second tap of a double tap. The scheduled single click is dropped so the
    /// pad can either double-click on a quick release or hold the button down.
    func consumePendingTap() -> Bool {
        guard pendingTap != nil else { return false }
        pendingTap?.cancel()
        pendingTap = nil
        return true
    }

    func rightClick() {
        prepareClick()
        connection.sendMouseClick(button: .right)
    }

    func doubleClick() {
        prepareClick()
        connection.sendMouseClick(button: .left, count: 2)
    }

    func beginDrag() {
        guard !dragging else { return }
        prepareClick()
        dragging = true
        Haptics.tick()
        connection.sendMouseDown(button: .left)
    }

    func endDrag() {
        guard dragging else { return }
        dragging = false
        connection.sendMouseUp(button: .left)
    }

    func scroll(dx: CGFloat, dy: CGFloat) {
        connection.sendScroll(dx: Double(dx), dy: Double(dy))
    }

    func threeFingerTap() {
        prepareClick()
        Haptics.tick()
        onThreeFingerTap?()
    }

    /// A tap puts the cursor back where the finger went down. Anything else keeps the movement.
    private func prepareClick() {
        if tapArmed {
            tapArmed = false
            discardPending()
            connection.sendTapRestore()
        } else {
            flushPending()
        }
    }

    private func enqueue(dx: CGFloat, dy: CGFloat, steered: Bool) {
        var gain: CGFloat = 1
        if steered {
            let speed = hypot(dx, dy)
            smoothedSpeed = smoothedSpeed * 0.62 + speed * 0.38
            gain = 1.65 + min(smoothedSpeed * 0.035, 0.85)
        }
        pendingX += dx * gain
        pendingY += dy * gain
        startDrain()
    }

    private func startDrain() {
        guard drainLink == nil else { return }
        let link = CADisplayLink(target: DrainTarget { [weak self] in
            self?.drain()
        }, selector: #selector(DrainTarget.tick))
        link.add(to: .main, forMode: .common)
        drainLink = link
    }

    private func drain() {
        let distance = hypot(pendingX, pendingY)
        guard distance > 0 else {
            stopDrain()
            return
        }
        let step = min(1, max(0.28, 0.22 + distance * 0.015))
        var outX = pendingX * step
        var outY = pendingY * step
        pendingX -= outX
        pendingY -= outY
        if hypot(pendingX, pendingY) < 0.12 {
            outX += pendingX
            outY += pendingY
            pendingX = 0
            pendingY = 0
            smoothedSpeed *= 0.5
            stopDrain()
        }
        connection.sendMouseMove(dx: Double(outX), dy: Double(outY))
    }

    private func discardPending() {
        pendingX = 0
        pendingY = 0
        smoothedSpeed = 0
        stopDrain()
    }

    private func flushPending() {
        let dx = pendingX
        let dy = pendingY
        pendingX = 0
        pendingY = 0
        smoothedSpeed = 0
        stopDrain()
        guard dx != 0 || dy != 0 else { return }
        connection.sendMouseMove(dx: Double(dx), dy: Double(dy))
    }

    private func stopDrain() {
        drainLink?.invalidate()
        drainLink = nil
    }
}

/// CADisplayLink needs an NSObject target. The mouse handler stays the owner of the motion.
private final class DrainTarget: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func tick() {
        handler()
    }
}
