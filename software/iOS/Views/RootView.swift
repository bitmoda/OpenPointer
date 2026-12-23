import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var orientationCover = OrientationCoverState()

    var body: some View {
        Group {
            switch model.launchPhase {
            case .connecting:
                ConnectingSplashView(computerName: model.settings.savedComputer?.name)
            case .unavailable:
                UnavailableConnectView()
            case .remote:
                RemoteView()
                    .sheet(isPresented: $model.showConnect) {
                        ConnectView()
                            .environmentObject(model)
                            .presentationDragIndicator(.visible)
                    }
                    .sheet(isPresented: $model.showSettings) {
                        SettingsView()
                            .environmentObject(model)
                            .presentationDragIndicator(.visible)
                    }
                    .sheet(isPresented: $model.showCalibration) {
                        CalibrationView()
                            .environmentObject(model)
                            .presentationDetents([.medium])
                            .presentationDragIndicator(.visible)
                    }
                    .sheet(isPresented: $model.showPointingCalibration) {
                        PointingCalibrationView()
                            .environmentObject(model)
                            .presentationDragIndicator(.visible)
                            .interactiveDismissDisabled()
                    }
            }
        }
        .onAppear {
            Haptics.prepare()
            model.startAfterLaunch()
            model.touchMouse.onThreeFingerTap = {
                model.recenterAirMouse()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                model.handleInterruption()
            } else if phase == .active {
                model.startAfterLaunch()
                model.refreshInput()
            }
        }
        .environmentObject(orientationCover)
        .background {
            OrientationFadeHost(
                coverState: orientationCover,
                showsHoldHint: showsHoldHintDuringFade,
                holdHintTitle: remoteHoldHintTitle
            )
            .ignoresSafeArea()
        }
    }

    private var remoteHoldHintTitle: String {
        model.airMouse.isClutching ? "Pointing" : "Tap and hold to point"
    }

    /// The remote hint stays up through the fade. Sheets cover it, so they fade on their own.
    private var showsHoldHintDuringFade: Bool {
        model.launchPhase == .remote
            && model.connection.state.isActive
            && !model.showSettings
            && !model.showConnect
            && !model.showCalibration
            && !model.showPointingCalibration
    }
}

private struct UnavailableConnectView: View {
    @EnvironmentObject private var model: AppModel
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            if model.settings.savedComputers.isEmpty || scanning {
                PairScanView(onClose: { scanning = false }, onPaired: { scanning = false }, showsClose: scanning)
            } else {
                MachinesView(onScan: {
                    model.connection.beginPairScan()
                    scanning = true
                })
            }
        }
    }
}

/// True while the rotation cover is up, so the on-screen hint does not draw a second copy under it.
final class OrientationCoverState: ObservableObject {
    @Published var visible = false
}

/// Fades the whole screen to the current field while the interface rotates, then fades the new orientation in.
/// Tap and hold to point stays in the center of the screen, on top of that field.
private struct OrientationFadeHost: UIViewControllerRepresentable {
    var coverState: OrientationCoverState
    var showsHoldHint: Bool
    var holdHintTitle: String

    func makeUIViewController(context: Context) -> OrientationFadeController {
        OrientationFadeController()
    }

    func updateUIViewController(_ controller: OrientationFadeController, context: Context) {
        controller.coverState = coverState
        controller.showsHoldHint = showsHoldHint
        controller.holdHintTitle = holdHintTitle
    }
}

private final class OrientationFadeController: UIViewController {
    private let cover = UIView()
    private let holdHint = UIStackView()
    private let holdIcon = UIImageView()
    private let holdLabel = UILabel()
    var coverState: OrientationCoverState?
    var showsHoldHint = false
    var holdHintTitle = "Tap and hold to point" {
        didSet {
            holdLabel.text = holdHintTitle
            guard holdHint.superview != nil else { return }
            UIView.performWithoutAnimation {
                self.resizeHoldHint()
            }
        }
    }
    private var rotating = false
    private var coverHidden = true
    private var generation = 0
    private var hidingToken = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        applyChrome()
        cover.alpha = 0
        cover.isUserInteractionEnabled = true
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let symbol = UIImage.SymbolConfiguration(pointSize: 22, weight: .medium)
        holdIcon.image = UIImage(systemName: "hand.point.up", withConfiguration: symbol)
        holdIcon.contentMode = .scaleAspectFit
        holdLabel.font = Self.roundedFont(size: 15, weight: .medium)
        holdLabel.textAlignment = .center
        holdLabel.text = holdHintTitle
        holdHint.axis = .vertical
        holdHint.alignment = .center
        holdHint.spacing = 6
        holdHint.isUserInteractionEnabled = false
        holdHint.addArrangedSubview(holdIcon)
        holdHint.addArrangedSubview(holdLabel)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyChrome()
    }

    /// Resolve the cover against the current appearance, including a later system switch.
    private func applyChrome() {
        let traits = traitCollection
        cover.backgroundColor = Theme.backgroundUI.resolvedColor(with: traits)
        holdIcon.tintColor = Theme.secondaryUI.resolvedColor(with: traits)
        holdLabel.textColor = Theme.secondaryUI.resolvedColor(with: traits)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        guard let window = view.window else { return }
        generation += 1
        let token = generation
        rotating = true
        coverHidden = false
        fadeInReady = false
        transitionReady = false
        if cover.superview !== window {
            cover.frame = window.bounds
            window.addSubview(cover)
        }
        window.bringSubviewToFront(cover)
        cover.alpha = 0
        presentHoldHint(in: window)
        UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) { [cover] in
            cover.alpha = 1
        } completion: { [weak self] _ in
            self?.finishFadeIn(token)
        }
        coordinator.animate(alongsideTransition: { [weak self] _ in
            guard let self else { return }
            self.cover.frame = window.bounds
            window.bringSubviewToFront(self.cover)
            if self.holdHint.superview != nil {
                self.holdHint.center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
                window.bringSubviewToFront(self.holdHint)
            }
        }, completion: { [weak self] _ in
            guard let self, token == self.generation else { return }
            self.transitionReady = true
            if self.fadeInReady {
                self.fadeOut(token)
            }
        })
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, token == self.generation, self.cover.alpha > 0.01 else { return }
            self.fadeOut(token)
        }
    }

    private func presentHoldHint(in window: UIWindow) {
        guard showsHoldHint else {
            holdHint.removeFromSuperview()
            rotating = false
            coverState?.visible = false
            return
        }
        holdLabel.text = holdHintTitle
        let center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        if holdHint.superview !== window {
            window.addSubview(holdHint)
        }
        resizeHoldHint()
        holdHint.center = center
        holdHint.alpha = 1
        window.bringSubviewToFront(holdHint)
        coverState?.visible = true
    }

    private func resizeHoldHint() {
        let size = holdHint.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        guard size.width > 1, size.height > 1 else { return }
        holdHint.bounds.size = size
    }

    /// The layout copy comes back once the cover has cleared, already sitting on the screen center.
    private func handoffHintIfReady() {
        guard rotating, coverHidden else { return }
        let token = generation
        rotating = false
        coverState?.visible = false
        DispatchQueue.main.async { [weak self] in
            guard let self, token == self.generation, !self.rotating else { return }
            self.holdHint.removeFromSuperview()
        }
    }

    private static func roundedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    private var fadeInReady = false
    private var transitionReady = false

    private func finishFadeIn(_ token: Int) {
        guard token == generation else { return }
        fadeInReady = true
        if transitionReady {
            fadeOut(token)
        }
    }

    private func fadeOut(_ token: Int) {
        guard token == generation, hidingToken != token else { return }
        hidingToken = token
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) { [cover] in
            cover.alpha = 0
        } completion: { [weak self] finished in
            guard let self, finished, token == self.generation, self.cover.alpha == 0 else { return }
            self.cover.removeFromSuperview()
            guard token == self.generation else { return }
            self.coverHidden = true
            self.handoffHintIfReady()
        }
    }
}
