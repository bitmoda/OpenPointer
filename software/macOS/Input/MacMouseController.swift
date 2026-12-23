import CoreGraphics
import Foundation

final class MacMouseController {
    private let gate = NSLock()
    private var remainderX = 0.0
    private var remainderY = 0.0
    private var pressed: [MouseButtonName: Bool] = [:]
    /// Reconnecting the hardware mouse on every warp makes the cursor hitch.
    private var pointerOwnsCursor = false
    private var releaseCursorWork: DispatchWorkItem?
    private var cachedDisplays: (rects: [CGRect], at: TimeInterval)?
    private var pendingDX = 0.0
    private var pendingDY = 0.0
    private var drainScheduled = false
    /// Bumped when a tap restore drops queued movement, so an in-flight drain cannot reapply it.
    private var moveEpoch = 0
    /// Cursor where the current tap began. Kept through the restore so a second tap
    /// still clicks at that first point. Cleared when the click, drag, or cancel finishes.
    private var tapOrigin: CGPoint?
    private let pointerEvents: CGEventSource? = {
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        return source
    }()

    /// Phone deltas arrive in bursts. Apply them together on the main queue so the cursor does not hitch.
    func enqueueMove(dx: Double, dy: Double) {
        gate.lock()
        pendingDX += dx
        pendingDY += dy
        let epoch = moveEpoch
        let start = !drainScheduled
        drainScheduled = true
        gate.unlock()
        guard start else { return }
        DispatchQueue.main.async { [weak self] in
            self?.drainPending(epoch: epoch)
        }
    }

    func flushMoves() {
        drainPending(epoch: nil)
    }

    /// Remember the cursor before a tap can nudge it. Movement already queued is applied first.
    func noteTapAnchor() {
        gate.lock()
        let dx = pendingDX
        let dy = pendingDY
        pendingDX = 0
        pendingDY = 0
        drainScheduled = false
        moveEpoch += 1
        if dx != 0 || dy != 0 {
            applyLocked(dx: dx, dy: dy)
        }
        if tapOrigin == nil {
            tapOrigin = quartzCursor()
        }
        gate.unlock()
    }

    /// Put the cursor back where the tap began and drop movement that has not been drawn yet.
    /// The remembered point stays until the click or drag that follows.
    func restoreTapAnchor() {
        gate.lock()
        moveEpoch += 1
        pendingDX = 0
        pendingDY = 0
        drainScheduled = false
        remainderX = 0
        remainderY = 0
        let origin = tapOrigin
        if let origin {
            let current = quartzCursor()
            if hypot(current.x - origin.x, current.y - origin.y) >= 0.5 {
                warp(origin)
                postMouse(type: .mouseMoved, button: .left, location: origin, clickState: 0)
            }
        }
        gate.unlock()
    }

    func cancelTapAnchor() {
        gate.lock()
        tapOrigin = nil
        gate.unlock()
    }

    /// Caller holds `gate`.
    private func applyLocked(dx: Double, dy: Double) {
        remainderX += dx
        remainderY += dy
        let ix = Int(remainderX.rounded(.towardZero))
        let iy = Int(remainderY.rounded(.towardZero))
        remainderX -= Double(ix)
        remainderY -= Double(iy)
        guard ix != 0 || iy != 0 else { return }

        let location = quartzCursor()
        guard let placed = Self.cursorAfterMove(from: location, dx: ix, dy: iy, screens: displayRects()) else {
            return
        }
        // Keep the hardware mouse disconnected while the phone is moving the cursor.
        // warp() reattaches it, and a physical mouse can then drag the cursor away.
        showCursor(placed)
    }

    private func drainPending(epoch: Int?) {
        gate.lock()
        if let epoch, epoch != moveEpoch {
            drainScheduled = false
            gate.unlock()
            return
        }
        let dx = pendingDX
        let dy = pendingDY
        pendingDX = 0
        pendingDY = 0
        drainScheduled = false
        if dx != 0 || dy != 0 {
            applyLocked(dx: dx, dy: dy)
        }
        gate.unlock()
    }

    /// Next cursor point for a relative move. The point stays on a display, and a move
    /// that lands on another display is kept so the cursor can cross between screens.
    private static func cursorAfterMove(from actual: CGPoint, dx: Int, dy: Int, screens: [CGRect]) -> CGPoint? {
        guard !screens.isEmpty else {
            return CGPoint(x: actual.x + CGFloat(dx), y: actual.y + CGFloat(dy))
        }
        let origin = placedOnScreen(actual, screens: screens)
            ?? nearestOnScreen(actual, screens: screens)
            ?? actual
        let target = CGPoint(x: origin.x + CGFloat(dx), y: origin.y + CGFloat(dy))
        let placed = placedOnScreen(target, screens: screens)
            ?? placedOnScreen(exitPoint(from: origin, toward: target, screens: screens), screens: screens)
            ?? origin
        guard hypot(actual.x - placed.x, actual.y - placed.y) >= 0.5 else { return nil }
        return placed
    }

    func click(button: MouseButtonName, count: Int) {
        gate.lock()
        defer { gate.unlock() }
        tapOrigin = nil
        let times = max(1, count)
        for index in 1...times {
            post(button: button, down: true, clickState: index)
            usleep(20_000)
            post(button: button, down: false, clickState: index)
            if index < times { usleep(40_000) }
        }
    }

    func down(button: MouseButtonName) {
        gate.lock()
        defer { gate.unlock() }
        tapOrigin = nil
        post(button: button, down: true, clickState: 1)
        pressed[button] = true
    }

    func up(button: MouseButtonName) {
        gate.lock()
        defer { gate.unlock() }
        post(button: button, down: false, clickState: 1)
        pressed[button] = false
    }

    /// Release every button the phone left down. A dropped session must not keep dragging.
    func releaseButtons() {
        gate.lock()
        defer { gate.unlock() }
        for button in [MouseButtonName.left, .right, .middle] where pressed[button] == true {
            post(button: button, down: false, clickState: 1)
            pressed[button] = false
        }
    }

    /// Clicks `point`, then returns the cursor to where it was.
    /// The pointer lock is held across the whole borrow so another pointer sample cannot land in the middle.
    func click(at point: CGPoint) {
        gate.lock()
        defer { gate.unlock() }
        guard pressed[.left] != true else { return }
        tapOrigin = nil
        let previous = quartzCursor()
        warp(point)
        let source = CGEventSource(stateID: .hidSystemState)
        guard
            let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
            let moved = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left),
            let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        else {
            warp(previous)
            return
        }
        moved.post(tap: .cghidEventTap)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        warp(previous)
    }

    /// Scrolls whatever is under the cursor. The pointer stays where it is.
    func scrollAtCursor(dx: Double, dy: Double) {
        guard dx != 0 || dy != 0 else { return }
        gate.lock()
        let point = quartzCursor()
        gate.unlock()
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(dy.rounded()),
            wheel2: Int32(dx.rounded()),
            wheel3: 0
        ) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.location = point
        event.post(tap: .cghidEventTap)
    }

    private func showCursor(_ point: CGPoint) {
        if !pointerOwnsCursor {
            CGAssociateMouseAndMouseCursorPosition(boolean_t(0))
            pointerOwnsCursor = true
        }
        CGWarpMouseCursorPosition(point)
        let dragging = pressed[.left] == true
        let type: CGEventType = dragging ? .leftMouseDragged : .mouseMoved
        postMouse(type: type, button: .left, location: point, clickState: 0)
        scheduleCursorRelease()
    }

    /// Gives the hardware mouse back once the wand has stopped moving.
    private func scheduleCursorRelease() {
        releaseCursorWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.gate.lock()
            defer { self.gate.unlock() }
            guard self.pointerOwnsCursor else { return }
            self.pointerOwnsCursor = false
            CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        }
        releaseCursorWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func displayRects() -> [CGRect] {
        let now = ProcessInfo.processInfo.systemUptime
        if let cachedDisplays, now - cachedDisplays.at < 0.5 {
            return cachedDisplays.rects
        }
        let rects = Self.fetchDisplayRects()
        cachedDisplays = (rects, now)
        return rects
    }

    private static func fetchDisplayRects() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return (0..<Int(count)).map { CGDisplayBounds(ids[$0]) }
    }

    /// A point on a display, or within a couple of pixels of one so adjacent screens stay connected.
    private static func placedOnScreen(_ point: CGPoint, screens: [CGRect]) -> CGPoint? {
        if let screen = screens.first(where: { contains($0, point) }) {
            return clamped(point, to: screen)
        }
        guard let screen = screens.first(where: { contains($0.insetBy(dx: -2, dy: -2), point) }) else {
            return nil
        }
        return clamped(point, to: screen)
    }

    private static func nearestOnScreen(_ point: CGPoint, screens: [CGRect]) -> CGPoint? {
        var best: CGPoint?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for screen in screens {
            let near = clamped(point, to: screen)
            let distance = hypot(point.x - near.x, point.y - near.y)
            if distance < bestDistance {
                bestDistance = distance
                best = near
            }
        }
        return best
    }

    private static func clamped(_ point: CGPoint, to screen: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, screen.minX), max(screen.minX, screen.maxX - 1)),
            y: min(max(point.y, screen.minY), max(screen.minY, screen.maxY - 1))
        )
    }

    private static func contains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x < rect.maxX && point.y >= rect.minY && point.y < rect.maxY
    }

    /// The last point that is still on a display, walking from `start` toward `end`.
    private static func exitPoint(from start: CGPoint, toward end: CGPoint, screens: [CGRect]) -> CGPoint {
        let distance = hypot(end.x - start.x, end.y - start.y)
        if distance < 1 { return start }
        let steps = min(Int(distance.rounded(.up)), 4_000)
        var last = start
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            if placedOnScreen(point, screens: screens) != nil {
                last = point
            } else {
                break
            }
        }
        return last
    }

    private func warp(_ point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        pointerOwnsCursor = false
        releaseCursorWork?.cancel()
    }

    private func post(button: MouseButtonName, down: Bool, clickState: Int) {
        // Phone pointing holds the hardware mouse disconnected. Hand the cursor
        // back at the pointer's position so the click lands under the pointer.
        handCursorBackForClick()
        let location = quartzCursor()
        let mapping: (CGEventType, CGMouseButton) = {
            switch button {
            case .left:
                return (down ? .leftMouseDown : .leftMouseUp, .left)
            case .right:
                return (down ? .rightMouseDown : .rightMouseUp, .right)
            case .middle:
                return (down ? .otherMouseDown : .otherMouseUp, .center)
            }
        }()
        postMouse(type: mapping.0, button: mapping.1, location: location, clickState: clickState)
    }

    /// Caller holds `gate`. Puts the cursor back under the hardware mouse at the
    /// point the phone left it, so the following click hits what is under the pointer.
    private func handCursorBackForClick() {
        guard pointerOwnsCursor else { return }
        let location = quartzCursor()
        pointerOwnsCursor = false
        releaseCursorWork?.cancel()
        releaseCursorWork = nil
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        CGWarpMouseCursorPosition(location)
    }

    private func postMouse(type: CGEventType, button: CGMouseButton, location: CGPoint, clickState: Int) {
        let source = pointerEvents ?? {
            let created = CGEventSource(stateID: .combinedSessionState)
            created?.localEventsSuppressionInterval = 0
            return created
        }()
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location, mouseButton: button) else {
            return
        }
        if clickState > 0 {
            event.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
        }
        event.post(tap: .cghidEventTap)
    }

    /// Quartz cursor, safe to read off the main thread. CGEvent locations are already in this space.
    private func quartzCursor() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }
}
