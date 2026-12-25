import SwiftUI
import UIKit

struct SpeakIdleSideKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct SpeakCluster: View {
    @ObservedObject var voice: VoiceController
    @Binding var isSelecting: Bool
    @Binding var mode: TextInsertMode
    @Binding var hasChosenMode: Bool
    var axis: Axis = .horizontal
    var showsSend: Bool = false
    /// Help mode keeps Enter in the bar and adds Send above it.
    var showsHelpGuide: Bool = false
    var onZoom: (Bool, Double) -> Void = { _, _ in }
    var onSend: () -> Void = {}
    var onEnter: () -> Void = {}
    var onSpeakHold: (Bool) -> Void = { _ in }
    var onFollow: (SpeakFollowUpdate) -> Void = { _ in }
    var zoomMeterSide: ZoomMeterSide = .above
    /// Landscape puts the mic on the outer side of Insert and Replace.
    var micOnLeading: Bool = false
    var appSwitcherEnabled: Bool = true
    var onToggleAppSwitcher: () -> Void = {}

    @State private var held: BarButton?
    /// Enter stays blue after a tap, then this fades the key back to the resting fill.
    @State private var enterHighlight: Double = 0
    /// Chosen when the finger lands, so one press cannot both send and press Enter.
    @State private var actionPressSends = false
    @State private var actionArmed = false
    /// Bumped when a new hold starts, so a late return cannot fill the slot early.
    @State private var speakReturnID = 0
    @State private var zoomTravel: CGFloat = 0
    @State private var zoomBeganAt: Date?
    @State private var zoomLastWindowY: CGFloat?
    @State private var zoomLastLocalY: CGFloat?
    @State private var zooming = false
    @State private var zoomAmount = 0.0
    @State private var zoomLevel = 0.0
    @State private var zoomSent = false
    @State private var slotWindowFrames: [BarButton: CGRect] = [:]

    var body: some View {
        let buttons = barButtons
        Group {
            if axis == .vertical {
                VStack(spacing: 6) {
                    ForEach(buttons) { button in
                        if button == .action, showsHelpGuide {
                            helpSendSlot
                        }
                        holdButton(button)
                    }
                    appSwitcherButton
                }
            } else {
                HStack(spacing: 6) {
                    ForEach(buttons) { button in
                        if button == .action, showsHelpGuide {
                            helpSendSlot
                        }
                        holdButton(button)
                    }
                    appSwitcherButton
                }
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.32), value: showsHelpGuide)
    }

    /// The bar shows Enter during help. Send is the extra button above it.
    private var actionShowsSend: Bool {
        showsSend && !showsHelpGuide
    }

    private var helpSendSlot: some View {
        GeometryReader { geo in
            let fitted = max(1, min(geo.size.width, geo.size.height))
            let side = SpeakMetrics.controlSide(fitted: fitted, portrait: axis == .horizontal)
            helpSendButton(side: side)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func helpSendButton(side: CGFloat) -> some View {
        Button {
            Haptics.tick()
            onSend()
        } label: {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.92))
                Circle()
                    .stroke(Theme.accent, lineWidth: 1.4)
                Image(systemName: "arrow.up")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.black)
            }
            .frame(width: side, height: side)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Send")
    }

    private var barButtons: [BarButton] {
        [.insert, .replace, .zoom, .action]
    }

    private var appSwitcherButton: some View {
        Button {
            Haptics.tap()
            onToggleAppSwitcher()
        } label: {
            GeometryReader { geo in
                let fitted = max(1, min(geo.size.width, geo.size.height))
                let side = SpeakMetrics.controlSide(fitted: fitted, portrait: axis == .horizontal)
                ZStack {
                    Circle()
                        .fill(Theme.surfaceRaised)
                    Circle()
                        .stroke(Theme.hairline, lineWidth: 0.8)
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }
                .frame(width: side, height: side)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(appSwitcherEnabled ? 1 : 0.5)
        .allowsHitTesting(appSwitcherEnabled)
        .accessibilityLabel("Recent Apps")
        .accessibilityHint(appSwitcherEnabled ? "" : "Connect a computer to open recent apps")
    }

    private func holdButton(_ button: BarButton) -> some View {
        let active = held == button
        let sendReady = button == .action && actionShowsSend
        let speaking = active && (button == .insert || button == .replace)
        return GeometryReader { geo in
            let slot = geo.size
            let fitted = max(1, min(slot.width, slot.height))
            let idleSide = SpeakMetrics.controlSide(fitted: fitted, portrait: axis == .horizontal)
            ZStack {
                if !speaking {
                    buttonLabel(button, active: active || sendReady)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                }
                SpeakHoldSurface(
                    hitRect: .zero,
                    onBegan: { window in began(button, window: window, idleSide: idleSide) },
                    onMoved: { point, _, window in moved(button, point: point, window: window) },
                    onEnded: { ended(button) }
                )
            }
            .frame(width: idleSide, height: idleSide)
            .background {
                if !speaking {
                    Circle()
                        .fill(buttonFill(button, active: active, sendReady: false))
                    if button == .action {
                        Circle()
                            .fill(Theme.accent.opacity(0.92))
                            .opacity(actionShowsSend ? 1 : enterHighlight)
                    }
                }
            }
            .overlay {
                if !speaking {
                    if button == .action {
                        Circle()
                            .stroke(Theme.hairline, lineWidth: 0.8)
                            .opacity(actionShowsSend ? 0 : 1)
                        Circle()
                            .stroke(Theme.accent, lineWidth: 1.4)
                            .opacity(actionShowsSend ? 1 : enterHighlight)
                    } else {
                        Circle()
                            .stroke(active ? tint(for: button) : Theme.hairline, lineWidth: active ? 1.4 : 0.8)
                    }
                }
            }
            .overlay {
                if button == .zoom, zooming {
                    zoomMeter
                }
            }
            .animation(.easeInOut(duration: 0.16), value: actionShowsSend)
            .position(x: slot.width / 2, y: slot.height / 2)
            if button == .insert || button == .replace {
                let mic: CGFloat = 13
                let gap: CGFloat = 10
                // Same size and gap in both orientations. Portrait sits below the circle.
                // Landscape sits on the outer side: right when the bar is on the right, left when the bar is on the left.
                // The held button keeps its mic, in red, while the circle follows the finger.
                let micX: CGFloat = {
                    if axis == .horizontal { return slot.width / 2 }
                    let offset = idleSide / 2 + gap + mic / 2
                    return micOnLeading ? slot.width / 2 - offset : slot.width / 2 + offset
                }()
                let micY = axis == .horizontal
                    ? slot.height / 2 + idleSide / 2 + gap + mic / 2
                    : slot.height / 2
                Image(systemName: "mic.fill")
                    .font(.system(size: mic, weight: .semibold))
                    .foregroundStyle(speaking ? Theme.mic : Theme.secondary)
                    .position(x: micX, y: micY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if button == .action {
                Color.clear
                    .frame(width: 0, height: 0)
                    .preference(key: SpeakIdleSideKey.self, value: idleSide)
            }
        }
        .background {
            SlotWindowFrameReader { frame in
                if slotWindowFrames[button] != frame {
                    slotWindowFrames[button] = frame
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .zIndex(held == button || (button == .action && actionShowsSend) ? 3 : 0)
        .accessibilityLabel(title(for: button))
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(button == .zoom && zooming ? "\(Int((zoomLevel * 100).rounded())) percent" : "")
    }

    private var zoomMeter: some View {
        ZoomLevelMeter(amount: zoomLevel)
            .frame(width: 4, height: 96)
            .offset(zoomMeterOffset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
    }

    private var zoomMeterOffset: CGSize {
        let side = SpeakMetrics.portraitIdle
        switch zoomMeterSide {
        case .above:
            return CGSize(width: 0, height: -(side / 2 + 56))
        case .leading:
            return CGSize(width: -(side / 2 + 12), height: 0)
        case .trailing:
            return CGSize(width: side / 2 + 12, height: 0)
        }
    }

    @ViewBuilder
    private func buttonLabel(_ button: BarButton, active: Bool) -> some View {
        if button == .action {
            let glyph = actionGlyphColor(active: active)
            ZStack {
                Image(systemName: "return")
                    .foregroundStyle(glyph)
                    .opacity(actionShowsSend ? 0 : 1)
                Image(systemName: "arrow.up")
                    .foregroundStyle(glyph)
                    .opacity(actionShowsSend ? 1 : 0)
            }
            .font(.system(size: 18, weight: .semibold))
        } else {
            SpeakGlyph(
                symbol: symbol(for: button),
                struck: button == .replace,
                size: 18,
                color: iconColor(button, highlighted: active)
            )
        }
    }

    /// Resting Enter uses the inverse of the field. Blue keys use a black glyph.
    /// Insert and Replace stay light on the red hold fill.
    private func actionGlyphColor(active: Bool) -> Color {
        if actionShowsSend || active || enterHighlight > 0.45 { return .black }
        return Theme.background
    }

    private func iconColor(_ button: BarButton, highlighted: Bool) -> Color {
        if button == .action { return actionGlyphColor(active: highlighted) }
        if highlighted {
            return button == .zoom ? .black : .white
        }
        return Theme.text
    }

    private func began(_ button: BarButton, window: CGPoint, idleSide: CGFloat) {
        guard held == nil else { return }
        held = button
        isSelecting = true
        zoomTravel = 0
        zoomBeganAt = nil
        zoomLastWindowY = nil
        zoomLastLocalY = nil
        zooming = false
        zoomAmount = 0
        zoomLevel = 0
        zoomSent = false
        Haptics.prepare()
        switch button {
        case .insert, .replace:
            speakReturnID += 1
            mode = button == .replace ? .replace : .type
            hasChosenMode = true
            onSpeakHold(true)
            Haptics.tap()
            voice.beginHold(append: button == .insert)
            onFollow(.began(followState(for: button, finger: window, idleSide: idleSide)))
        case .zoom:
            zooming = true
            zoomLevel = 0
            zoomBeganAt = Date()
            zoomLastWindowY = window.y
            Haptics.ready()
            publishZoom(up: 48)
        case .action:
            actionPressSends = actionShowsSend
            actionArmed = true
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap) {
                enterHighlight = 1
            }
            Haptics.tick()
        }
    }

    private func moved(_ button: BarButton, point: CGPoint, window: CGPoint) {
        guard held == button else { return }
        if button == .insert || button == .replace {
            onFollow(.moved(window))
            return
        }
        guard button == .zoom, zoomBeganAt != nil else { return }
        let previousWindow = zoomLastWindowY ?? window.y
        let previousLocal = zoomLastLocalY ?? point.y
        let windowDelta = window.y - previousWindow
        let localDelta = point.y - previousLocal
        zoomLastWindowY = window.y
        zoomLastLocalY = point.y
        // Distance is only the samples both coordinate spaces agree on. A jump while the
        // lens opens used to move the window point and get measured as a long slide.
        let settling = Date().timeIntervalSince(zoomBeganAt ?? .distantFuture) < 0.16
        let disagreed = abs(windowDelta - localDelta) > 8
        if settling || disagreed {
            return
        }
        let step = abs(windowDelta) < abs(localDelta) ? windowDelta : localDelta
        let limited = min(28, max(-28, step))
        zoomTravel += -limited
        publishZoom(up: 48 + max(0, zoomTravel - Self.zoomDeadZone))
    }

    private func ended(_ button: BarButton) {
        guard held == button else { return }
        let wasZooming = zooming
        zoomTravel = 0
        zoomBeganAt = nil
        zoomLastWindowY = nil
        zoomLastLocalY = nil
        zooming = false
        zoomAmount = 0
        zoomLevel = 0
        zoomSent = false
        if wasZooming {
            held = nil
            isSelecting = false
            onZoom(false, 0)
            return
        }
        switch button {
        case .insert:
            onSpeakHold(false)
            voice.endHold(mode: .type)
            releaseSpeakButton()
        case .replace:
            onSpeakHold(false)
            voice.endHold(mode: .replace)
            releaseSpeakButton()
        case .zoom:
            held = nil
            isSelecting = false
        case .action:
            held = nil
            isSelecting = false
            guard actionArmed else { return }
            actionArmed = false
            if actionPressSends {
                enterHighlight = 0
                onSend()
            } else {
                withAnimation(.easeOut(duration: 0.28)) {
                    enterHighlight = 0
                }
                onEnter()
            }
        }
    }

    /// Keep the slot empty until the floating circle has actually settled back on the bar.
    private func releaseSpeakButton() {
        speakReturnID += 1
        let token = speakReturnID
        onFollow(.ended {
            guard speakReturnID == token else { return }
            held = nil
            isSelecting = false
        })
    }

    private func followState(for button: BarButton, finger: CGPoint, idleSide: CGFloat) -> SpeakFollow {
        let slot = slotWindowFrames[button]
        let slotCenter = slot.map { CGPoint(x: $0.midX, y: $0.midY) } ?? finger
        return SpeakFollow(
            symbol: symbol(for: button),
            struck: button == .replace,
            fingerWindow: finger,
            slotCenterWindow: slotCenter,
            idleSide: idleSide
        )
    }

    /// Upward travel before zoom starts increasing.
    private static let zoomDeadZone: CGFloat = 36
    /// Upward travel, after the dead zone, that reaches full zoom.
    private static let zoomSpan: CGFloat = 90

    /// Further up the hold zooms in. Sliding back down lowers it. The button itself stays put.
    private func publishZoom(up: CGFloat) {
        let amount = Double(((up - 48) / Self.zoomSpan).clamped(to: 0...1))
        zoomLevel = amount
        guard !zoomSent || abs(amount - zoomAmount) >= 0.01 else { return }
        zoomSent = true
        zoomAmount = amount
        onZoom(true, amount)
    }

    private func title(for button: BarButton) -> String {
        switch button {
        case .insert: return "Insert"
        case .replace: return "Replace"
        case .zoom: return "Zoom"
        case .action: return actionShowsSend ? "Send" : "Enter"
        }
    }

    private func symbol(for button: BarButton) -> String {
        switch button {
        case .insert, .replace: return "textformat"
        case .zoom: return "plus.magnifyingglass"
        case .action: return actionShowsSend ? "arrow.up" : "return"
        }
    }

    private func tint(for button: BarButton) -> Color {
        switch button {
        case .insert, .replace: return Theme.mic
        case .zoom: return Theme.accent
        case .action: return Theme.accent
        }
    }

    private func buttonFill(_ button: BarButton, active: Bool, sendReady: Bool) -> Color {
        if sendReady && !active { return Theme.accent }
        if active { return tint(for: button).opacity(0.92) }
        if button == .action { return Theme.text }
        return Theme.surfaceRaised
    }
}

/// Thin track beside the zoom button. The fill rises as the finger slides up.
private struct ZoomLevelMeter: View {
    var amount: Double

    var body: some View {
        GeometryReader { geo in
            let fill = geo.size.height * CGFloat(min(max(amount, 0), 1))
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(Theme.meterTrack)
                if fill > 0.5 {
                    Capsule()
                        .fill(Theme.accent)
                        .frame(height: max(4, fill))
                }
            }
        }
        .overlay {
            Capsule()
                .stroke(Theme.hairline, lineWidth: 0.8)
        }
    }
}

enum ZoomMeterSide {
    case above
    case leading
    case trailing
}

struct SpeakFollow: Equatable {
    var symbol: String
    var struck: Bool
    var fingerWindow: CGPoint
    var slotCenterWindow: CGPoint
    var idleSide: CGFloat
}

enum SpeakFollowUpdate {
    case began(SpeakFollow)
    case moved(CGPoint)
    case ended(() -> Void)
}

/// Circle that grows out of Insert or Replace and stays centered on the finger.
struct SpeakFollowCircle: View {
    var follow: SpeakFollow
    var lift: CGFloat
    var canvasWindowFrame: CGRect

    var body: some View {
        let slot = canvasPoint(follow.slotCenterWindow)
        let finger = canvasPoint(follow.fingerWindow)
        let progress = min(max(lift, 0), 1)
        let liftedSide = SpeakMetrics.heldSide
        let side = follow.idleSide + (liftedSide - follow.idleSide) * progress
        let scale = side / liftedSide
        let center = CGPoint(
            x: slot.x + (finger.x - slot.x) * progress,
            y: slot.y + (finger.y - slot.y) * progress
        )
        ZStack {
            Circle()
                .fill(Theme.mic.opacity(0.92))
            Circle()
                .stroke(Theme.mic, lineWidth: 1.4 / scale)
            SpeakGlyph(
                symbol: follow.symbol,
                struck: follow.struck,
                size: SpeakMetrics.heldIcon,
                color: .white
            )
        }
        .frame(width: liftedSide, height: liftedSide)
        // One scale around the center, so the glyph stays in the circle while it grows,
        // follows the finger, and springs back.
        .scaleEffect(max(scale, 0.01), anchor: .center)
        .position(center)
        .allowsHitTesting(false)
    }

    private func canvasPoint(_ window: CGPoint) -> CGPoint {
        CGPoint(x: window.x - canvasWindowFrame.minX, y: window.y - canvasWindowFrame.minY)
    }
}

/// Insert’s text icon. Replace uses the same icon with a line through it.
private struct SpeakGlyph: View {
    var symbol: String
    var struck: Bool
    var size: CGFloat
    var color: Color

    /// Wider than the text, with a little room left inside the button.
    private static let strikeScale: CGFloat = 1.42

    var body: some View {
        ZStack {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(color)
            if struck {
                Capsule()
                    .fill(color)
                    .frame(width: size * Self.strikeScale, height: max(1.6, size * 0.1))
            }
        }
    }
}

enum SpeakMetrics {
    /// Shared hold size. Portrait and landscape circles use the same fitted width,
    /// and a hold in either orientation still grows to three times this width.
    static var portraitIdle: CGFloat { RailLayout.cell - 8 }
    static let heldScale: CGFloat = 3
    static var heldSide: CGFloat { portraitIdle * heldScale }
    static var heldIcon: CGFloat { 18 * heldScale }

    static func controlSide(fitted: CGFloat, portrait: Bool) -> CGFloat {
        _ = portrait
        return max(1, fitted)
    }
}

private enum BarButton: String, Identifiable {
    case insert
    case replace
    case zoom
    case action

    var id: String { rawValue }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

/// Reports the slot's UIKit window frame so a held circle can stay under the finger after rotation.
private struct SlotWindowFrameReader: UIViewRepresentable {
    var onFrame: (CGRect) -> Void

    func makeUIView(context: Context) -> FrameView {
        let view = FrameView()
        view.onFrame = onFrame
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: FrameView, context: Context) {
        uiView.onFrame = onFrame
        uiView.report()
    }

    final class FrameView: UIView {
        var onFrame: ((CGRect) -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        func report() {
            guard let window, bounds.width > 1, bounds.height > 1 else { return }
            let frame = convert(bounds, to: window)
            DispatchQueue.main.async { [weak self] in
                self?.onFrame?(frame)
            }
        }
    }
}

/// Interpolates the preview type size so new words shrink it instead of snapping.
private struct PreviewFont: ViewModifier, Animatable {
    var size: CGFloat

    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .semibold, design: .rounded))
    }
}

private struct PreviewTextWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct PreviewEditorHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct SpeechPadOverlay: View {
    @Binding var transcript: String
    var isListening: Bool
    var mode: TextInsertMode
    var showsMode: Bool
    var isEditable: Bool = false
    var maxHeight: CGFloat = 280
    /// The control-bar keyboard takes the keyboard. The preview editor lets go while that is on.
    var yieldFocus: Bool = false
    var onSubmit: () -> Void = {}

    @MainActor
    static func dismissActiveEditor() { PreviewTextEditor.dismissActiveEditor() }

    var body: some View {
        VStack(spacing: 12) {
            if showsMode {
                Text(mode == .replace ? "Replace" : "Insert")
                    .font(ThemeFont.body(13))
                    .foregroundStyle(Theme.secondary)
            }
            // The block grows as you speak. Type shrinks so the whole transcript stays visible.
            Group {
                if isEditable {
                    editablePreview
                } else {
                    readOnlyText
                        .padding(.bottom, 6)
                }
            }
            .frame(maxWidth: .infinity)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: PreviewTextWidthKey.self, value: proxy.size.width)
                }
            }
            .onPreferenceChange(PreviewTextWidthKey.self) { width in
                if width > 1, abs(width - textWidth) > 0.5 {
                    textWidth = width
                }
            }
            .onAppear { shownFontSize = fittedFontSize }
            .onChange(of: fittedFontSize) { _, size in
                // An empty preview is leaving. Do not ease the type while the label and Clear go away.
                if transcript.isEmpty {
                    shownFontSize = size
                    return
                }
                withAnimation(.easeInOut(duration: 0.38)) {
                    shownFontSize = size
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(isEditable)
    }

    @State private var editorTextHeight: CGFloat = 36
    @State private var textWidth: CGFloat = 280
    /// Displayed size eases toward the fitted size so new words shrink the type gradually.
    @State private var shownFontSize: CGFloat = 24

    /// Starts large, eases down as the transcript grows, then shrinks further so the
    /// text still fits above Hold to point once that guide is near the control bar.
    private var fittedFontSize: CGFloat {
        let start: CGFloat = 24
        let comfortable: CGFloat = 16
        let minimum: CGFloat = 11
        let span: CGFloat = 320
        let progress = min(1, CGFloat(transcript.count) / span)
        let preferred = start - progress * (start - comfortable)
        let text = transcript.isEmpty ? " " : transcript
        let cap = max(28, maxHeight)
        if measuredHeight(text, fontSize: preferred) <= cap {
            return preferred
        }
        var low = minimum
        var high = preferred
        var best = minimum
        for _ in 0..<12 {
            let mid = (low + high) / 2
            if measuredHeight(text, fontSize: mid) <= cap {
                best = mid
                low = mid
            } else {
                high = mid
            }
        }
        return best
    }

    private func measuredHeight(_ text: String, fontSize: CGFloat) -> CGFloat {
        let base = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: fontSize) } ?? base
        let measured = (text as NSString).boundingRect(
            with: CGSize(width: max(textWidth, 40), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        return ceil(measured.height) + 4
    }

    /// The text view fills a height taken from the same words, so Clear stays under the preview
    /// instead of dropping to the bottom of the reserved band.
    private var editablePreview: some View {
        let cap = max(28, maxHeight)
        let shown = min(max(editorTextHeight, 28), cap)
        return Text(transcript.isEmpty ? " " : transcript)
            .modifier(PreviewFont(size: shownFontSize))
            .multilineTextAlignment(.center)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .hidden()
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: PreviewEditorHeightKey.self, value: proxy.size.height)
                }
            }
            .onPreferenceChange(PreviewEditorHeightKey.self) { height in
                if abs(height - editorTextHeight) > 0.5 {
                    editorTextHeight = height
                }
            }
            .frame(height: shown, alignment: .top)
            .clipped()
            .overlay {
                PreviewTextEditor(
                    text: $transcript,
                    fontSize: shownFontSize,
                    maxHeight: cap,
                    yieldFocus: yieldFocus,
                    onSubmit: onSubmit
                )
            }
    }

    private var readOnlyText: some View {
        Text(transcript.isEmpty ? (isListening ? "Listening…" : "Transcribing…") : transcript)
            .modifier(PreviewFont(size: shownFontSize))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }
}

/// Edits the speech preview without dropping the keyboard when the rails move up.
private struct PreviewTextEditor: UIViewRepresentable {
    @MainActor fileprivate static weak var activeTextView: PreviewTextView?
    @MainActor static func dismissActiveEditor() {
        guard let v = activeTextView else { return }
        v.coordinator?.dismissFocus(v)
    }

    @Binding var text: String
    var fontSize: CGFloat
    var maxHeight: CGFloat
    var yieldFocus: Bool
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    func makeUIView(context: Context) -> PreviewTextView {
        let view = PreviewTextView()
        view.coordinator = context.coordinator
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textAlignment = .center
        view.tintColor = UIColor(red: 0.384, green: 0.659, blue: 0.941, alpha: 1)
        view.textColor = Theme.textUI
        view.autocapitalizationType = .sentences
        view.autocorrectionType = .yes
        view.returnKeyType = .done
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = true
        view.alwaysBounceVertical = false
        view.keyboardDismissMode = .none
        view.contentInsetAdjustmentBehavior = .never
        view.adjustsFontForContentSizeCategory = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        applyFont(view)
        view.text = text
        return view
    }

    func updateUIView(_ uiView: PreviewTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.text = $text
        coordinator.onSubmit = onSubmit
        coordinator.yieldFocus = yieldFocus
        uiView.coordinator = coordinator
        uiView.delegate = coordinator
        if uiView.markedTextRange == nil, uiView.text != text {
            uiView.text = text
        }
        applyFont(uiView)
        uiView.textColor = Theme.textUI
        if yieldFocus {
            coordinator.wantsFocus = false
            coordinator.isBeginning = false
            coordinator.allowResign = true
            if uiView.isFirstResponder { _ = uiView.resignFirstResponder() }
            coordinator.allowResign = false
        } else if coordinator.wantsFocus, !coordinator.isBeginning, !coordinator.isDismantled, !uiView.isFirstResponder {
            coordinator.allowResign = false
            if uiView.window == nil {
                DispatchQueue.main.async { [weak uiView, weak coordinator] in
                    guard let uiView, let coordinator, !coordinator.isDismantled,
                          uiView.window != nil, coordinator.wantsFocus,
                          !coordinator.yieldFocus, !uiView.isFirstResponder else { return }
                    _ = uiView.becomeFirstResponder()
                }
            } else {
                _ = uiView.becomeFirstResponder()
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PreviewTextView, context: Context) -> CGSize? {
        let width = max(proposal.width ?? 1, 1)
        let content = Self.contentHeight(uiView, width: width)
        let cap = max(28, maxHeight)
        return CGSize(width: width, height: min(max(content, 28), cap))
    }

    /// The text's own height. A scrolling text view reports its frame instead, which stretched
    /// Clear and Hold to point down to the control bar.
    private static func contentHeight(_ view: UITextView, width: CGFloat) -> CGFloat {
        let font = view.font ?? UIFont.systemFont(ofSize: 24, weight: .semibold)
        let text = view.text ?? ""
        let measured = (text as NSString).boundingRect(
            with: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        return ceil(measured.height) + 2
    }

    static func dismantleUIView(_ uiView: PreviewTextView, coordinator: Coordinator) {
        let window = uiView.window
        coordinator.prepareForRemoval(uiView)
        if activeTextView === uiView { activeTextView = nil }
        if let window, !coordinator.yieldFocus { window.endEditing(true) }
    }

    final class PreviewTextView: UITextView {
        weak var coordinator: Coordinator?
        override func willMove(toWindow newWindow: UIWindow?) {
            if newWindow == nil {
                coordinator?.prepareForRemoval(self)
                if PreviewTextEditor.activeTextView === self { PreviewTextEditor.activeTextView = nil }
            }
            super.willMove(toWindow: newWindow)
        }
    }

    private func applyFont(_ view: UITextView) {
        let base = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        if let descriptor = base.fontDescriptor.withDesign(.rounded) {
            view.font = UIFont(descriptor: descriptor, size: fontSize)
        } else {
            view.font = base
        }
        view.textColor = Theme.textUI
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        var onSubmit: () -> Void
        var yieldFocus = false
        var allowResign = false
        var wantsFocus = false
        var isBeginning = false
        var isDismantled = false

        init(text: Binding<String>, onSubmit: @escaping () -> Void) {
            self.text = text
            self.onSubmit = onSubmit
        }

        @MainActor func dismissFocus(_ textView: UITextView) {
            wantsFocus = false; isBeginning = false; allowResign = true
            if textView.isFirstResponder { _ = textView.resignFirstResponder() }
            if !yieldFocus { textView.window?.endEditing(true) }
        }

        @MainActor func prepareForRemoval(_ textView: UITextView) {
            isDismantled = true; wantsFocus = false; isBeginning = false; allowResign = true
            if textView.isFirstResponder { _ = textView.resignFirstResponder() }
        }

        func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
            guard !yieldFocus, !isDismantled else { return false }
            allowResign = false; wantsFocus = true; isBeginning = true
            if let v = textView as? PreviewTextView { PreviewTextEditor.activeTextView = v }
            return true
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            wantsFocus = true; isBeginning = false
            if let v = textView as? PreviewTextView { PreviewTextEditor.activeTextView = v }
        }

        func textViewShouldEndEditing(_ textView: UITextView) -> Bool {
            allowResign || yieldFocus || isDismantled || textView.window == nil
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            isBeginning = false
            if allowResign || yieldFocus || isDismantled { wantsFocus = false }
            if PreviewTextEditor.activeTextView === textView { PreviewTextEditor.activeTextView = nil }
        }

        func textViewDidChange(_ textView: UITextView) {
            text.wrappedValue = textView.text
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText string: String) -> Bool {
            guard string == "\n" else { return true }
            onSubmit()
            return false
        }
    }
}
