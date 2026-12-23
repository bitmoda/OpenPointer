import SwiftUI
import UIKit

/// Full-row hold tracker. Hits only start inside `hitRect`, then the same view keeps the finger
/// even after the visuals warp into a slider.
struct SpeakHoldSurface: UIViewRepresentable {
    var hitRect: CGRect
    var onBegan: (_ window: CGPoint) -> Void
    var onMoved: (_ point: CGPoint, _ size: CGSize, _ window: CGPoint) -> Void
    var onEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onBegan: onBegan, onMoved: onMoved, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> SpeakHoldView {
        let view = SpeakHoldView()
        view.coordinator = context.coordinator
        view.hitRect = hitRect
        view.isUserInteractionEnabled = true
        view.backgroundColor = .clear
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ uiView: SpeakHoldView, context: Context) {
        context.coordinator.onBegan = onBegan
        context.coordinator.onMoved = onMoved
        context.coordinator.onEnded = onEnded
        uiView.coordinator = context.coordinator
        uiView.hitRect = hitRect
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SpeakHoldView, context: Context) -> CGSize {
        let width = proposal.width ?? proposal.height ?? 74
        let height = proposal.height ?? proposal.width ?? 74
        return CGSize(
            width: width.isFinite && width > 0 ? width : 74,
            height: height.isFinite && height > 0 ? height : 74
        )
    }

    final class Coordinator {
        var onBegan: (_ window: CGPoint) -> Void
        var onMoved: (_ point: CGPoint, _ size: CGSize, _ window: CGPoint) -> Void
        var onEnded: () -> Void
        var isDown = false

        init(
            onBegan: @escaping (_ window: CGPoint) -> Void,
            onMoved: @escaping (_ point: CGPoint, _ size: CGSize, _ window: CGPoint) -> Void,
            onEnded: @escaping () -> Void
        ) {
            self.onBegan = onBegan
            self.onMoved = onMoved
            self.onEnded = onEnded
        }

        func began(at point: CGPoint, size: CGSize, window: CGPoint) {
            guard !isDown else { return }
            isDown = true
            onBegan(window)
            onMoved(point, size, window)
        }

        func moved(to point: CGPoint, size: CGSize, window: CGPoint) {
            guard isDown else { return }
            onMoved(point, size, window)
        }

        func ended() {
            guard isDown else { return }
            isDown = false
            onEnded()
        }
    }
}

final class SpeakHoldView: UIView {
    var coordinator: SpeakHoldSurface.Coordinator?
    var hitRect: CGRect = .zero
    private var holdTouch: UITouch?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // The finger that started the hold keeps reporting here after it leaves.
        // Other fingers stay free for the touch pad and pointing.
        let target = hitRect.isEmpty ? bounds : hitRect.insetBy(dx: -6, dy: -6)
        return target.contains(point)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard holdTouch == nil, let touch = touches.first else { return }
        holdTouch = touch
        coordinator?.began(at: touch.location(in: self), size: bounds.size, window: windowPoint(for: touch))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let holdTouch, touches.contains(holdTouch) else { return }
        coordinator?.moved(to: holdTouch.location(in: self), size: bounds.size, window: windowPoint(for: holdTouch))
    }

    private func windowPoint(for touch: UITouch) -> CGPoint {
        if let window {
            return touch.location(in: window)
        }
        return touch.location(in: nil)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishHold(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishHold(touches)
    }

    private func finishHold(_ touches: Set<UITouch>) {
        guard let holdTouch, touches.contains(holdTouch) else { return }
        self.holdTouch = nil
        coordinator?.ended()
    }
}

/// Vertical drag tracker that reports both absolute Y and per-move delta.
struct ScrollDragSurface: UIViewRepresentable {
    var onBegan: () -> Void = {}
    var onMoved: (_ y: CGFloat, _ deltaY: CGFloat, _ height: CGFloat) -> Void
    var onEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onBegan: onBegan, onMoved: onMoved, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> ScrollDragView {
        let view = ScrollDragView()
        view.coordinator = context.coordinator
        view.isUserInteractionEnabled = true
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: ScrollDragView, context: Context) {
        context.coordinator.onBegan = onBegan
        context.coordinator.onMoved = onMoved
        context.coordinator.onEnded = onEnded
        uiView.coordinator = context.coordinator
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ScrollDragView, context: Context) -> CGSize {
        CGSize(width: proposal.width ?? 36, height: proposal.height ?? 200)
    }

    final class Coordinator {
        var onBegan: () -> Void
        var onMoved: (_ y: CGFloat, _ deltaY: CGFloat, _ height: CGFloat) -> Void
        var onEnded: () -> Void
        var lastY: CGFloat?

        init(
            onBegan: @escaping () -> Void,
            onMoved: @escaping (_ y: CGFloat, _ deltaY: CGFloat, _ height: CGFloat) -> Void,
            onEnded: @escaping () -> Void
        ) {
            self.onBegan = onBegan
            self.onMoved = onMoved
            self.onEnded = onEnded
        }
    }
}

final class ScrollDragView: UIView {
    var coordinator: ScrollDragSurface.Coordinator?
    private var displayLink: CADisplayLink?
    private var touchY: CGFloat = 0

    deinit {
        stopDisplayLink()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: self)
        touchY = point.y
        coordinator?.lastY = point.y
        coordinator?.onBegan()
        startDisplayLink()
        emit()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: self)
        touchY = point.y
        coordinator?.lastY = point.y
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch()
    }

    private func finishTouch() {
        stopDisplayLink()
        coordinator?.lastY = nil
        coordinator?.onEnded()
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick() {
        emit()
    }

    private func emit() {
        coordinator?.onMoved(touchY, 0, bounds.height)
    }
}
