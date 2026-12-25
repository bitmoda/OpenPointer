import PhotosUI
import SwiftUI
import UIKit

struct RemoteView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var orientationCover: OrientationCoverState
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var speakSelecting = false
    @State private var speakHolding = false
    @State private var zoomHolding = false
    @State private var padClutch = false
    @State private var speakMode: TextInsertMode = .type
    @State private var speakHasMode = false
    @State private var showKeyboard = false
    @State private var showAppSwitcher = false
    @State private var switcherFade: Double = 0
    @State private var switcherTransitioning = false
    @State private var switcherTransitionID = 0
    @State private var showHistoryMenu = false
    @State private var showPhotoMenu = false
    @State private var showPhotoLibrary = false
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var sendingPhoto = false
    @State private var railFrames: [RailID: CGRect] = [:]
    @State private var keyboardFrame: CGRect = .zero
    @State private var speechEpoch = 0
    @State private var previewContentBottom: CGFloat = 0
    @State private var speakFollow: SpeakFollow?
    @State private var speakLift: CGFloat = 0
    @State private var canvasWindowFrame: CGRect = .zero
    @State private var showControlLabels = false
    @State private var helpLabelOpacity: Double = 0
    @State private var helpLabelRevealID = 0
    /// True while a finger is steering the pointer and wrist motion is paused.
    @State private var fingerSteering = false
    /// How far the steering dots have slid with the finger. Kept through the fade-out.
    @State private var fingerGridShift = CGSize.zero
    /// Invalidates a pending shift reset when steering starts again during the fade.
    @State private var fingerGridEpoch = 0
    /// The editable preview block, in canvas coordinates, so a tap there does not also hit the pad.
    @State private var previewEditFrame: CGRect = .zero
    /// Laid-out Enter size. Help-mode Send uses this so the two keys match.
    @State private var speakIdleSide: CGFloat = 0
    /// Bumped when a hold starts or its return is interrupted, so a late settle cannot clear the next hold.
    @State private var speakReturnID = 0

    private static let canvasSpace = "railCanvas"

    var body: some View {
        NavigationStack {
            railCanvas
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                GlassBackground()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .ignoresSafeArea(.keyboard)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("Add Photo", isPresented: $showPhotoMenu, titleVisibility: .visible) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Take Photo") { showCamera = true }
                }
                Button("Photo Library") { showPhotoLibrary = true }
            }
            .photosPicker(isPresented: $showPhotoLibrary, selection: $photoItem, matching: .images)
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker(isPresented: $showCamera) { image in
                    sendPhoto(image)
                }
                .ignoresSafeArea()
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task { await sendPickedPhoto(item) }
            }
        }
    }

    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    /// Portrait meter sits above Zoom. Landscape meter sits on the pad side of the speak column.
    private var zoomMeterSide: ZoomMeterSide {
        if !isLandscape { return .above }
        return model.settings.rightHanded ? .leading : .trailing
    }

    private let railWidth: CGFloat = RailLayout.cell

    private var railCanvas: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                let keyboardLift = keyboardLift(in: geo)
                let placedFrames = centerLandscapeBars(
                    displayedFrames(
                        in: geo,
                        keyboardHeight: keyboardLift
                    ),
                    canvas: geo.size,
                    keyboardHeight: keyboardLift
                )
                let shownFrames = centerLandscapeBars(
                    labelModeFrames(placedFrames, canvas: geo.size, keyboardHeight: keyboardLift),
                    canvas: geo.size,
                    keyboardHeight: keyboardLift
                )
                let helpFrame = helpButtonFrame(in: geo.size, frames: shownFrames)
                let keyboardToggle = hidesControlsForKeyboard ? keyboardToggleFrame(in: shownFrames, canvas: geo.size, keyboardHeight: keyboardLift) : nil
                let pairFrames = searchPairFrames(
                    in: geo,
                    placed: placedFrames,
                    shown: shownFrames,
                    keyboardHeight: keyboardLift
                )
                let searchAnchor = searchButtonFrame(
                    frames: pairFrames,
                    canvas: geo.size,
                    keyboardHeight: keyboardLift
                )
                let paired = pairedSearchControls(
                    anchor: searchAnchor,
                    canvas: geo.size,
                    maxPairWidth: portraitPairLimit(frames: pairFrames),
                    frames: pairFrames
                )
                let searchFrame = showsSearchButton ? paired.search : nil
                let switcherFrame = showsSearchButton ? paired.switcher : nil
                let historyFrame = historyButtonFrame(frames: shownFrames, canvas: geo.size)
                let rightClickFrame = rightClickButtonFrame(frames: shownFrames, canvas: geo.size)
                let padCutouts = padCutoutFrames(
                    switcherFrame: switcherFrame,
                    helpFrame: helpFrame,
                    previewEditFrame: previewEditFrame,
                    keyboardToggle: keyboardToggle,
                    searchFrame: searchFrame,
                    historyFrame: historyFrame,
                    rightClickFrame: rightClickFrame
                )

                FingerSteerGrid(shift: fingerGridShift)
                    .opacity(fingerSteering ? 1 : 0)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                pad(excluding: hidesControlsForKeyboard ? [:] : shownFrames, alsoExcluding: padCutouts)
                    .overlay {
                        if showsHoldHint(frames: placedFrames, canvas: geo.size, keyboardHeight: keyboardLift) {
                            holdToPointHint
                                .opacity(showControlLabels || orientationCover.visible ? 0 : 1)
                                .animation(nil, value: orientationCover.visible)
                                .animation(.easeOut(duration: 0.15), value: showControlLabels)
                                .position(
                                    holdHintPoint(
                                        frames: placedFrames,
                                        canvas: geo.size,
                                        keyboardHeight: keyboardLift
                                    )
                                )
                                .allowsHitTesting(false)
                                .animation(.easeOut(duration: 0.25), value: keyboardLift)
                                .animation(.easeInOut(duration: 0.38), value: previewContentBottom)
                        }
                    }
                    .overlay(alignment: .top) {
                        padGuidance(frames: placedFrames, canvas: geo.size, keyboardHeight: keyboardLift)
                            .animation(.easeOut(duration: 0.25), value: keyboardLift)
                            .animation(previewTextAnimation, value: model.voice.transcript)
                    }
                    .overlay(alignment: .top) {
                        editableSpeechPreview(frames: placedFrames, canvas: geo.size, keyboardHeight: keyboardLift)
                            .animation(previewTextAnimation, value: model.voice.transcript)
                    }

                ForEach(RailID.allCases) { id in
                    if id == .actions {
                        EmptyView()
                    } else if let frame = shownFrames[id] {
                        railContent(
                            id,
                            showsChrome: false,
                            micOnLeading: speakMicOnLeading(shownFrames, canvas: geo.size)
                        )
                        .frame(width: frame.width, height: frame.height)
                        .modifier(RailClip(enabled: id != .speak))
                        .contentShape(Rectangle())
                        .position(x: frame.midX, y: frame.midY)
                        .opacity(hidesControlsForKeyboard ? 0 : 1)
                        .allowsHitTesting(!switcherTransitioning && !hidesControlsForKeyboard)
                        .accessibilityHidden(hidesControlsForKeyboard)
                        .zIndex(showsFocusCarousel && id == .speak ? 8 : (id == .speak && speakSelecting ? 8 : 6))
                        .animation(.easeOut(duration: 0.25), value: keyboardFrame)
                        .animation(.easeOut(duration: 0.2), value: hidesControlsForKeyboard)
                        .animation(HelpLabels.move, value: showControlLabels)
                    }
                }

                KeyboardFocusHost(
                    isActive: $showKeyboard,
                    onText: { model.keyboard.typeCharacters($0) },
                    onDelete: { model.keyboard.backspace() },
                    onReturn: { sendEnter() }
                )
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)

                controlLabels(frames: shownFrames, canvas: geo.size)
                    .animation(HelpLabels.move, value: showControlLabels)
                    .opacity(showsFocusCarousel || hidesControlsForKeyboard ? 0 : helpLabelOpacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(!showControlLabels || showsFocusCarousel || hidesControlsForKeyboard)
                    .zIndex(24)

                helpGuide(frames: shownFrames, canvas: geo.size)
                    .opacity(showsFocusCarousel || hidesControlsForKeyboard ? 0 : helpLabelOpacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(!showControlLabels || showsFocusCarousel || hidesControlsForKeyboard)
                    .zIndex(23)

                if let keyboardToggle {
                    KeyboardToggleButton(isActive: $showKeyboard)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .frame(width: keyboardToggle.width, height: keyboardToggle.height)
                        .position(x: keyboardToggle.midX, y: keyboardToggle.midY)
                        .zIndex(30)
                }

                if let searchFrame {
                    searchButton(side: searchFrame.width)
                        .frame(width: searchFrame.width, height: searchFrame.height)
                        .position(x: searchFrame.midX, y: searchFrame.midY)
                        .zIndex(25)
                        .animation(HelpLabels.move, value: showControlLabels)
                        .animation(.easeOut(duration: 0.25), value: keyboardLift)
                        .animation(.easeInOut(duration: 0.38), value: previewContentBottom)
                }

                if let historyFrame {
                    historyButton(side: historyFrame.width)
                        .frame(width: historyFrame.width, height: historyFrame.height)
                        .position(x: historyFrame.midX, y: historyFrame.midY)
                        .zIndex(25)
                        .animation(HelpLabels.move, value: showControlLabels)
                }

                if let rightClickFrame {
                    rightClickButton(side: rightClickFrame.width)
                        .frame(width: rightClickFrame.width, height: rightClickFrame.height)
                        .position(x: rightClickFrame.midX, y: rightClickFrame.midY)
                        .zIndex(25)
                        .animation(HelpLabels.move, value: showControlLabels)
                }

                if let switcherFrame {
                    machineSwitcher(frame: switcherFrame)
                        .position(x: switcherFrame.midX, y: switcherFrame.midY)
                        .zIndex(28)
                }

                helpButton
                    .position(
                        x: helpFrame.midX,
                        y: helpFrame.midY
                    )
                    .opacity(hidesHelpButton ? 0 : 1 - switcherFade)
                    .allowsHitTesting(helpButtonAcceptsTouches)
                    .accessibilityHidden(hidesHelpButton)
                    .animation(.easeOut(duration: 0.15), value: hidesHelpButton)
                    .zIndex(30)

                if let speakFollow, canvasWindowFrame.width > 1 {
                    SpeakFollowCircle(
                        follow: speakFollow,
                        lift: speakLift,
                        canvasWindowFrame: canvasWindowFrame
                    )
                    // Above the help names and guide, so a hold can cover them.
                    // The help button stays higher so it remains visible while held.
                    .zIndex(26)
                }

            }
            .animation(HelpLabels.move, value: showControlLabels)
            .background {
                CanvasWindowFrameReader { frame in
                    if canvasWindowFrame != frame {
                        canvasWindowFrame = frame
                    }
                }
            }
            .onAppear {
                applyLayout(in: geo.size)
                model.airMouse.refreshInterfaceOrientation()
            }
            .onChange(of: geo.size) { _, size in
                applyLayout(in: size)
                model.airMouse.refreshInterfaceOrientation()
            }
            .onChange(of: isLandscape) { _, _ in
                applyLayout(in: geo.size)
                syncZoomClutch()
                model.airMouse.refreshInterfaceOrientation()
            }
            .onChange(of: hidesRecentApps) { _, hidden in
                if hidden { snapAppSwitcherClosed() }
            }
            .onChange(of: showKeyboard) { _, open in
                if open {
                    setHelpLabels(false)
                    snapAppSwitcherClosed()
                    showHistoryMenu = false
                }
            }
            .onChange(of: remoteConnected) { _, connected in
                if !connected { snapAppSwitcherClosed() }
            }
            .onChange(of: model.settings.rightHanded) { _, _ in
                applyLayout(in: geo.size)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
                updateKeyboardFrame(from: notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardFrame = .zero
            }
            .onChange(of: speechPreviewEditable) { _, editable in
                guard !editable, !showKeyboard else { return }
                dismissPreviewKeyboard()
                DispatchQueue.main.async {
                    if !speechPreviewEditable, !showKeyboard { dismissPreviewKeyboard() }
                }
            }
            .onReceive(model.voice.objectWillChange.receive(on: DispatchQueue.main)) { _ in
                speechEpoch += 1
            }
            .coordinateSpace(name: Self.canvasSpace)
            .onPreferenceChange(PreviewBottomKey.self) { previewContentBottom = $0 }
            .onPreferenceChange(PreviewEditFrameKey.self) { previewEditFrame = $0 }
        }
        .overlay {
            if showHistoryMenu {
                PreviewHistoryMenu(
                    history: model.history,
                    onSelect: { item in
                        model.voice.openHistoryItem(item)
                        speakHasMode = true
                        showHistoryMenu = false
                    },
                    onClose: { showHistoryMenu = false }
                )
            }
        }
    }

    private var showsFocusCarousel: Bool {
        showAppSwitcher && remoteConnected && !hidesRecentApps
    }

    /// Insert and Replace hide the help button for the hold and while the circle returns.
    private var usingInsertOrReplace: Bool {
        speakHolding || speakFollow != nil
    }

    private var hidesHelpButton: Bool {
        showsFocusCarousel || usingInsertOrReplace || hidesControlsForKeyboard || showHistoryMenu
    }

    private var showsHistoryButton: Bool {
        !hidesControlsForKeyboard && !showsFocusCarousel && !usingInsertOrReplace && !zoomHolding && !showHistoryMenu
    }

    private var showsRightClickButton: Bool {
        showsHistoryButton
    }

    /// The control-bar keyboard hides the rails. The preview editor's keyboard leaves them up.
    private var hidesControlsForKeyboard: Bool {
        showKeyboard
    }

    /// Portrait parks the Search pair above Zoom. Landscape parks the pair at the bottom center.
    /// Preview, Insert, Replace, Zoom, and the control-bar keyboard hide both controls.
    /// Help mode and the app switcher keep both controls and their names.
    private var showsSearchButton: Bool {
        guard showsCenteredHoldHint else { return false }
        if usingInsertOrReplace || hidesControlsForKeyboard || zoomHolding { return false }
        return true
    }

    /// The app switcher stretches the speak bar. Keep Search and the computer switcher on the closed-bar layout.
    private func searchPairFrames(
        in geo: GeometryProxy,
        placed: [RailID: CGRect],
        shown: [RailID: CGRect],
        keyboardHeight: CGFloat
    ) -> [RailID: CGRect] {
        let base: [RailID: CGRect]
        if showsFocusCarousel {
            base = centerLandscapeBars(
                displayedFrames(in: geo, keyboardHeight: keyboardHeight, carousel: false),
                canvas: geo.size,
                keyboardHeight: keyboardHeight
            )
        } else {
            base = placed
        }
        if showControlLabels {
            return centerLandscapeBars(
                labelModeFrames(base, canvas: geo.size, keyboardHeight: keyboardHeight),
                canvas: geo.size,
                keyboardHeight: keyboardHeight
            )
        }
        return base
    }

    private func historyButton(side: CGFloat) -> some View {
        Button {
            showHistoryMenu = true
            Haptics.tick()
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: side, height: side)
                .background(Circle().fill(Theme.surfaceRaised))
                .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("History")
    }

    private func rightClickButton(side: CGFloat) -> some View {
        Button {
            model.touchMouse.rightClick()
            Haptics.tick()
        } label: {
            RightClickMouseGlyph()
                .foregroundStyle(Theme.text)
                .frame(width: side, height: side)
                .background(Circle().fill(Theme.surfaceRaised))
                .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .disabled(!model.isConnected)
        .accessibilityLabel("Right click")
    }

    private func padCutoutFrames(
        switcherFrame: CGRect?,
        helpFrame: CGRect,
        previewEditFrame: CGRect,
        keyboardToggle: CGRect?,
        searchFrame: CGRect?,
        historyFrame: CGRect?,
        rightClickFrame: CGRect?
    ) -> [CGRect] {
        var frames: [CGRect] = []
        if let switcherFrame { frames.append(switcherFrame) }
        if !(hidesHelpButton && !showControlLabels) { frames.append(helpFrame) }
        if speechPreviewEditable && previewEditFrame.width > 1 { frames.append(previewEditFrame) }
        if let keyboardToggle { frames.append(keyboardToggle) }
        if let searchFrame { frames.append(searchFrame) }
        if let historyFrame { frames.append(historyFrame) }
        if let rightClickFrame { frames.append(rightClickFrame) }
        return frames
    }

    private func scrollAccessorySide(_ scroll: CGRect) -> CGFloat {
        max(34, min(scroll.width, 42))
    }

    private func historyButtonFrame(frames: [RailID: CGRect], canvas: CGSize) -> CGRect? {
        guard showsHistoryButton, let scroll = frames[.scroll], scroll.height > 20 else { return nil }
        let side = scrollAccessorySide(scroll)
        let gap: CGFloat = 8
        var originY = scroll.minY - gap - side
        if originY < 8 {
            originY = 8
        }
        let originX = min(max(8, scroll.midX - side / 2), canvas.width - side - 8)
        return CGRect(x: originX, y: originY, width: side, height: side)
    }

    private func rightClickButtonFrame(frames: [RailID: CGRect], canvas: CGSize) -> CGRect? {
        guard showsRightClickButton, let scroll = frames[.scroll], scroll.height > 20 else { return nil }
        let side = scrollAccessorySide(scroll)
        let gap: CGFloat = 8
        var originY = scroll.maxY + gap
        if originY + side > canvas.height - 8 {
            originY = canvas.height - 8 - side
        }
        let originX = min(max(8, scroll.midX - side / 2), canvas.width - side - 8)
        return CGRect(x: originX, y: originY, width: side, height: side)
    }

    private func searchButton(side: CGFloat) -> some View {
        Button {
            model.keyboard.openSearch()
            Haptics.tick()
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: side, height: side)
                .background(Circle().fill(Theme.surfaceRaised))
                .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .disabled(!model.isConnected)
        .accessibilityLabel("Search")
    }

    /// Same laid-out circle as Zoom.
    private func searchButtonSide(frames: [RailID: CGRect]) -> CGFloat {
        if speakIdleSide > 1 { return speakIdleSide }
        guard let speak = frames[.speak], speak.width > 20, speak.height > 20 else {
            return SpeakMetrics.portraitIdle
        }
        let titles = idleSpeakControlTitles
        let alongBottom = speak.width > speak.height
        let slot = slotLength(span: alongBottom ? speak.width : speak.height, count: max(titles.count, 1))
        let fitted = min(slot, (alongBottom ? speak.height : speak.width) - 8)
        return portraitSpeakSide(estimated: fitted)
    }

    /// Portrait parks the Search pair above Zoom. Landscape parks the pair at the bottom center.
    /// The returned rect is the pair's center, where Search sat before the switcher joined it.
    private func searchButtonFrame(
        frames: [RailID: CGRect],
        canvas: CGSize,
        keyboardHeight: CGFloat
    ) -> CGRect {
        let side = searchButtonSide(frames: frames)
        if isLandscape {
            let y = canvas.height - 16 - side / 2
            return CGRect(x: canvas.width / 2 - side / 2, y: y - side / 2, width: side, height: side)
        }
        guard let speak = frames[.speak], speak.width > speak.height, speak.width > 20 else {
            return CGRect(x: canvas.width / 2 - side / 2, y: canvas.height / 2 - side / 2, width: side, height: side)
        }
        let titles = idleSpeakControlTitles
        let zoomIndex = titles.firstIndex(of: "Zoom") ?? min(2, max(titles.count - 1, 0))
        let centers = slotCenters(in: speak, count: titles.count, horizontal: true)
        let zoom = centers[min(zoomIndex, max(centers.count - 1, 0))]
        // Help labels rise diagonally above Zoom, so Search sits higher while those names are up.
        let gap: CGFloat = showControlLabels ? 56 : 12
        let y = zoom.y - side / 2 - gap - side / 2
        return CGRect(x: zoom.x - side / 2, y: y - side / 2, width: side, height: side)
    }

    /// Portrait leans the Computer name up like the bottom-bar buttons. Landscape puts it to the right of the switcher.
    private func switcherCallout(frames: [RailID: CGRect], canvas: CGSize) -> ControlCallout {
        let anchor = searchButtonFrame(frames: frames, canvas: canvas, keyboardHeight: 0)
        let switcher = pairedSearchControls(
            anchor: anchor,
            canvas: canvas,
            maxPairWidth: portraitPairLimit(frames: frames),
            frames: frames
        ).switcher
        if isLandscape {
            return ControlCallout(
                id: "computer",
                title: "Computer",
                anchor: CGPoint(x: switcher.maxX + 8, y: switcher.midY),
                style: .trailing
            )
        }
        return ControlCallout(
            id: "computer",
            title: "Computer",
            anchor: CGPoint(x: switcher.midX, y: switcher.minY - Self.portraitLabelGap),
            style: .diagonal
        )
    }

    /// Portrait leans Search up above the button. Landscape keeps the name beside it.
    private func searchCallout(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> ControlCallout {
        let anchor = searchButtonFrame(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight)
        let button = pairedSearchControls(
            anchor: anchor,
            canvas: canvas,
            maxPairWidth: portraitPairLimit(frames: frames),
            frames: frames
        ).search
        if !isLandscape {
            return ControlCallout(
                id: "search",
                title: "Search",
                anchor: CGPoint(x: button.midX, y: button.minY - Self.portraitLabelGap),
                style: .diagonal
            )
        }
        let labelWidth = controlLabelWidth("Search")
        let roomOnRight = canvas.width - button.maxX - 8
        let onRight = roomOnRight >= labelWidth + 8
        return ControlCallout(
            id: "search",
            title: "Search",
            anchor: CGPoint(
                x: onRight ? button.maxX + 8 : button.minX - 8,
                y: button.midY
            ),
            style: onRight ? .trailing : .leading
        )
    }

    /// A help hold that started first stays active, so hiding the button does not cancel it.
    private var helpButtonAcceptsTouches: Bool {
        if showsFocusCarousel || switcherTransitioning || hidesControlsForKeyboard { return false }
        if usingInsertOrReplace { return showControlLabels }
        return true
    }

    private var remoteConnected: Bool {
        model.connection.state.isActive
    }

    /// Recent apps stay out of the way while preview text is being edited or Insert and Replace are in use.
    private var hidesRecentApps: Bool {
        if speechPreviewEditable || speakHolding || model.voice.isListening { return true }
        let status = model.voice.statusText
        return speakHasMode && (status == "Listening…" || status == "Transcribing…" || status == "Sending…")
    }

    private var speechPreviewEditable: Bool {
        speechEpoch >= 0 && model.voice.previewIsSent && !model.voice.isListening && !sendingPhoto
    }

    private var fallbackKeyboardHeight: CGFloat {
        isLandscape ? 210 : 320
    }

    private func keyboardLift(in geo: GeometryProxy) -> CGFloat {
        let measured = keyboardOverlap(in: geo)
        if measured > 1 {
            return measured
        }
        return showKeyboard ? fallbackKeyboardHeight : 0
    }

    private func displayedFrames(in geo: GeometryProxy, keyboardHeight: CGFloat, carousel: Bool? = nil) -> [RailID: CGRect] {
        let frames: [RailID: CGRect]
        if keyboardHeight > 1 {
            frames = insetLandscapeSpeakForMic(
                RailLayout.fitSpeak(
                    RailLayout.raised(railFrames, keyboardHeight: keyboardHeight, in: geo.size, landscape: isLandscape),
                    in: geo.size
                ),
                canvas: geo.size
            )
        } else {
            let base = RailLayout.combinedControls(railFrames, in: geo.size, landscape: isLandscape)
            frames = insetLandscapeSpeakForMic(
                RailLayout.fitSpeak(
                    RailLayout.aboveCarousel(base, in: geo.size, reserveBand: false, pinToBottom: !isLandscape),
                    in: geo.size
                ),
                canvas: geo.size
            )
        }
        let pinned = pinLandscapeLeftControlBar(frames, canvas: geo.size)
        let raised = raisePortraitSideBars(pinned)
        guard carousel ?? showsFocusCarousel else { return raised }
        return switcherFrames(raised, canvas: geo.size, keyboardHeight: keyboardHeight)
    }

    /// Portrait parks the side control bar and the scroll bar above the bottom control bar.
    private func raisePortraitSideBars(_ frames: [RailID: CGRect]) -> [RailID: CGRect] {
        guard !isLandscape, let speak = frames[.speak], speak.width > speak.height, speak.height > 1 else {
            return frames
        }
        let gap: CGFloat = 8
        var next = frames
        for id in [RailID.utilities, .scroll] {
            guard var bar = next[id], bar.height > 1 else { continue }
            var lift = gap
            if id == .scroll {
                lift += scrollAccessorySide(bar) + gap
            }
            bar.origin.y = speak.minY - lift - bar.height
            if bar.minY < 8 {
                bar.origin.y = 8
            }
            next[id] = bar
        }
        return next
    }

    /// Landscape puts the left keyboard bar on the same line as the Insert and Replace column.
    /// That column sits farther in so its mic icons stay on screen, and the keyboard bar matches it.
    private func pinLandscapeLeftControlBar(
        _ frames: [RailID: CGRect],
        canvas: CGSize
    ) -> [RailID: CGRect] {
        guard isLandscape, var bar = frames[.utilities], bar.width > 1, bar.midX < canvas.width / 2 else {
            return frames
        }
        var next = frames
        bar.origin.x = landscapeInsertBarOriginX(canvas: canvas)
        next[.utilities] = bar
        return next
    }

    /// X of the Insert and Replace column when that column is on the left, including the mic inset.
    private func landscapeInsertBarOriginX(canvas: CGSize) -> CGFloat {
        let leftHanded = RailLayout.defaults(landscape: true, canvas: canvas, rightHanded: false)
        let base = RailLayout.combinedControls(leftHanded, in: canvas, landscape: true)
        let fitted = insetLandscapeSpeakForMic(
            RailLayout.fitSpeak(
                RailLayout.aboveCarousel(base, in: canvas, reserveBand: false, pinToBottom: false),
                in: canvas
            ),
            canvas: canvas
        )
        return fitted[.speak]?.minX ?? 0
    }

    /// Landscape keeps the left bar, scrollbar, and right bar aligned, a little below center.
    private func centerLandscapeBars(
        _ frames: [RailID: CGRect],
        canvas: CGSize,
        keyboardHeight: CGFloat
    ) -> [RailID: CGRect] {
        guard isLandscape else { return frames }
        let visibleHeight = max(canvas.height - max(keyboardHeight, 0), 1)
        let midY = visibleHeight / 2
        var next = frames
        for id in [RailID.utilities, .scroll, .speak] {
            guard var bar = next[id], bar.width > 1, bar.height > 1 else { continue }
            if id == .speak, showsFocusCarousel { continue }
            // Sit a little below center so the bars clear the top edge.
            let y = midY - bar.height / 2 + 10
            let minY: CGFloat = 8
            let maxY = visibleHeight - bar.height - 8
            bar.origin.y = maxY >= minY ? min(max(y, minY), maxY) : max(0, y)
            next[id] = bar
        }
        return next
    }

    /// Keep the speak bar's thickness and line, and stretch that strip across the screen.
    private func switcherFrames(_ frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> [RailID: CGRect] {
        guard var speak = frames[.speak], speak.width > 1, speak.height > 1 else { return frames }
        var next = frames
        if speak.width > speak.height {
            // Stop at the left edge of the left-hand bar instead of the screen edge.
            let leftBars = [frames[.utilities], frames[.scroll]].compactMap { frame -> CGRect? in
                guard let frame, frame.width > 1, frame.midX < canvas.width / 2 else { return nil }
                return frame
            }
            let left = leftBars.min(by: { $0.minX < $1.minX })?.minX ?? speak.minX
            speak.origin.x = left
            speak.size.width = max(canvas.width - left, speak.width)
        } else {
            // Stay on the speak column's width so the scroll bar does not have to move.
            // Stop above the keyboard so the lower apps stay reachable.
            speak.origin.y = 0
            speak.size.height = max(speak.height, canvas.height - max(keyboardHeight, 0))
        }
        next[.speak] = speak
        return next
    }

    /// Landscape puts the mic on the outer side of Insert and Replace, with the same gap as portrait.
    /// Slide that column and the scroll bar in so the mic stays on screen.
    private func insetLandscapeSpeakForMic(_ frames: [RailID: CGRect], canvas: CGSize) -> [RailID: CGRect] {
        guard isLandscape, var speak = frames[.speak], speak.height > speak.width else {
            return frames
        }
        let mic: CGFloat = 15
        let gap: CGFloat = 10
        let circleInset: CGFloat = 4
        let overhang = gap + mic - circleInset
        let margin: CGFloat = 4
        let onRight = speak.midX > canvas.width / 2
        let shift: CGFloat
        if onRight {
            shift = max(0, speak.maxX + overhang + margin - canvas.width)
        } else if speak.midX < canvas.width / 2 {
            shift = max(0, margin - (speak.minX - overhang))
        } else {
            return frames
        }
        guard shift > 0.5 else { return frames }
        var next = frames
        speak.origin.x += onRight ? -shift : shift
        next[.speak] = speak
        if var scroll = next[.scroll] {
            scroll.origin.x += onRight ? -shift : shift
            next[.scroll] = scroll
        }
        return next
    }

    /// Landscape mic sits on the left of Insert and Replace when that bar is on the left.
    private func speakMicOnLeading(_ frames: [RailID: CGRect], canvas: CGSize) -> Bool {
        guard isLandscape, let speak = frames[.speak], speak.width > 1 else { return false }
        return speak.midX < canvas.width / 2
    }

    private func keyboardOverlap(in geo: GeometryProxy) -> CGFloat {
        guard !keyboardFrame.isEmpty else { return 0 }
        let canvas = geo.frame(in: .global)
        let hit = canvas.intersection(keyboardFrame)
        return hit.isNull || hit.isEmpty ? 0 : hit.height
    }

    private func updateKeyboardFrame(from notification: Notification) {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            keyboardFrame = .zero
            return
        }
        let overlap = UIScreen.main.bounds.intersection(frame).height
        if overlap <= 1 {
            keyboardFrame = .zero
            return
        }
        keyboardFrame = frame
    }

    @ViewBuilder
    private func railContent(_ id: RailID, showsChrome: Bool, micOnLeading: Bool = false) -> some View {
        switch id {
        case .speak:
            ZStack {
                SpeakCluster(
                    voice: model.voice,
                    isSelecting: $speakSelecting,
                    mode: $speakMode,
                    hasChosenMode: $speakHasMode,
                    axis: isLandscape ? .vertical : .horizontal,
                    showsSend: speechPreviewEditable,
                    showsHelpGuide: showControlLabels && !showsFocusCarousel,
                    onZoom: { on, amount in
                        zoomHolding = on
                        model.connection.sendZoom(on, amount: amount)
                        if on {
                            model.airMouse.setMotionPaused(false)
                            model.airMouse.setClutch(true)
                        } else if !padClutch {
                            model.airMouse.setClutch(false)
                        }
                    },
                    onSend: { sendPreview() },
                    onEnter: { pressEnter() },
                    onSpeakHold: { speakHolding = $0 },
                    onFollow: { updateSpeakFollow($0) },
                    zoomMeterSide: zoomMeterSide,
                    micOnLeading: micOnLeading,
                    appSwitcherEnabled: remoteConnected,
                    onToggleAppSwitcher: toggleAppSwitcher
                )
                .onPreferenceChange(SpeakIdleSideKey.self) { side in
                    if side > 1, abs(side - speakIdleSide) > 0.5 {
                        speakIdleSide = side
                    }
                }
                .opacity(showsFocusCarousel ? 0 : 1 - switcherFade)
                .allowsHitTesting(!showsFocusCarousel && !switcherTransitioning)
                .accessibilityHidden(showsFocusCarousel)

                FocusCarousel(
                    targets: model.connection.focusTargets,
                    favorites: model.settings.focusFavorites,
                    axis: isLandscape ? .vertical : .horizontal,
                    onSelect: { target in
                        model.connection.sendFocusTarget(target)
                        Haptics.tap()
                        closeAppSwitcher()
                    },
                    onToggleFavorite: { target in
                        model.settings.toggleFocusFavorite(target)
                    },
                    onClose: closeAppSwitcher
                )
                .opacity(showsFocusCarousel ? 1 - switcherFade : 0)
                .allowsHitTesting(showsFocusCarousel && !switcherTransitioning)
                .accessibilityHidden(!showsFocusCarousel)
            }
            .background(Theme.background)
        case .scroll:
            PadScrollBar(
                onScroll: { delta in
                    model.touchMouse.scroll(dx: 0, dy: delta)
                },
                showsChrome: showsChrome
            )
        case .utilities:
            iconCombined(showsChrome: showsChrome)
        case .actions:
            EmptyView()
        }
    }

    private func applyLayout(in size: CGSize) {
        railFrames = RailLayout.defaults(
            landscape: isLandscape,
            canvas: size,
            rightHanded: model.settings.rightHanded
        )
    }

    private func iconCombined(showsChrome: Bool) -> some View {
        VStack(spacing: 0) {
            Button {
                model.showConnect = true
            } label: {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                    .frame(width: railWidth)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.connection.state.title)

            iconDivider

            Button {
                model.showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: railWidth)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")

            iconDivider

            KeyboardToggleButton(isActive: $showKeyboard)
                .frame(width: railWidth)
                .frame(maxHeight: .infinity)

            iconDivider

            Button {
                showPhotoMenu = true
            } label: {
                Image(systemName: sendingPhoto ? "arrow.up.circle" : "photo")
                    .frame(width: railWidth)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(sendingPhoto || !model.isConnected)
            .accessibilityLabel("Add Photo")

            iconDivider

            Button {
                swapHandedness()
            } label: {
                Image(systemName: model.settings.rightHanded ? "hand.point.right" : "hand.point.left")
                    .frame(width: railWidth)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.settings.rightHanded ? "Right-handed layout" : "Left-handed layout")
        }
        .font(.system(size: 20, weight: .medium))
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(OptionalGlassCapsule(enabled: showsChrome))
        .contentShape(Rectangle())
    }

    private var iconDivider: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(width: 18, height: 1)
    }

    private var showsSpeechOverlay: Bool {
        if speechEpoch < 0 { return false }
        if !model.voice.transcript.isEmpty { return true }
        if sendingPhoto { return true }
        if speakHolding || model.voice.isHolding { return true }
        if speakHasMode && model.voice.isListening { return true }
        return speakHasMode && (model.voice.statusText == "Transcribing…" || model.voice.statusText == "Sending…")
    }

    private func syncZoomClutch() {
        guard zoomHolding else { return }
        model.airMouse.setClutch(true)
    }

    /// Keyboard slot on the control bar: Connect, Settings, Keyboard, Photo, Hand.
    /// While the computer keyboard is open, the hide button sits just above the keys.
    private func keyboardToggleFrame(in frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> CGRect? {
        guard let utilities = frames[.utilities], utilities.width > 1, utilities.height > 20 else { return nil }
        let count: CGFloat = 5
        let slot = (utilities.height - (count - 1)) / count
        if showKeyboard, keyboardHeight > 1 {
            let height = min(max(slot, 36), RailLayout.cell)
            let y = max(8, canvas.height - keyboardHeight - 8 - height)
            return CGRect(x: utilities.minX, y: y, width: utilities.width, height: height)
        }
        let index: CGFloat = 2
        return CGRect(
            x: utilities.minX,
            y: utilities.minY + (slot + 1) * index,
            width: utilities.width,
            height: slot
        )
    }

    /// Portrait parks help at the top right. Landscape parks it above the control bar.
    private func helpButtonFrame(in canvas: CGSize, frames: [RailID: CGRect]) -> CGRect {
        let size: CGFloat = 36
        if !isLandscape {
            let x = max(4, canvas.width - size - 12)
            let y: CGFloat = 8
            return CGRect(x: x, y: y, width: size, height: size)
        }
        if let utilities = frames[.utilities], utilities.width > 1, utilities.height > 1 {
            let x = min(max(utilities.midX - size / 2, 4), max(4, canvas.width - size - 4))
            let y = max(8, utilities.minY - 8 - size)
            return CGRect(x: x, y: y, width: size, height: size)
        }
        let x: CGFloat = 4
        let y: CGFloat = 8
        return CGRect(x: x, y: y, width: size, height: size)
    }

    private var helpButton: some View {
        let held = showControlLabels
        return Image(systemName: "questionmark")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(held ? Theme.background : Theme.text)
            .frame(width: 28, height: 28)
            .background(Circle().fill(held ? Theme.text : Theme.surfaceRaised))
            .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
            .animation(.easeOut(duration: 0.28), value: held)
            .frame(width: 36, height: 36)
            .overlay {
                HelpHoldSurface { pressing in
                    setHelpLabels(pressing)
                }
            }
            .accessibilityLabel("Control names")
    }

    /// The bar slides first. Names fade in once that move is mostly finished.
    private func setHelpLabels(_ show: Bool) {
        guard show != showControlLabels else { return }
        helpLabelRevealID += 1
        let revealID = helpLabelRevealID
        if show {
            Haptics.tick()
            showControlLabels = true
            DispatchQueue.main.asyncAfter(deadline: .now() + HelpLabels.settle) {
                guard helpLabelRevealID == revealID else { return }
                withAnimation(HelpLabels.fade) {
                    helpLabelOpacity = 1
                }
            }
        } else {
            withAnimation(HelpLabels.fade) {
                helpLabelOpacity = 0
            }
            showControlLabels = false
        }
    }

    /// Portrait lifts the side controls. Landscape slides the scroll bar toward the open pad.
    private func labelModeFrames(_ frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> [RailID: CGRect] {
        guard showControlLabels else { return frames }
        var next = frames
        if isLandscape {
            separateScrollbar(&next, canvas: canvas)
            expandSpeakColumn(&next, canvas: canvas, keyboardHeight: keyboardHeight)
        } else {
            liftControlBar(&next, canvas: canvas)
            expandSpeakRow(&next, canvas: canvas)
            liftScrollStack(&next, canvas: canvas)
        }
        return next
    }

    private func liftControlBar(_ frames: inout [RailID: CGRect], canvas: CGSize) {
        guard var utilities = frames[.utilities],
              let speak = frames[.speak],
              speak.width > speak.height
        else { return }
        let count = CGFloat(max(speakControlTitles.count, 1))
        let utilityCount: CGFloat = 5
        let utilitySlot = (utilities.height - (utilityCount - 1)) / utilityCount
        let lowestLabelBottom = utilities.maxY - utilitySlot / 2 + 11
        let speakSlot = slotLength(span: speak.width, count: Int(count))
        let side = portraitSpeakSide(estimated: min(speakSlot, speak.height - 8))
        let anchorY = speak.midY - side / 2 - Self.portraitLabelGap
        let longest = speakControlTitles.map { controlLabelWidth($0, size: 12) }.max() ?? 44
        let rise = (longest + 16) * 0.72
        let shift = lowestLabelBottom - (anchorY - rise - 10)
        if shift > 1 {
            let room = max(0, utilities.minY - 8)
            utilities.origin.y -= min(shift, room)
        }
        // Keep Hand above the Search pair so the left bar sits higher than the switcher row.
        let pairTop = searchButtonFrame(frames: frames, canvas: canvas, keyboardHeight: 0).minY
        let extra = utilities.maxY - (pairTop - 12)
        if extra > 1 {
            let room = max(0, utilities.minY - 8)
            utilities.origin.y -= min(extra, room)
        }
        frames[.utilities] = utilities
    }

    /// Portrait help lifts History, the scroll bar, and Right click so their names clear the Search pair and the diagonal speak labels.
    private func liftScrollStack(_ frames: inout [RailID: CGRect], canvas: CGSize) {
        guard var scroll = frames[.scroll],
              let speak = frames[.speak],
              speak.width > speak.height
        else { return }
        let side = scrollAccessorySide(scroll)
        let gap: CGFloat = 8
        let stackTop = showsHistoryButton ? scroll.minY - gap - side : scroll.minY
        let lowestBottom = showsRightClickButton ? scroll.maxY + gap + side : scroll.maxY
        let lowestMid = showsRightClickButton ? scroll.maxY + gap + side / 2 : scroll.midY
        let lowestLabelBottom = lowestMid + 11
        let count = max(speakControlTitles.count, 1)
        let speakSlot = slotLength(span: speak.width, count: count)
        let speakSide = portraitSpeakSide(estimated: min(speakSlot, speak.height - 8))
        let anchorY = speak.midY - speakSide / 2 - Self.portraitLabelGap
        let longest = speakControlTitles.map { controlLabelWidth($0, size: 12) }.max() ?? 44
        let rise = (longest + 16) * 0.72
        var shift = lowestLabelBottom - (anchorY - rise - 10)
        if showsSearchButton {
            let pairTop = searchButtonFrame(frames: frames, canvas: canvas, keyboardHeight: 0).minY
            shift = max(shift, lowestBottom - (pairTop - 12))
        }
        guard shift > 1 else { return }
        let help = helpButtonFrame(in: canvas, frames: frames)
        let ceiling = scroll.midX > canvas.width / 2 ? help.maxY + 8 : 8
        let room = max(0, stackTop - ceiling)
        scroll.origin.y -= min(shift, room)
        if scroll.minY < 8 {
            scroll.origin.y = 8
        }
        frames[.scroll] = scroll
    }

    private func separateScrollbar(_ frames: inout [RailID: CGRect], canvas: CGSize) {
        guard var scroll = frames[.scroll],
              let speak = frames[.speak],
              speak.height >= speak.width
        else { return }
        let longest = speakControlTitles.map { controlLabelWidth($0) }.max() ?? 50
        let clearance = longest + 20
        if scroll.midX <= speak.midX {
            let shift = scroll.maxX - (speak.minX - clearance)
            guard shift > 1 else { return }
            let limit = (frames[.utilities]?.maxX ?? 0) + 12
            let room = max(0, scroll.minX - limit)
            scroll.origin.x -= min(shift, room)
        } else {
            let shift = (speak.maxX + clearance) - scroll.minX
            guard shift > 1 else { return }
            let limit = min(canvas.width - 8, (frames[.utilities]?.minX ?? canvas.width) - 12)
            let room = max(0, limit - scroll.maxX)
            scroll.origin.x += min(shift, room)
        }
        frames[.scroll] = scroll
    }

    /// One extra column of width so Send can sit beside Enter without shrinking the other keys.
    private func expandSpeakRow(_ frames: inout [RailID: CGRect], canvas: CGSize) {
        guard !showsFocusCarousel, var speak = frames[.speak], speak.width > speak.height else { return }
        let helpCount = max(speakControlTitles.count, 1)
        let normalCount = max(helpCount - 1, 1)
        let slot = slotLength(span: speak.width, count: normalCount)
        let needed = slot * CGFloat(helpCount) + 8 + 6 * CGFloat(max(helpCount - 1, 0))
        guard needed > speak.width + 0.5 else { return }
        var width = needed
        let minX: CGFloat = 4
        let maxX = canvas.width - 4
        if width > maxX - minX {
            width = maxX - minX
        }
        let x = min(max(speak.midX - width / 2, minX), maxX - width)
        speak = CGRect(x: x, y: speak.minY, width: width, height: speak.height)
        frames[.speak] = speak
    }

    /// One extra row so Send can sit in the column without shrinking the other keys.
    private func expandSpeakColumn(_ frames: inout [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) {
        guard !showsFocusCarousel, var speak = frames[.speak], speak.height >= speak.width else { return }
        let extra = RailLayout.cell
        var y = speak.minY - extra / 2
        var height = speak.height + extra
        if y < 8 {
            height -= 8 - y
            y = 8
        }
        let floor = canvas.height - max(keyboardHeight, 0) - 8
        if y + height > floor {
            height = max(speak.height, floor - y)
        }
        speak = CGRect(x: speak.minX, y: y, width: speak.width, height: height)
        frames[.speak] = speak
    }

    private func controlLabelWidth(_ title: String, size: CGFloat = 13) -> CGFloat {
        let base = UIFont.systemFont(ofSize: size, weight: .medium)
        let descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let font = UIFont(descriptor: descriptor, size: size)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width)
    }

    private func helpGuide(frames: [RailID: CGRect], canvas: CGSize) -> some View {
        let open = helpGuideRect(frames: frames, canvas: canvas)
        return Group {
            if isLandscape {
                // Stretch the guide so its first line and last line meet the control bar.
                VStack(alignment: .leading, spacing: 0) {
                    helpGuideLine("Air mouse", "Tap and hold the touchpad, point the phone at the screen, and tilt your wrist.")
                    Spacer(minLength: 4)
                    helpGuideLine("Touchpad", "Tap and hold the touchpad and slide.")
                    Spacer(minLength: 4)
                    helpGuideLine("Click", "Tap the touchpad quickly.")
                    Spacer(minLength: 4)
                    helpGuideLine("Double click", "Double tap the touchpad.")
                    Spacer(minLength: 4)
                    helpGuideLine("Click and hold", "Double tap and keep holding. Slide to drag.")
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    helpGuideLine("Air mouse", "Tap and hold the touchpad, point the phone at the screen, and tilt your wrist.")
                    helpGuideLine("Touchpad", "Tap and hold the touchpad and slide.")
                    helpGuideLine("Click", "Tap the touchpad quickly.")
                    helpGuideLine("Double click", "Double tap the touchpad.")
                    helpGuideLine("Click and hold", "Double tap and keep holding. Slide to drag.")
                }
            }
        }
        .frame(width: open.width, height: open.height, alignment: isLandscape ? .top : .center)
        .position(x: open.midX, y: open.midY)
    }

    private func helpGuideLine(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: isLandscape ? 12 : 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
            Text(detail)
                .font(ThemeFont.body(isLandscape ? 11 : 13))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .shadow(color: Theme.shadow, radius: 2, y: 1)
    }

    /// Same clearance the side labels keep from their bars.
    private static let portraitLabelGap: CGFloat = 8

    /// Open pad after the help slide, kept clear of the side names and the bottom labels.
    /// Portrait centers the guide between the top of the screen and the top of the control bars.
    /// Landscape stays between the columns.
    private func helpGuideRect(frames: [RailID: CGRect], canvas: CGSize) -> CGRect {
        if !isLandscape {
            var barTop = canvas.height
            for frame in frames.values where frame.width > 1 && frame.height > 1 {
                barTop = min(barTop, frame.minY)
            }
            // Help sits at the top right, so the guide starts below that button.
            let help = helpButtonFrame(in: canvas, frames: frames)
            let top = help.maxY + 8
            let side: CGFloat = 20
            if let utilities = frames[.utilities], utilities.height > 20 {
                barTop = min(barTop, utilities.minY - 16)
            }
            if let history = historyButtonFrame(frames: frames, canvas: canvas) {
                barTop = min(barTop, history.minY - 8)
            }
            if showsSearchButton {
                let anchor = searchButtonFrame(frames: frames, canvas: canvas, keyboardHeight: 0)
                let pair = pairedSearchControls(
                    anchor: anchor,
                    canvas: canvas,
                    maxPairWidth: portraitPairLimit(frames: frames),
                    frames: frames
                )
                // Leave the 45° Computer and Search labels, and the pair, below the guide.
                let computerRise = (controlLabelWidth("Computer", size: 12) + 16) * 0.72
                let searchRise = (controlLabelWidth("Search", size: 12) + 16) * 0.72
                barTop = min(barTop, pair.switcher.minY - Self.portraitLabelGap - computerRise)
                barTop = min(barTop, pair.search.minY - Self.portraitLabelGap - searchRise)
            }
            return CGRect(x: side, y: top, width: max(140, canvas.width - side * 2), height: max(96, barTop - top))
        }
        var left: CGFloat = 32
        var right = canvas.width - 32
        var top: CGFloat = 24
        // Keep the guide above the Search pair.
        let searchClearance = 16 + searchButtonSide(frames: frames) + 28
        var bottom = canvas.height - (showsSearchButton ? searchClearance : 20)
        for frame in frames.values where frame.width > 1 && frame.height > 1 {
            if frame.height >= frame.width {
                if frame.midX < canvas.width / 2 {
                    left = max(left, frame.maxX + 86)
                } else {
                    right = min(right, frame.minX - 86)
                }
            } else {
                bottom = min(bottom, frame.minY - 20)
            }
        }
        if right - left < 140 {
            left = 32
            right = canvas.width - 32
        }
        // Landscape guide uses the control bar's own top and bottom.
        if let utilities = frames[.utilities], utilities.height > 20 {
            top = utilities.minY
            bottom = min(bottom, utilities.maxY)
        }
        // Help sits above the control bar. Keep the guide below that button if they share the same band.
        let help = helpButtonFrame(in: canvas, frames: frames)
        if help.maxX > left && help.minX < right {
            top = max(top, help.maxY + 8)
        }
        let height = max(96, bottom - top)
        return CGRect(x: left, y: top, width: max(140, right - left), height: height)
    }

    private func controlLabels(frames: [RailID: CGRect], canvas: CGSize) -> some View {
        let callouts = controlCallouts(frames: frames, canvas: canvas)
        return ZStack(alignment: .topLeading) {
            ForEach(callouts) { callout in
                ControlCalloutLabel(callout: callout)
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
    }

    private var idleSpeakControlTitles: [String] {
        var titles = ["Insert", "Replace", "Zoom"]
        if showControlLabels {
            titles.append(contentsOf: ["Send", "Enter"])
        } else {
            titles.append(speechPreviewEditable ? "Send" : "Enter")
        }
        titles.append("Apps")
        return titles
    }

    private var speakControlTitles: [String] {
        if showsFocusCarousel {
            return ["Close"]
        }
        return idleSpeakControlTitles
    }

    private func controlCallouts(frames: [RailID: CGRect], canvas: CGSize) -> [ControlCallout] {
        var items: [ControlCallout] = []
        if let utilities = frames[.utilities], utilities.height > 20 {
            let titles = ["Connect", "Settings", "Keyboard", "Photo", "Hand"]
            let slot = (utilities.height - CGFloat(titles.count - 1)) / CGFloat(titles.count)
            let onLeft = utilities.midX < canvas.width / 2
            var y = utilities.minY
            for (index, title) in titles.enumerated() {
                items.append(ControlCallout(
                    id: "utility-\(index)",
                    title: title,
                    anchor: CGPoint(x: onLeft ? utilities.maxX + 8 : utilities.minX - 8, y: y + slot / 2),
                    style: onLeft ? .trailing : .leading
                ))
                y += slot + 1
            }
        }
        if let scroll = frames[.scroll], scroll.height > 20 {
            let onLeft = scroll.midX < canvas.width / 2
            items.append(ControlCallout(
                id: "scroll",
                title: "Scroll",
                anchor: CGPoint(x: onLeft ? scroll.maxX + 8 : scroll.minX - 8, y: scroll.midY),
                style: onLeft ? .trailing : .leading
            ))
        }
        if let history = historyButtonFrame(frames: frames, canvas: canvas) {
            let onLeft = history.midX < canvas.width / 2
            items.append(ControlCallout(
                id: "history",
                title: "History",
                anchor: CGPoint(x: onLeft ? history.maxX + 8 : history.minX - 8, y: history.midY),
                style: onLeft ? .trailing : .leading
            ))
        }
        if let rightClick = rightClickButtonFrame(frames: frames, canvas: canvas) {
            let onLeft = rightClick.midX < canvas.width / 2
            items.append(ControlCallout(
                id: "right-click",
                title: "Right click",
                anchor: CGPoint(x: onLeft ? rightClick.maxX + 8 : rightClick.minX - 8, y: rightClick.midY),
                style: onLeft ? .trailing : .leading
            ))
        }
        if showsSearchButton {
            items.append(switcherCallout(frames: frames, canvas: canvas))
            items.append(searchCallout(frames: frames, canvas: canvas, keyboardHeight: 0))
        }
        if let speak = frames[.speak], speak.width > 20, speak.height > 20 {
            let titles = speakControlTitles
            let alongBottom = speak.width > speak.height
            if showsFocusCarousel {
                items.append(closeCallout(in: speak, alongBottom: alongBottom, canvas: canvas))
            } else {
                let centers = slotCenters(in: speak, count: titles.count, horizontal: alongBottom)
                let slotSpan = alongBottom ? speak.width : speak.height
                let slot = slotLength(span: slotSpan, count: titles.count)
                for (index, title) in titles.enumerated() {
                    let center = centers[index]
                    if alongBottom {
                        let side = portraitSpeakSide(estimated: min(slot, speak.height - 8))
                        let anchor = CGPoint(x: center.x, y: center.y - side / 2 - Self.portraitLabelGap)
                        items.append(ControlCallout(
                            id: "speak-\(index)",
                            title: title,
                            anchor: anchor,
                            style: .diagonal
                        ))
                    } else {
                        let onLeft = speak.midX < canvas.width / 2
                        items.append(ControlCallout(
                            id: "speak-\(index)",
                            title: title,
                            anchor: CGPoint(x: onLeft ? speak.maxX + 8 : speak.minX - 8, y: center.y),
                            style: onLeft ? .trailing : .leading
                        ))
                    }
                }
            }
        }
        return items
    }

    private func closeCallout(in speak: CGRect, alongBottom: Bool, canvas: CGSize) -> ControlCallout {
        if alongBottom {
            let center = CGPoint(x: speak.minX + 4 + 18, y: speak.midY)
            return ControlCallout(
                id: "close",
                title: "Close",
                anchor: CGPoint(x: center.x, y: center.y - 18 - 4),
                style: .diagonal
            )
        }
        let onLeft = speak.midX < canvas.width / 2
        return ControlCallout(
            id: "close",
            title: "Close",
            anchor: CGPoint(x: onLeft ? speak.maxX + 8 : speak.minX - 8, y: speak.minY + 4 + 18),
            style: onLeft ? .trailing : .leading
        )
    }

    /// Prefer the Enter key's laid-out size so help-mode Send matches it.
    private func portraitSpeakSide(estimated: CGFloat) -> CGFloat {
        if speakIdleSide > 1 { return speakIdleSide }
        return SpeakMetrics.controlSide(fitted: estimated, portrait: true)
    }

    private func slotLength(span: CGFloat, count: Int) -> CGFloat {
        let inset: CGFloat = 4
        let spacing: CGFloat = 6
        let inner = span - inset * 2
        return (inner - spacing * CGFloat(max(count - 1, 0))) / CGFloat(max(count, 1))
    }

    private func slotCenters(in frame: CGRect, count: Int, horizontal: Bool) -> [CGPoint] {
        let inset: CGFloat = 4
        let spacing: CGFloat = 6
        let slot = slotLength(span: horizontal ? frame.width : frame.height, count: count)
        return (0..<count).map { index in
            let along = inset + slot * (CGFloat(index) + 0.5) + spacing * CGFloat(index)
            if horizontal {
                return CGPoint(x: frame.minX + along, y: frame.midY)
            }
            return CGPoint(x: frame.midX, y: frame.minY + along)
        }
    }

    private func pad(excluding frames: [RailID: CGRect], alsoExcluding extra: [CGRect] = []) -> some View {
        touchPad(excluding: frames, alsoExcluding: extra)
    }

    private func touchPad(excluding frames: [RailID: CGRect], alsoExcluding extra: [CGRect] = []) -> some View {
        TouchPadView(
            controller: model.touchMouse,
            zoomHolding: zoomHolding,
            pointerLive: model.airMouse.isClutching,
            excludedFrames: Array(frames.values) + extra,
            onAirClutch: { engaged in
                padClutch = engaged
                if engaged {
                    model.beginPointingHold()
                } else if zoomHolding {
                    model.endPointingHold()
                    model.airMouse.setClutch(true)
                } else {
                    model.airMouse.setMotionPaused(false)
                    model.endPointingHold()
                }
            },
            onFingerSteering: { steering in
                model.airMouse.setMotionPaused(steering)
                fingerGridEpoch += 1
                let epoch = fingerGridEpoch
                withAnimation(.easeOut(duration: steering ? 0.42 : 0.7)) {
                    fingerSteering = steering
                }
                if !steering {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                        guard epoch == fingerGridEpoch, !fingerSteering else { return }
                        fingerGridShift = .zero
                    }
                }
            },
            onFingerShift: { delta in
                // Follow the finger loosely so the dots drift with the slide.
                let follow: CGFloat = 0.58
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    fingerGridShift.width += delta.width * follow
                    fingerGridShift.height += delta.height * follow
                }
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func padGuidance(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> some View {
        previewColumn(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight) {
            guidanceContent(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func editableSpeechPreview(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> some View {
        if speechPreviewEditable {
            previewColumn(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight) {
                VStack(spacing: 14) {
                    speechPreview(
                        isEditable: true,
                        maxHeight: previewTextHeight(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight)
                    )
                    clearPreviewButton
                }
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: PreviewEditFrameKey.self,
                            value: proxy.frame(in: .named(Self.canvasSpace))
                        )
                    }
                }
                .reportPreviewBottom(in: Self.canvasSpace)
            }
        }
    }

    private func previewColumn<Content: View>(
        frames: [RailID: CGRect],
        canvas: CGSize,
        keyboardHeight: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let centerX = screenCenter(in: canvas).x
        let clear = previewSideClearance(frames: frames, canvas: canvas)
        let top = previewTopInset(canvas: canvas, keyboardHeight: keyboardHeight)
        let bottom = previewBottomLimit(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight)
        // Keep the preview on the screen center, and no wider than the open space beside the side bars.
        let half = min(centerX - clear.left, canvas.width - clear.right - centerX)
        let width = max(72, half * 2)
        return content()
            .padding(.top, top)
            .frame(width: width, height: max(28, bottom), alignment: .top)
            .clipped()
            .offset(x: centerX - canvas.width / 2)
    }

    /// Clearance from each screen edge to the nearest side bar, so the preview can stay centered between them.
    private func previewSideClearance(frames: [RailID: CGRect], canvas: CGSize) -> (left: CGFloat, right: CGFloat) {
        let railGap: CGFloat = 8
        var left: CGFloat = 28
        var right: CGFloat = 28
        for frame in frames.values where frame.width > 1 && frame.height > 1 {
            if frame.height >= frame.width, frame.minX < canvas.width * 0.28 {
                left = max(left, frame.maxX + railGap)
            }
            if frame.height >= frame.width, frame.maxX > canvas.width * 0.72 {
                right = max(right, canvas.width - frame.minX + railGap)
            }
        }
        return (left, right)
    }

    private func previewTopInset(canvas: CGSize, keyboardHeight: CGFloat) -> CGFloat {
        if keyboardHeight > 1 {
            return isLandscape ? 10 : 18
        }
        return isLandscape ? 24 : max(56, canvas.height * 0.12)
    }

    private func previewTextHeight(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> CGFloat {
        let above = previewChromeAbove
        let below = previewChromeBelow + (previewShowsHint(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight) ? 78 : 0)
        let top = previewTopInset(canvas: canvas, keyboardHeight: keyboardHeight) + above + 28
        return max(28, previewBottomLimit(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight) - top - below)
    }

    /// The Insert/Replace label sits above the preview text.
    private var previewChromeAbove: CGFloat {
        speakHasMode || model.voice.previewIsSent ? 28 : 0
    }

    /// Clear sits under the preview text.
    private var previewChromeBelow: CGFloat {
        speechPreviewEditable ? 50 : 0
    }

    /// Clear stays under the preview. Hold to point stays on screen when that space fits.
    private func previewShowsHint(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> Bool {
        guard keyboardHeight > 1, isLandscape else { return true }
        let available = previewBottomLimit(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight)
            - previewTopInset(canvas: canvas, keyboardHeight: keyboardHeight)
        let reserved = previewChromeAbove + previewChromeBelow + 36
        return available - reserved >= 52
    }

    /// Bottom bars and the keyboard set the preview floor. Side rails stay out of that measurement.
    private func previewBottomLimit(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> CGFloat {
        var bottom = canvas.height - max(0, keyboardHeight) - 16
        for frame in frames.values where frame.width > frame.height {
            bottom = min(bottom, frame.minY - 14)
        }
        return bottom
    }

    @ViewBuilder
    private func guidanceContent(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> some View {
        if sendingPhoto {
            VStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.system(size: 22, weight: .medium))
                Text("Sending photo…")
                    .font(ThemeFont.body(15))
            }
            .foregroundStyle(Theme.secondary)
        } else if showsSpeechOverlay {
            VStack(spacing: 14) {
                if !speechPreviewEditable {
                    speechPreview(
                        isEditable: false,
                        maxHeight: previewTextHeight(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight)
                    )
                    .reportPreviewBottom(in: Self.canvasSpace)
                }
            }
        } else if !remoteConnected {
            VStack(spacing: 8) {
                Text("Air Mouse")
                    .font(ThemeFont.display(26))
                Text(idleHint)
                    .font(ThemeFont.body(15))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var showsCenteredHoldHint: Bool {
        remoteConnected && !sendingPhoto && !showsSpeechOverlay
    }

    /// Idle pointing stays centered. A visible preview keeps that same center until the text needs the room.
    private func showsHoldHint(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> Bool {
        if showsCenteredHoldHint { return true }
        guard showsSpeechOverlay, !sendingPhoto else { return false }
        return previewShowsHint(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight)
    }

    private var clearPreviewButton: some View {
        Button {
            clearTextPreview()
        } label: {
            Text("Clear")
                .font(ThemeFont.body(15))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background {
                    Capsule()
                        .fill(Theme.surfaceRaised)
                }
                .overlay {
                    Capsule()
                        .stroke(Theme.hairline, lineWidth: 0.8)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear preview")
    }

    /// Words appearing can ease the preview. Clearing drops the text, the mode label, and Clear together.
    private var previewTextAnimation: Animation? {
        model.voice.transcript.isEmpty ? nil : .easeInOut(duration: 0.38)
    }

    private func clearTextPreview() {
        dismissPreviewKeyboard()
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            speakHasMode = false
            speakSelecting = false
            model.voice.dismissSentPreview()
        }
        Haptics.tick()
    }

    /// Screen center in the canvas. Portrait and landscape use the same point, so rotation does not slide the hint.
    private func screenCenter(in canvas: CGSize) -> CGPoint {
        guard canvasWindowFrame.width > 1, canvas.width > 1 else {
            return CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        }
        let screen = UIScreen.main.bounds
        return CGPoint(
            x: screen.midX - canvasWindowFrame.minX,
            y: screen.midY - canvasWindowFrame.minY
        )
    }

    /// The guide stays on the screen center. A tall preview or the keyboard can nudge it so it stays visible.
    private func holdHintPoint(frames: [RailID: CGRect], canvas: CGSize, keyboardHeight: CGFloat) -> CGPoint {
        let screen = screenCenter(in: canvas)
        let bottom = previewBottomLimit(frames: frames, canvas: canvas, keyboardHeight: keyboardHeight)
        let hintHalf: CGFloat = 26
        var y = screen.y
        if y > bottom - hintHalf {
            let top: CGFloat = 8
            y = (top + max(bottom, top + 28)) / 2
        }
        guard showsSpeechOverlay, previewContentBottom > 1 else {
            return CGPoint(x: screen.x, y: y)
        }
        let gap: CGFloat = 18
        let lowest = bottom - hintHalf - 4
        let pushed = previewContentBottom + gap + hintHalf
        // Stay on the screen center until the preview is long enough to reach it.
        return CGPoint(x: screen.x, y: min(lowest, max(y, pushed)))
    }

    private var holdToPointHint: some View {
        VStack(spacing: 6) {
            Image(systemName: "hand.point.up")
                .font(.system(size: 22, weight: .medium))
            Text(holdHintTitle)
                .font(ThemeFont.body(15))
        }
        .foregroundStyle(Theme.secondary)
        .allowsHitTesting(false)
    }

    private var holdHintTitle: String {
        model.airMouse.isClutching ? "Pointing" : "Tap and hold to point"
    }

    /// Portrait caps the pair at the bottom control bar. Landscape keeps the full name.
    private func portraitPairLimit(frames: [RailID: CGRect]) -> CGFloat? {
        guard !isLandscape, let speak = frames[.speak], speak.width > speak.height, speak.width > 20 else {
            return nil
        }
        let titles = idleSpeakControlTitles
        let count = max(titles.count, 1)
        let centers = slotCenters(in: speak, count: count, horizontal: true)
        let slot = slotLength(span: speak.width, count: count)
        let side = portraitSpeakSide(estimated: min(slot, speak.height - 8))
        guard let first = centers.first, let last = centers.last else { return speak.width }
        return (last.x + side / 2) - (first.x - side / 2)
    }

    /// The switcher matches Search, sits immediately to its left, and the pair is centered together.
    /// In portrait, a long computer name truncates so the pair stays within the bottom control bar.
    private func pairedSearchControls(
        anchor: CGRect,
        canvas: CGSize,
        maxPairWidth: CGFloat?,
        frames: [RailID: CGRect] = [:]
    ) -> (search: CGRect, switcher: CGRect) {
        let height = anchor.height
        let many = model.settings.savedComputers.count > 1
        let arrows: CGFloat = many ? height * 2 : 0
        let nameWidth = controlLabelWidth(model.activeMachineName, size: 13)
        let ideal = max(height * 2, nameWidth + arrows + 20)
        let gap: CGFloat = 8
        let margin: CGFloat = 12
        let room = min(anchor.midX - margin, canvas.width - margin - anchor.midX)
        var maxSwitcher = max(height * 2, room * 2 - gap - anchor.width)
        if let maxPairWidth {
            maxSwitcher = min(maxSwitcher, max(height * 2, maxPairWidth - gap - anchor.width))
        }
        let width = min(ideal, maxSwitcher)
        let labelsVisible = showControlLabels && !showsFocusCarousel
        let computerLabel = labelsVisible && isLandscape ? controlLabelWidth("Computer") : 0
        let between = computerLabel > 0 ? gap + computerLabel + gap : gap
        let groupWidth = width + between + anchor.width
        let groupX = anchor.midX - groupWidth / 2
        var switcher = CGRect(x: groupX, y: anchor.midY - height / 2, width: width, height: height)
        var search = CGRect(x: switcher.maxX + between, y: anchor.minY, width: anchor.width, height: anchor.height)
        if labelsVisible, !isLandscape, let utilities = frames[.utilities], utilities.height > 20 {
            let overlaps = switcher.maxY > utilities.minY && switcher.minY < utilities.maxY
            if overlaps {
                let onLeft = utilities.midX < canvas.width / 2
                let labelWidth = max(controlLabelWidth("Photo"), controlLabelWidth("Hand"))
                let clearX = onLeft ? utilities.maxX + 8 + labelWidth + 8 : utilities.minX - 8 - labelWidth - 8
                let shift: CGFloat
                if onLeft, switcher.minX < clearX {
                    shift = clearX - switcher.minX
                } else if !onLeft, switcher.maxX > clearX {
                    shift = clearX - switcher.maxX
                } else {
                    shift = 0
                }
                if abs(shift) > 0.5 {
                    let searchRise = (controlLabelWidth("Search", size: 12) + 16) * 0.72
                    let maxShift = max(0, canvas.width - 12 - searchRise - search.maxX)
                    let minShift = min(0, 12 - switcher.minX)
                    let applied = min(max(shift, minShift), maxShift)
                    switcher.origin.x += applied
                    search.origin.x += applied
                }
            }
        }
        return (search, switcher)
    }

    private func machineSwitcher(frame: CGRect) -> some View {
        let many = model.settings.savedComputers.count > 1
        return HStack(spacing: 0) {
            if many {
                Button {
                    model.selectAdjacentComputer(step: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: frame.height, height: frame.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous computer")
            }
            Text(model.activeMachineName)
                .font(ThemeFont.body(13))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Controlling \(model.activeMachineName)")
            if many {
                Button {
                    model.selectAdjacentComputer(step: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: frame.height, height: frame.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next computer")
            }
        }
        .foregroundStyle(Theme.text)
        .frame(width: frame.width, height: frame.height)
        .background(Capsule().fill(Theme.surfaceRaised))
        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.8))
    }

    private func speechPreview(isEditable: Bool, maxHeight: CGFloat) -> some View {
        SpeechPadOverlay(
            transcript: Binding(
                get: { model.voice.transcript },
                set: { model.voice.transcript = $0 }
            ),
            isListening: model.voice.isListening || model.voice.isHolding,
            mode: model.voice.previewIsSent ? model.voice.previewMode : speakMode,
            showsMode: speakHasMode || model.voice.previewIsSent,
            isEditable: isEditable,
            maxHeight: maxHeight,
            yieldFocus: showKeyboard,
            onSubmit: sendEnter
        )
        .id(isLandscape)
    }

    private func sendPickedPhoto(_ item: PhotosPickerItem) async {
        sendingPhoto = true
        defer {
            sendingPhoto = false
            photoItem = nil
        }
        guard
            let data = try? await item.loadTransferable(type: Data.self),
            let image = UIImage(data: data)
        else {
            return
        }
        model.keyboard.sendPhoto(image)
    }

    private func swapHandedness() {
        model.settings.rightHanded.toggle()
        Haptics.change()
    }

    private func toggleAppSwitcher() {
        guard remoteConnected, !switcherTransitioning else { return }
        if speakHolding || model.voice.isHolding || model.voice.isListening { return }
        showHistoryMenu = false
        beginSwitcherTransition(to: !showAppSwitcher)
    }

    private func closeAppSwitcher() {
        guard showAppSwitcher, !switcherTransitioning else { return }
        beginSwitcherTransition(to: false)
    }

    private func beginSwitcherTransition(to showing: Bool) {
        guard showAppSwitcher != showing else { return }
        switcherTransitionID += 1
        let id = switcherTransitionID
        switcherTransitioning = true
        Task { @MainActor in
            withAnimation(.easeIn(duration: 0.11)) {
                switcherFade = 1
            }
            try? await Task.sleep(for: .milliseconds(110))
            guard switcherTransitionID == id else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                showAppSwitcher = showing
            }
            withAnimation(.easeOut(duration: 0.11)) {
                switcherFade = 0
            }
            try? await Task.sleep(for: .milliseconds(110))
            guard switcherTransitionID == id else { return }
            switcherTransitioning = false
        }
    }

    private func snapAppSwitcherClosed() {
        switcherTransitionID += 1
        switcherTransitioning = false
        switcherFade = 0
        showAppSwitcher = false
    }

    private func sendEnter() {
        if model.voice.previewIsSent {
            sendPreview()
            return
        }
        pressEnter()
    }

    private func updateSpeakFollow(_ update: SpeakFollowUpdate) {
        switch update {
        case .began(let follow):
            speakReturnID += 1
            speakFollow = follow
            speakLift = 0
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                speakLift = 1
            }
        case .moved(let finger):
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                speakFollow?.fingerWindow = finger
            }
        case .ended(let onSettled):
            speakReturnID += 1
            let token = speakReturnID
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86), completionCriteria: .removed) {
                speakLift = 0
            } completion: {
                guard speakReturnID == token else { return }
                speakFollow = nil
                speakLift = 0
                onSettled()
            }
        }
    }

    private func sendPreview() {
        let trimmed = model.voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if model.voice.previewIsSent { dismissPreviewKeyboard() }
        let committed = model.voice.commitPreview()
        guard committed || trimmed.isEmpty else { return }
        // Clear writes local state, so the preview disappears on that tap. Send has to
        // refresh the same way or the sent text can stay up until a later redraw.
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            speakHasMode = false
            speakSelecting = false
        }
    }

    private func dismissPreviewKeyboard() {
        SpeechPadOverlay.dismissActiveEditor()
        guard !showKeyboard else { return }
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows where w.isKeyWindow { w.endEditing(true) }
        }
    }

    private func pressEnter() {
        model.keyboard.enter()
    }

    private func sendPhoto(_ image: UIImage) {
        Task {
            sendingPhoto = true
            model.keyboard.sendPhoto(image)
            sendingPhoto = false
        }
    }

    private var statusColor: Color {
        switch model.connection.state {
        case .connected: return Theme.connected
        case .connecting, .authenticating, .reconnecting: return Theme.warning
        case .disconnected: return Theme.secondary
        }
    }

    private var idleHint: String {
        switch model.connection.state {
        case .disconnected:
            return "Tap the status to connect"
        case .reconnecting:
            return "Waiting for the computer…"
        default:
            return "Establishing a link…"
        }
    }
}

/// Quiet dots behind the controls while a finger is steering the pointer.
private struct FingerSteerGrid: View {
    var shift: CGSize = .zero

    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 28
            let radius: CGFloat = 1.2
            let dot = GraphicsContext.Shading.color(Theme.text.opacity(0.18))
            var x = wrapped(spacing / 2 + shift.width, spacing: spacing) - spacing
            while x < size.width + spacing {
                var y = wrapped(spacing / 2 + shift.height, spacing: spacing) - spacing
                while y < size.height + spacing {
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: dot)
                    y += spacing
                }
                x += spacing
            }
            // Heavy edge falloff so the grid stays readable in the middle and drops away at the rim.
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: Theme.background.opacity(0.12), location: 0.32),
                        .init(color: Theme.background.opacity(0.62), location: 0.62),
                        .init(color: Theme.background.opacity(0.94), location: 1)
                    ]),
                    center: center,
                    startRadius: 0,
                    endRadius: hypot(size.width, size.height) / 2
                )
            )
        }
    }

    /// Keeps a repeating grid aligned when the shift is larger than one cell, including negative travel.
    private func wrapped(_ value: CGFloat, spacing: CGFloat) -> CGFloat {
        let remainder = value.truncatingRemainder(dividingBy: spacing)
        return remainder >= 0 ? remainder : remainder + spacing
    }
}

private enum HelpLabels {
    static let fade = Animation.easeOut(duration: 0.2)
    static let move = Animation.easeInOut(duration: 0.32)
    /// Wait until the ease-in-out slide has covered most of its distance.
    static let settle: TimeInterval = 0.24
}

/// Reports the finger the moment it lands, so the bars can start moving immediately.
private struct HelpHoldSurface: UIViewRepresentable {
    var onPressing: (Bool) -> Void

    func makeUIView(context: Context) -> HelpHoldView {
        let view = HelpHoldView()
        view.onPressing = onPressing
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ uiView: HelpHoldView, context: Context) {
        uiView.onPressing = onPressing
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: HelpHoldView, context: Context) -> CGSize {
        CGSize(width: proposal.width ?? 36, height: proposal.height ?? 36)
    }

    final class HelpHoldView: UIView {
        var onPressing: ((Bool) -> Void)?
        private var down = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard !down else { return }
            down = true
            onPressing?(true)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            finish()
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            finish()
        }

        private func finish() {
            guard down else { return }
            down = false
            onPressing?(false)
        }
    }
}

private struct ControlCallout: Identifiable, Equatable {
    enum Style: Equatable {
        /// Text starts at the anchor and reads to the right.
        case trailing
        /// Text ends at the anchor and reads to the left.
        case leading
        /// Chart-style label above a bottom button, leaning up to the right.
        case diagonal
        /// Name centered above the computer switcher.
        case above
    }

    var id: String
    var title: String
    var anchor: CGPoint
    var style: Style
}

private struct ControlCalloutLabel: View {
    var callout: ControlCallout

    var body: some View {
        label
            .shadow(color: Theme.shadow, radius: 2, y: 1)
            .offset(x: callout.anchor.x, y: callout.anchor.y)
            .animation(HelpLabels.move, value: callout.anchor)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var label: some View {
        switch callout.style {
        case .trailing:
            Text(callout.title)
                .font(ThemeFont.body(13))
                .foregroundStyle(Theme.text)
                .fixedSize()
                .frame(width: 0, height: 0, alignment: .leading)
        case .leading:
            Text(callout.title)
                .font(ThemeFont.body(13))
                .foregroundStyle(Theme.text)
                .fixedSize()
                .frame(width: 0, height: 0, alignment: .trailing)
        case .diagonal:
            Text(callout.title)
                .font(ThemeFont.body(12))
                .foregroundStyle(Theme.text)
                .fixedSize()
                .rotationEffect(.degrees(-45), anchor: .bottomLeading)
                .frame(width: 0, height: 0, alignment: .bottomLeading)
        case .above:
            Text(callout.title)
                .font(ThemeFont.body(13))
                .foregroundStyle(Theme.text)
                .fixedSize()
                .frame(width: 0, height: 0, alignment: .bottom)
        }
    }
}

private struct RightClickMouseGlyph: View {
    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 0.8
            let rect = CGRect(
                x: inset,
                y: inset,
                width: size.width - inset * 2,
                height: size.height - inset * 2
            )
            let radius = rect.width * 0.48
            let body = Path(roundedRect: rect, cornerRadius: radius)
            let buttonBottom = rect.minY + rect.height * 0.42
            let midX = rect.midX
            let rightButton = Path(CGRect(
                x: midX,
                y: rect.minY,
                width: rect.maxX - midX,
                height: buttonBottom - rect.minY
            ))

            context.drawLayer { layer in
                layer.clip(to: body)
                layer.fill(rightButton, with: .foreground)
            }
            context.stroke(body, with: .foreground, lineWidth: 1.35)

            var split = Path()
            split.move(to: CGPoint(x: midX, y: rect.minY + 1.1))
            split.addLine(to: CGPoint(x: midX, y: buttonBottom))
            split.move(to: CGPoint(x: rect.minX + 1.1, y: buttonBottom))
            split.addLine(to: CGPoint(x: rect.maxX - 1.1, y: buttonBottom))
            context.stroke(split, with: .foreground, style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
        }
        .frame(width: 15, height: 18)
        .accessibilityHidden(true)
    }
}

private struct PadScrollBar: View {
    var onScroll: (CGFloat) -> Void
    var showsChrome = true

    @State private var originY: CGFloat?
    @State private var slide: CGFloat = 0
    @State private var hapticBand: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                VStack {
                    Image(systemName: "chevron.up")
                    Spacer()
                    Image(systemName: "chevron.down")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .padding(.vertical, 10)
                .opacity(originY == nil ? 1 : 0.45)
                .allowsHitTesting(false)

                GeometryReader { geo in
                    let travel = max(geo.size.height / 2 - 18, 1)
                    Capsule()
                        .fill(originY == nil ? Theme.surfaceRaised : Theme.text.opacity(0.92))
                        .frame(width: 18, height: 8)
                        .shadow(color: Theme.text.opacity(originY == nil ? 0 : 0.4), radius: 7)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2 + slide * travel)
                        .animation(originY == nil ? .easeOut(duration: 0.2) : nil, value: slide)
                }
                .allowsHitTesting(false)

                ScrollDragSurface(
                    onBegan: {
                        Haptics.prepare()
                    },
                    onMoved: { y, _, height in
                        if originY == nil {
                            originY = y
                        }
                        let travel = max(height / 2 - 18, 1)
                        let next = ((y - (originY ?? y)) / travel).clamped(to: -1...1)
                        slide = next
                        tickIfNeeded(next)
                        let speed = ScrollResistance.speed(normalized: next)
                        if speed != 0 {
                            onScroll(speed)
                        }
                    },
                    onEnded: {
                        originY = nil
                        hapticBand = 0
                        withAnimation(.easeOut(duration: 0.2)) {
                            slide = 0
                        }
                    }
                )
            }
        }
        .frame(width: RailLayout.cell)
        .frame(maxHeight: .infinity)
        .modifier(OptionalGlassCapsule(enabled: showsChrome))
    }

    private func tickIfNeeded(_ next: CGFloat) {
        let band = (next * 5).rounded()
        guard band != hapticBand else { return }
        hapticBand = band
        guard abs(next) > 0.06 else { return }
        Haptics.tick()
    }
}

private struct RailClip: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.clipped()
        } else {
            content
        }
    }
}

private struct OptionalGlassCapsule: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.glassCapsule()
        } else {
            content
        }
    }
}

private enum ScrollResistance {
    static func speed(normalized: CGFloat) -> CGFloat {
        let dead: CGFloat = 0.05
        let distance = abs(normalized)
        guard distance > dead else { return 0 }
        let t = min(1, (distance - dead) / (1 - dead))
        // Shallow through the middle of the bar, then a sharp rise at either end.
        let curved = t * t * (0.22 + 0.78 * t * t)
        return (normalized > 0 ? 1 : -1) * curved * 55
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

/// Canvas window frame, so the held speak circle can sit on the finger in screen space.
private struct CanvasWindowFrameReader: UIViewRepresentable {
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

private struct PreviewEditFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

private struct PreviewBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private extension View {
    /// Bottom edge of the preview block, in the remote canvas, so the hold hint can step down under tall text.
    func reportPreviewBottom(in space: String) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: PreviewBottomKey.self,
                    value: proxy.frame(in: .named(space)).maxY
                )
            }
        }
    }
}
