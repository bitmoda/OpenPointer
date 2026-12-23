import AppKit
import CoreImage
import CoreMedia
import CoreVideo
import ScreenCaptureKit

/// A circular magnifier that follows the pointer while the phone holds zoom.
/// One window per display, because macOS will not paint a single window across screens.
@MainActor
final class ScreenLens {
    private let diameter: CGFloat = 720
    private var magnification: CGFloat = 2.4
    private var panels: [CGDirectDisplayID: LensPanel] = [:]
    private var lensViews: [CGDirectDisplayID: LensView] = [:]
    private var followTask: Task<Void, Never>?
    private var onDenied: ((String) -> Void)?
    private var streams: [CGDirectDisplayID: SCStream] = [:]
    private var streamOutputs: [CGDirectDisplayID: LensStreamOutput] = [:]
    private var frames: [CGDirectDisplayID: CGImage] = [:]
    private var scales: [CGDirectDisplayID: CGFloat] = [:]
    private var startingDisplays: Set<CGDirectDisplayID> = []
    private var streamRetryAt: [CGDirectDisplayID: Date] = [:]
    /// Bumped on hide so an in-flight capture start cannot attach to the next zoom.
    private var captureEpoch = 0

    func set(on: Bool, amount: Double, onDenied: @escaping (String) -> Void) {
        self.onDenied = onDenied
        if on {
            magnification = Self.magnification(for: amount)
            show()
        } else {
            hide()
        }
    }

    func hide() {
        captureEpoch += 1
        followTask?.cancel()
        followTask = nil
        stopAllStreams()
        for panel in panels.values {
            panel.orderOut(nil)
        }
        panels.removeAll()
        lensViews.removeAll()
        frames.removeAll()
        scales.removeAll()
    }

    private func show() {
        if !CGPreflightScreenCaptureAccess(), !CGRequestScreenCaptureAccess() {
            onDenied?("Allow Screen Recording so the zoom lens can see the screen.")
            return
        }
        placePanels()
        refreshCrop()
        guard followTask == nil else { return }
        followTask = Task { [weak self] in
            await self?.followLoop()
        }
    }

    private func followLoop() async {
        while !Task.isCancelled {
            placePanels()
            await ensureStreams()
            refreshCrop()
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func circleFrame(around mouse: NSPoint) -> NSRect {
        NSRect(
            x: mouse.x - diameter / 2,
            y: mouse.y - diameter / 2,
            width: diameter,
            height: diameter
        )
    }

    private func placePanels() {
        let mouse = NSEvent.mouseLocation
        let circle = circleFrame(around: mouse)
        var seen = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            guard let id = Self.displayID(of: screen) else { continue }
            let slice = circle.intersection(screen.frame)
            guard !slice.isNull, slice.width >= 1, slice.height >= 1 else { continue }
            seen.insert(id)
            let panel = panels[id] ?? makePanel(for: id)
            panels[id] = panel
            if panel.frame != slice {
                panel.setFrame(slice, display: true)
            }
            if let view = lensViews[id] {
                view.frame = NSRect(origin: .zero, size: slice.size)
                view.circleRect = NSRect(
                    x: circle.minX - slice.minX,
                    y: circle.minY - slice.minY,
                    width: diameter,
                    height: diameter
                )
                view.syncScale(screen.backingScaleFactor)
            }
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        }
        for id in panels.keys where !seen.contains(id) {
            panels[id]?.orderOut(nil)
        }
    }

    private func makePanel(for id: CGDirectDisplayID) -> LensPanel {
        let panel = LensPanel(
            contentRect: NSRect(x: 0, y: 0, width: diameter, height: diameter),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        let view = LensView(frame: NSRect(x: 0, y: 0, width: diameter, height: diameter))
        panel.contentView = view
        lensViews[id] = view
        return panel
    }

    private func ensureStreams() async {
        let mouse = NSEvent.mouseLocation
        let circle = circleFrame(around: mouse)
        let needed = NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, NSScreen)? in
            guard let id = Self.displayID(of: screen) else { return nil }
            let slice = circle.intersection(screen.frame)
            guard !slice.isNull, slice.width >= 1, slice.height >= 1 else { return nil }
            return (id, screen)
        }
        let neededIDs = Set(needed.map(\.0))
        for id in streams.keys where !neededIDs.contains(id) {
            stopStream(id)
        }
        for (id, _) in needed {
            await ensureStream(for: id)
        }
    }

    private func ensureStream(for displayID: CGDirectDisplayID) async {
        if streams[displayID] != nil { return }
        if startingDisplays.contains(displayID) { return }
        if let retry = streamRetryAt[displayID], Date() < retry { return }
        let epoch = captureEpoch
        startingDisplays.insert(displayID)
        defer {
            if captureEpoch == epoch {
                startingDisplays.remove(displayID)
            }
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard captureEpoch == epoch else { return }
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return }
            // A window ordered front a moment ago is often missing from the first
            // shareable list. Starting capture with an empty exclusion lets the lens
            // photograph itself, and each frame magnifies the previous one.
            guard let filter = Self.captureFilter(
                content: content,
                display: display,
                panels: Array(panels.values),
                diameter: diameter
            ) else {
                return
            }
            stopStream(displayID)
            let scale = CGFloat(filter.pointPixelScale)
            let config = SCStreamConfiguration()
            // Capture the whole display at native pixels, then crop. A sourceRect
            // capture is often soft, and stretching that patch is what made the lens look blurry.
            config.width = max(1, Int((filter.contentRect.width * scale).rounded()))
            config.height = max(1, Int((filter.contentRect.height * scale).rounded()))
            config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
            config.queueDepth = 3
            config.showsCursor = false
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.captureResolution = .best
            config.scalesToFit = false
            let output = LensStreamOutput { [weak self] image in
                Task { @MainActor in
                    guard let self, self.captureEpoch == epoch else { return }
                    self.frames[displayID] = image
                }
            }
            let stream = SCStream(filter: filter, configuration: config, delegate: nil)
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: DispatchQueue(label: "app.openpointer.lens.\(displayID)"))
            try await stream.startCapture()
            guard captureEpoch == epoch, !Task.isCancelled else {
                try? await stream.stopCapture()
                return
            }
            streams[displayID] = stream
            streamOutputs[displayID] = output
            scales[displayID] = scale
        } catch {
            streamRetryAt[displayID] = Date().addingTimeInterval(0.5)
            // Keep the last frame. A missed capture should not drop the lens.
        }
    }

    private func refreshCrop() {
        let mouse = NSEvent.mouseLocation
        let side = diameter / magnification
        guard let image = compositeCrop(mouse: mouse, side: side) else { return }
        for view in lensViews.values {
            view.image = image
            view.needsDisplay = true
        }
    }

    /// Build the magnified square from every display the circle overlaps.
    private func compositeCrop(mouse: NSPoint, side: CGFloat) -> CGImage? {
        let mouseScreen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        let scale = mouseScreen.flatMap { Self.displayID(of: $0) }.flatMap { scales[$0] }
            ?? mouseScreen?.backingScaleFactor
            ?? 2
        let sidePx = max(2, Int((side * scale).rounded()))
        let crop = CGRect(
            x: mouse.x - side / 2,
            y: mouse.y - side / 2,
            width: side,
            height: side
        )
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: sidePx,
            height: sidePx,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: sidePx, height: sidePx))
        var drew = false
        for screen in NSScreen.screens {
            guard let id = Self.displayID(of: screen), let image = frames[id] else { continue }
            guard screen.frame.intersects(crop) else { continue }
            let dest = CGRect(
                x: (screen.frame.minX - crop.minX) * scale,
                y: (screen.frame.minY - crop.minY) * scale,
                width: screen.frame.width * scale,
                height: screen.frame.height * scale
            )
            context.draw(image, in: dest)
            drew = true
        }
        guard drew else { return nil }
        return context.makeImage()
    }

    private func stopStream(_ displayID: CGDirectDisplayID) {
        let stream = streams.removeValue(forKey: displayID)
        streamOutputs[displayID] = nil
        frames[displayID] = nil
        scales[displayID] = nil
        guard let stream else { return }
        Task {
            try? await stream.stopCapture()
        }
    }

    private func stopAllStreams() {
        for id in Array(streams.keys) {
            stopStream(id)
        }
        startingDisplays.removeAll()
        streamRetryAt.removeAll()
    }

    /// Amount 0 is the starting lens. Amount 1 is the closest zoom. The circle stays 720 points across.
    private static func magnification(for amount: Double) -> CGFloat {
        let held = min(max(amount, 0), 1)
        return 2.4 + CGFloat(held) * (4.8 - 2.4)
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Keep the lens out of its own capture. Prefer the lens windows. If those windows
    /// are not listed yet, exclude this app so the overlay still cannot feed back into itself.
    private static func captureFilter(
        content: SCShareableContent,
        display: SCDisplay,
        panels: [NSPanel],
        diameter: CGFloat
    ) -> SCContentFilter? {
        let lensIDs = Set(panels.map { CGWindowID($0.windowNumber) }.filter { $0 != 0 })
        let processID = ProcessInfo.processInfo.processIdentifier
        let lensWindows = content.windows.filter { window in
            if lensIDs.contains(window.windowID) { return true }
            guard window.owningApplication?.processID == processID else { return false }
            return window.frame.width <= diameter + 2 && window.frame.height <= diameter + 2
                && window.frame.width > 1 && window.frame.height > 1
        }
        if !lensWindows.isEmpty {
            return SCContentFilter(display: display, excludingWindows: lensWindows)
        }
        let ownApp = content.applications.filter { $0.processID == processID }
        guard !ownApp.isEmpty else { return nil }
        return SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: [])
    }
}

/// Borderless panel that stays where it is placed, including a slice against a display edge.
private final class LensPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

private final class LensStreamOutput: NSObject, SCStreamOutput {
    private let onFrame: (CGImage) -> Void
    private let context = CIContext(options: [.cacheIntermediates: false])

    init(onFrame: @escaping (CGImage) -> Void) {
        self.onFrame = onFrame
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer) else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let raw = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: raw),
           status != .complete {
            return
        }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = context.createCGImage(image, from: image.extent) else { return }
        onFrame(cgImage)
    }
}

private final class LensView: NSView {
    var image: CGImage?
    /// The full zoom circle in this view's coordinates. It can extend past the view
    /// when the circle crosses onto another display.
    var circleRect: NSRect = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.magnificationFilter = .linear
        layer?.minificationFilter = .linear
    }

    required init?(coder: NSCoder) {
        nil
    }

    func syncScale(_ scale: CGFloat) {
        layer?.contentsScale = scale
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let scale = window?.backingScaleFactor {
            syncScale(scale)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let circle = circleRect.isEmpty ? bounds : circleRect
        let rect = circle.insetBy(dx: 2, dy: 2)
        context.saveGState()
        context.addEllipse(in: rect)
        context.clip()
        context.interpolationQuality = .high
        NSGraphicsContext.current?.imageInterpolation = .high
        if let image {
            // The view is not flipped, and the capture is already upright in that space.
            context.draw(image, in: rect)
        } else {
            NSColor.black.withAlphaComponent(0.35).setFill()
            rect.fill()
        }
        context.restoreGState()
        NSColor.white.withAlphaComponent(0.92).setStroke()
        let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
        ring.lineWidth = 2
        ring.stroke()
        let aim = NSBezierPath(ovalIn: NSRect(x: circle.midX - 7, y: circle.midY - 7, width: 14, height: 14))
        aim.lineWidth = 1.5
        aim.stroke()
    }
}
