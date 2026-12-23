import Foundation
import Network
import UIKit

@MainActor
final class ConnectionManager: ObservableObject {
    @Published private(set) var state: ConnectionState = .disconnected
    /// True while the phone is still trying to reach a saved computer.
    var isSeekingConnection: Bool { wantsConnection || background.values.contains(where: \.connected) }
    var aimSwitchingEnabled = true
    var onMachineSwitch: (() -> Void)?
    @Published private(set) var focusTargets: [FocusTarget] = []
    /// `macos`, `windows`, or `linux` when the companion reports it. Empty until then.
    @Published private(set) var computerPlatform = ""
    @Published var lastError: String?
    @Published private(set) var connectedComputerIds: Set<String> = []
    @Published private(set) var activeComputerId = ""
    /// True after a scanned pairing code connects. The scanner closes on this.
    @Published private(set) var pairConnectCompleted = false

    private let settings: SettingsStore
    private let client = WebSocketClient()
    private let bluetooth = BluetoothLink()
    private let linkFlag = BluetoothLinkFlag()
    private let pathMonitor = NWPathMonitor()
    private var wantsConnection = false
    private var reconnectTask: Task<Void, Never>?
    private var wifiWatch: Task<Void, Never>?
    private var authWatch: Task<Void, Never>?
    private var probeWatch: Task<Void, Never>?
    private var wifiProbeLoop: Task<Void, Never>?
    private var reconnectAttempt = 0
    private var pendingTarget: (host: String, port: Int, auth: String)?
    private var pendingComputerId = ""
    private var pendingPlatform = ""
    private var hostQueue: [String] = []
    private var hostCursor = 0
    private var probeCursor = 0
    private var provedReachable = false
    private var socketOpened = false
    private var wifiPathAvailable = false
    private var probingWifi = false
    private var bluetoothLive = false
    private let deviceName: String
    private var pendingFocusChoice: (identity: String, until: Date)?
    private var background: [String: BackgroundSession] = [:]
    private var routedBackground: BackgroundSession?
    private let routeFlag = BackgroundRouteFlag()
    private var parkedComputerId = ""
    private var primaryConnected = false
    private var primaryName = ""
    private var primaryPlatform = ""
    private var primaryFocus: [FocusTarget] = []
    /// True while this connection started from a scanned pairing code.
    private var pendingPair = false
    /// Computers this phone lost to another phone's scan. Background reconnect stays off until a new scan.
    private var rescanComputerIds: Set<String> = []
    private static let rescanMessage = "Another phone connected by scanning the pairing code. Scan the code to connect again."

    init(settings: SettingsStore) {
        self.settings = settings
        self.deviceName = UIDevice.current.name
        client.delegate = self
        bluetooth.delegate = self
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let wifi = Self.wifiAvailable(path)
            Task { @MainActor in
                self?.wifiPathChanged(wifi)
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.openpointer.path"))
        wifiPathAvailable = Self.wifiAvailable(pathMonitor.currentPath)
    }

    deinit {
        pathMonitor.cancel()
    }

    func beginPairScan() {
        pairConnectCompleted = false
    }

    func connect(ticket: PairingTicket) {
        pendingPair = true
        pairConnectCompleted = false
        let computerId = ticket.computerId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !computerId.isEmpty {
            rescanComputerIds = rescanComputerIds.filter { $0.caseInsensitiveCompare(computerId) != .orderedSame }
            background[computerId]?.allowReconnect()
        }
        connect(hosts: ticket.hosts, port: ticket.port, auth: ticket.code, computerId: ticket.computerId, platform: ticket.platform)
    }

    func clearError() {
        lastError = nil
    }

    private func connect(hosts: [String], port: Int, auth: String, computerId: String = "", platform: String = "") {
        var cleaned: [String] = []
        var resolvedPort = port
        for host in hosts {
            let parsed = Self.sanitize(host: host, port: port)
            guard !parsed.host.isEmpty, (1...65535).contains(parsed.port) else { continue }
            if cleaned.isEmpty { resolvedPort = parsed.port }
            if !cleaned.contains(parsed.host) {
                cleaned.append(parsed.host)
            }
        }
        let computerId = computerId.trimmingCharacters(in: .whitespacesAndNewlines)
        parkPrimary(except: computerId)
        primaryConnected = false
        guard let first = cleaned.first ?? (computerId.isEmpty ? nil : "") else {
            lastError = "That pairing code has no computer address."
            state = .disconnected
            return
        }

        hostQueue = cleaned
        hostCursor = 0
        provedReachable = false
        wantsConnection = true
        reconnectTask?.cancel()
        wifiWatch?.cancel()
        stopWifiProbe()
        reconnectAttempt = 0
        lastError = nil
        pendingComputerId = computerId
        pendingPlatform = platform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        pendingTarget = (first, resolvedPort, auth)
        state = .connecting
        startPreferredTransport()
    }

    func connectToSavedComputer() {
        connectToSavedComputers()
    }

    func connectToSavedComputers() {
        guard let computer = settings.savedComputer else { return }
        connect(to: computer)
    }

    func connect(to computer: SavedComputer) {
        pendingPair = false
        var hosts = computer.hosts
        if !computer.host.isEmpty {
            hosts.removeAll { $0 == computer.host }
            hosts.insert(computer.host, at: 0)
        }
        settings.selectComputer(id: computer.computerId)
        activeComputerId = computer.computerId
        connect(hosts: hosts, port: computer.port, auth: computer.authToken, computerId: computer.computerId, platform: computer.platform)
    }

    func switchToComputer(_ computerId: String) {
        guard computerId != activeComputerId || !state.isActive else { return }
        let previous = activeComputerId
        defer {
            if activeComputerId != previous {
                onMachineSwitch?()
            }
        }
        if state.isActive {
            sendMouseUp(button: .left)
            sendMouseUp(button: .right)
            sendTapCancel()
            sendZoom(false)
        }
        settings.selectComputer(id: computerId)
        activeComputerId = computerId
        if pendingComputerId.caseInsensitiveCompare(computerId) == .orderedSame, primaryConnected {
            setRoutedBackground(nil)
            computerPlatform = primaryPlatform
            focusTargets = primaryFocus
            state = .connected(computerName: primaryName.isEmpty ? (settings.computer(id: computerId)?.name ?? "Computer") : primaryName)
            refreshConnectedIds()
            return
        }
        if let session = background[computerId], session.connected {
            setRoutedBackground(session)
            computerPlatform = session.platform
            focusTargets = session.focusTargets
            state = .connected(computerName: session.computerName)
            refreshConnectedIds()
            return
        }
        if let computer = settings.computer(id: computerId) {
            parkPrimary(except: computerId)
            connect(to: computer)
            refreshBackgroundSessions()
        }
    }

    func isConnected(to computerId: String) -> Bool {
        connectedComputerIds.contains(computerId)
    }

    func refreshAfterSavedComputersChanged() {
        refreshBackgroundSessions()
    }

    func disconnect() {
        if state.isActive {
            sendMouseUp(button: .left)
            sendMouseUp(button: .right)
            sendTapCancel()
            sendZoom(false)
        }
        wantsConnection = false
        reconnectTask?.cancel()
        reconnectTask = nil
        pendingTarget = nil
        hostQueue = []
        hostCursor = 0
        provedReachable = false
        socketOpened = false
        wifiWatch?.cancel()
        wifiWatch = nil
        authWatch?.cancel()
        authWatch = nil
        stopWifiProbe()
        client.disconnect(notify: false)
        bluetooth.disconnect(notify: false)
        setBluetoothActive(false)
        bluetoothLive = false
        primaryConnected = false
        stopBackgroundSessions()
        setRoutedBackground(nil)
        clearFocusTargets()
        connectedComputerIds = []
        state = .disconnected
    }

    func sendFocusTarget(_ target: FocusTarget) {
        guard state.isActive else { return }
        let token = target.identity
        guard !token.isEmpty else { return }
        markFocusCurrent(token)
        sendLine(ProtocolCodec.focusTarget(id: token), fast: false)
    }

    func markFocusCurrent(_ identity: String) {
        pendingFocusChoice = (identity, Date().addingTimeInterval(2))
        var items = focusTargets.map { item in
            var next = item
            next.isCurrent = next.identity == identity || next.id == identity
            return next
        }
        if let index = items.firstIndex(where: { $0.isCurrent }) {
            let chosen = items.remove(at: index)
            items.insert(chosen, at: 0)
        }
        focusTargets = items
    }

    /// Keep the order already on the phone. A newly frontmost app moves to the front,
    /// and a later list from the computer does not put the last choice back where it was.
    private func storeFocusTargets(_ incoming: [FocusTarget]) {
        var items = incoming
        if let pending = pendingFocusChoice {
            let matchesPending: (FocusTarget) -> Bool = { $0.identity == pending.identity || $0.id == pending.identity }
            let confirmed = items.contains { $0.isCurrent && matchesPending($0) }
            if confirmed || pending.until <= Date() || !items.contains(where: matchesPending) {
                pendingFocusChoice = nil
            } else {
                items = items.map { item in
                    var next = item
                    next.isCurrent = matchesPending(item)
                    return next
                }
            }
        }
        let previousCurrent = focusTargets.first(where: \.isCurrent)?.identity
        let incomingCurrent = items.first(where: \.isCurrent)?.identity
        var remaining = items
        var ordered: [FocusTarget] = []
        for old in focusTargets {
            guard let index = remaining.firstIndex(where: { $0.identity == old.identity }) else { continue }
            ordered.append(remaining.remove(at: index))
        }
        ordered.append(contentsOf: remaining)
        if let incomingCurrent, incomingCurrent != previousCurrent,
           let index = ordered.firstIndex(where: { $0.identity == incomingCurrent }), index != 0 {
            ordered.insert(ordered.remove(at: index), at: 0)
        }
        focusTargets = ordered
    }

    private func clearFocusTargets() {
        pendingFocusChoice = nil
        focusTargets = []
    }

    nonisolated func sendMouseMove(dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite else { return }
        sendLine(ProtocolCodec.mouseMove(dx: dx, dy: dy), fast: true)
    }

    nonisolated func sendTapAnchor() {
        sendLine(ProtocolCodec.tapAnchor(), fast: true)
    }

    nonisolated func sendTapRestore() {
        sendLine(ProtocolCodec.tapRestore(), fast: true)
    }

    nonisolated func sendTapCancel() {
        sendLine(ProtocolCodec.tapCancel(), fast: true)
    }

    func sendMouseClick(button: MouseButtonName, count: Int = 1) {
        guard state.isActive else { return }
        sendLine(ProtocolCodec.mouseClick(button: button, count: count), fast: false)
    }

    func sendMouseDown(button: MouseButtonName) {
        guard state.isActive else { return }
        sendLine(ProtocolCodec.mouseDown(button: button), fast: false)
    }

    func sendMouseUp(button: MouseButtonName) {
        guard state.isActive else { return }
        sendLine(ProtocolCodec.mouseUp(button: button), fast: false)
    }

    nonisolated func sendScroll(dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite else { return }
        sendLine(ProtocolCodec.scroll(dx: dx, dy: dy), fast: true)
    }

    @discardableResult
    func sendText(_ text: String, mode: TextInsertMode = .type) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state.isActive, !trimmed.isEmpty else { return false }
        sendLine(ProtocolCodec.text(trimmed, mode: mode), fast: false)
        return true
    }

    @discardableResult
    func sendTypedText(_ text: String) -> Bool {
        guard state.isActive, !text.isEmpty else { return false }
        sendLine(ProtocolCodec.text(text), fast: false)
        return true
    }

    func sendKey(_ key: String, modifiers: [ModifierName] = []) {
        guard state.isActive else { return }
        sendLine(ProtocolCodec.key(key, modifiers: modifiers), fast: false)
    }

    func sendImage(_ data: Data) {
        guard state.isActive, !data.isEmpty else { return }
        sendLine(ProtocolCodec.image(jpeg: data), fast: false)
    }

    func sendMute(_ on: Bool) {
        guard state.isActive else { return }
        sendLine(ProtocolCodec.mute(on: on), fast: false)
    }

    func sendZoom(_ on: Bool, amount: Double = 0) {
        guard state.isActive else { return }
        sendLine(ProtocolCodec.zoom(on: on, amount: amount), fast: false)
    }

    func sendSearch() {
        guard state.isActive else { return }
        sendLine(ProtocolCodec.search(), fast: false)
    }

    private func startPreferredTransport() {
        if hostQueue.isEmpty {
            if openBluetooth() { return }
            lastError = reachabilityError
            scheduleReconnect()
            return
        }
        guard let target = pendingTarget, let host = hostQueue.first else {
            if openBluetooth() { return }
            lastError = reachabilityError
            scheduleReconnect()
            return
        }
        hostCursor = 0
        pendingTarget = (host, target.port, target.auth)
        openSocket(host: host, port: target.port)
    }

    private func openSocket(host: String, port: Int) {
        stopWifiProbe()
        socketOpened = false
        setBluetoothActive(false)
        bluetooth.disconnect(notify: false)
        connectWifi(host: host, port: port)
        flushParkedBackground()
        wifiWatch?.cancel()
        let timeout = wifiOnly ? 5.0 : 1.5
        wifiWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeout))
            guard let self, !Task.isCancelled, self.wantsConnection, !self.socketOpened, !self.isBluetoothActive else { return }
            self.client.disconnect(notify: false)
            if self.tryNextHost() { return }
            if self.openBluetooth() { return }
            self.lastError = self.reachabilityError
            self.scheduleReconnect()
        }
    }

    private func connectWifi(host: String, port: Int) {
        var components = URLComponents()
        components.scheme = "ws"
        components.host = host
        components.port = port
        components.path = "/ws"
        guard let url = components.url else {
            lastError = "Could not build a connection URL."
            state = .disconnected
            return
        }
        client.connect(url: url)
    }

    @discardableResult
    private func openBluetooth() -> Bool {
        guard wantsConnection, pendingTarget != nil, !wifiOnly else { return false }
        wifiWatch?.cancel()
        wifiWatch = nil
        stopWifiProbe()
        client.disconnect(notify: false)
        socketOpened = false
        bluetoothLive = false
        setBluetoothActive(true)
        if case .connected = state {
            // Keep the remote live while Bluetooth takes over from Wi-Fi.
        } else {
            state = .connecting
        }
        bluetooth.connect(computerId: pendingComputerId)
        return true
    }

    private func authenticate() {
        guard wantsConnection, let target = pendingTarget else { return }
        if !probingWifi {
            state = .authenticating
        }
        let hello = ProtocolCodec.hello(
            clientId: settings.clientId,
            name: deviceName,
            auth: target.auth,
            resetFocus: settings.pendingFocusReset,
            computerId: pendingComputerId,
            pair: pendingPair
        )
        if probingWifi {
            client.send(hello)
        } else {
            sendLine(hello, fast: false)
        }
        startAuthWatch()
    }

    /// A peer that accepts the socket and never answers hello must not leave the phone authenticating forever.
    private func startAuthWatch() {
        authWatch?.cancel()
        authWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self, !Task.isCancelled, self.wantsConnection, !self.provedReachable else { return }
            if self.probingWifi {
                self.client.disconnect(notify: false)
                if self.tryNextProbeHost() { return }
                self.finishFailedProbe()
                return
            }
            self.client.disconnect(notify: false)
            self.bluetooth.disconnect(notify: false)
            self.socketOpened = false
            if self.tryNextHost() { return }
            if self.openBluetooth() { return }
            self.lastError = "The computer did not finish connecting."
            self.scheduleReconnect()
        }
    }

    nonisolated private func sendLine(_ text: String, fast: Bool) {
        let background = routeFlag.session
        if let background {
            if fast {
                background.sendFast(text)
            } else {
                background.send(text)
            }
            return
        }
        if linkFlag.isActive {
            if fast {
                bluetooth.sendFast(text)
            } else {
                bluetooth.send(text)
            }
        } else if fast {
            client.sendFast(text)
        } else {
            client.send(text)
        }
    }

    private var isBluetoothActive: Bool {
        linkFlag.isActive
    }

    private func setBluetoothActive(_ active: Bool) {
        linkFlag.set(active)
    }

    private static func sanitize(host raw: String, port: Int) -> (host: String, port: Int) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["ws://", "wss://", "http://", "https://"] where text.lowercased().hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        if let slash = text.firstIndex(of: "/") {
            text = String(text[..<slash])
        }
        var resolvedPort = port
        if !text.hasPrefix("["), let colon = text.lastIndex(of: ":") {
            let after = String(text[text.index(after: colon)...])
            if let parsed = Int(after), (1...65535).contains(parsed) {
                text = String(text[..<colon])
                resolvedPort = parsed
            }
        }
        return (text, resolvedPort)
    }

    nonisolated private static func wifiAvailable(_ path: NWPath) -> Bool {
        path.status == .satisfied && path.usesInterfaceType(.wifi)
    }

    private func wifiPathChanged(_ available: Bool) {
        let changed = available != wifiPathAvailable
        wifiPathAvailable = available
        guard wantsConnection, pendingTarget != nil else { return }

        if available {
            if isBluetoothActive, case .connected = state {
                probeWifiIfNeeded()
            } else if changed, case .reconnecting = state {
                reconnectTask?.cancel()
                state = .connecting
                startPreferredTransport()
            } else if changed, !isBluetoothActive, !socketOpened, !provedReachable {
                startPreferredTransport()
            }
            return
        }

        if probingWifi {
            stopWifiProbe()
            client.disconnect(notify: false)
        }
        guard !isBluetoothActive else { return }
        wifiWatch?.cancel()
        wifiWatch = nil
        client.disconnect(notify: false)
        socketOpened = false
        if !hostQueue.isEmpty {
            startPreferredTransport()
            return
        }
        if openBluetooth() { return }
        scheduleReconnect()
    }

    private func startWifiProbeLoop() {
        wifiProbeLoop?.cancel()
        wifiProbeLoop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, !Task.isCancelled else { return }
                guard self.wantsConnection, self.isBluetoothActive else { return }
                self.probeWifiIfNeeded()
            }
        }
    }

    private func probeWifiIfNeeded() {
        guard wantsConnection, isBluetoothActive, !probingWifi, wifiPathAvailable else { return }
        guard !hostQueue.isEmpty, pendingTarget != nil else { return }
        guard case .connected = state else { return }
        probingWifi = true
        bluetoothLive = true
        probeCursor = 0
        openProbe(host: hostQueue[0])
    }

    private func openProbe(host: String) {
        guard let target = pendingTarget else {
            stopWifiProbe()
            return
        }
        probeWatch?.cancel()
        connectWifi(host: host, port: target.port)
        probeWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled, self.probingWifi, self.isBluetoothActive else { return }
            self.client.disconnect(notify: false)
            if self.tryNextProbeHost() { return }
            self.finishFailedProbe()
        }
    }

    private func tryNextProbeHost() -> Bool {
        guard probingWifi, isBluetoothActive, probeCursor + 1 < hostQueue.count else { return false }
        probeCursor += 1
        openProbe(host: hostQueue[probeCursor])
        return true
    }

    private func adoptWifi(host: String) {
        probeWatch?.cancel()
        probeWatch = nil
        wifiProbeLoop?.cancel()
        wifiProbeLoop = nil
        probingWifi = false
        setBluetoothActive(false)
        bluetooth.disconnect(notify: false)
        socketOpened = true
        if let target = pendingTarget {
            pendingTarget = (host, target.port, target.auth)
            if let index = hostQueue.firstIndex(of: host) {
                hostCursor = index
            }
        }
    }

    private func finishFailedProbe() {
        probingWifi = false
        probeWatch?.cancel()
        probeWatch = nil
        guard wantsConnection, isBluetoothActive, !bluetoothLive else { return }
        setBluetoothActive(false)
        if wifiPathAvailable, !hostQueue.isEmpty {
            startPreferredTransport()
        } else {
            scheduleReconnect()
        }
    }

    private func stopWifiProbe() {
        probingWifi = false
        probeWatch?.cancel()
        probeWatch = nil
        wifiProbeLoop?.cancel()
        wifiProbeLoop = nil
    }

    private func handleIncoming(_ text: String, source: IncomingSource) {
        guard wantsConnection else { return }
        guard let data = text.data(using: .utf8), let command = Command.parse(data) else { return }

        if probingWifi, source == .bluetooth {
            switch command {
            case .helloAck, .error, .focusTargets:
                break
            case .ping:
                bluetooth.send(ProtocolCodec.pong())
                return
            default:
                break
            }
        }

        if routedBackground != nil {
            handleParkedPrimary(command, source: source)
            return
        }

        switch command {
        case .helloAck(let ok, let computerId, let computerName, _, let buildStamp, let platform):
            guard ok, let target = pendingTarget else {
                lastError = "The computer rejected this pairing code."
                wantsConnection = false
                reconnectTask?.cancel()
                stopWifiProbe()
                client.disconnect(notify: false)
                bluetooth.disconnect(notify: false)
                setBluetoothActive(false)
                state = .disconnected
                return
            }
            if !pendingComputerId.isEmpty, !computerId.isEmpty,
               pendingComputerId.caseInsensitiveCompare(computerId) != .orderedSame {
                lastError = isBluetoothActive
                    ? "That Bluetooth connection is a different computer."
                    : "That Wi-Fi connection is a different computer."
                if probingWifi, source == .wifi {
                    client.disconnect(notify: false)
                    if tryNextProbeHost() { return }
                    finishFailedProbe()
                    return
                }
                if isBluetoothActive {
                    bluetooth.rejectAndContinue()
                    return
                }
                client.disconnect(notify: false)
                socketOpened = false
                if tryNextHost() { return }
                if openBluetooth() { return }
                wantsConnection = false
                state = .disconnected
                return
            }
            if probingWifi {
                guard source == .wifi else { return }
                let host = hostQueue.indices.contains(probeCursor) ? hostQueue[probeCursor] : target.host
                adoptWifi(host: host)
            }
            let keepFocusOrder = state.isActive
            reconnectAttempt = 0
            provedReachable = true
            wifiWatch?.cancel()
            wifiWatch = nil
            authWatch?.cancel()
            authWatch = nil
            settings.markFocusResetSent()
            settings.applyCompanionBuildStamp(buildStamp)
            let resolvedId = computerId.isEmpty ? pendingComputerId : computerId
            if !resolvedId.isEmpty {
                pendingComputerId = resolvedId
            }
            let fallbackName = computerName.isEmpty ? (target.host.isEmpty ? "Computer" : target.host) : computerName
            settings.remember(
                computerId: resolvedId.isEmpty ? target.host : resolvedId,
                name: fallbackName,
                host: pendingTarget?.host ?? target.host,
                hosts: hostQueue,
                port: target.port,
                auth: target.auth,
                platform: platform.isEmpty ? pendingPlatform : platform
            )
            lastError = nil
            if pendingPair {
                pairConnectCompleted = true
            }
            pendingPair = false
            if !resolvedId.isEmpty {
                rescanComputerIds = rescanComputerIds.filter { $0.caseInsensitiveCompare(resolvedId) != .orderedSame }
            }
            computerPlatform = platform
            primaryPlatform = platform
            primaryName = fallbackName
            primaryConnected = true
            activeComputerId = resolvedId.isEmpty ? pendingComputerId : resolvedId
            if !platform.isEmpty {
                pendingPlatform = platform.lowercased()
            }
            if !keepFocusOrder {
                clearFocusTargets()
            }
            state = .connected(computerName: fallbackName)
            refreshBackgroundSessions()
            refreshConnectedIds()
            if isBluetoothActive {
                startWifiProbeLoop()
                probeWifiIfNeeded()
            }

        case .focusTargets(let items):
            if probingWifi, source == .wifi { return }
            storeFocusTargets(items)
            primaryFocus = focusTargets

        case .error(let code, let message):
            if code == "busy" {
                stopAfterBusy(message)
                return
            }
            if code == "rescan" {
                stopAfterRescan(message)
                return
            }
            if probingWifi, source == .wifi {
                client.disconnect(notify: false)
                if tryNextProbeHost() { return }
                finishFailedProbe()
                return
            }
            if isBluetoothActive, !provedReachable, !bluetooth.confirmedComputer {
                lastError = message.isEmpty ? "That Bluetooth connection is a different computer." : message
                bluetooth.rejectAndContinue()
                return
            }
            // A reachable host that rejects the code may be a different computer on a stale address.
            // Try the remaining hosts before giving up, the same way Bluetooth already does.
            if !provedReachable, source == .wifi {
                lastError = message.isEmpty ? "The computer rejected the connection." : message
                client.disconnect(notify: false)
                socketOpened = false
                authWatch?.cancel()
                authWatch = nil
                if tryNextHost() { return }
                if openBluetooth() { return }
            }
            lastError = message.isEmpty ? "The computer rejected the connection." : message
            wantsConnection = false
            reconnectTask?.cancel()
            authWatch?.cancel()
            authWatch = nil
            stopWifiProbe()
            client.disconnect(notify: false)
            bluetooth.disconnect(notify: false)
            setBluetoothActive(false)
            clearFocusTargets()
            state = .disconnected

        case .ping:
            if source == .wifi {
                client.send(ProtocolCodec.pong())
            } else {
                bluetooth.send(ProtocolCodec.pong())
            }

        case .computerName(let name):
            if probingWifi, source == .wifi { return }
            applyRemoteComputerName(name)

        case .disconnect:
            lastError = "The computer disconnected this iPhone."
            disconnect()

        default:
            break
        }
    }

    private func stopAfterBusy(_ message: String) {
        stopAfterRefusal(message.isEmpty ? "This computer is already connected to another phone." : message)
    }

    private func stopAfterRescan(_ message: String) {
        if !pendingComputerId.isEmpty {
            rescanComputerIds.insert(pendingComputerId)
        }
        stopAfterRefusal(message.isEmpty ? Self.rescanMessage : message)
    }

    private func stopAfterRefusal(_ message: String) {
        lastError = message
        pendingPair = false
        wantsConnection = false
        reconnectTask?.cancel()
        reconnectTask = nil
        authWatch?.cancel()
        authWatch = nil
        wifiWatch?.cancel()
        wifiWatch = nil
        stopWifiProbe()
        client.disconnect(notify: false)
        bluetooth.disconnect(notify: false)
        setBluetoothActive(false)
        bluetoothLive = false
        socketOpened = false
        primaryConnected = false
        clearFocusTargets()
        refreshConnectedIds()
        if let other = background.values.first(where: \.connected) {
            switchToComputer(other.computerId)
            return
        }
        state = .disconnected
    }

    private func applyRemoteComputerName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, state.isActive else { return }
        settings.renameSavedComputer(trimmed)
        if case .connected(let current) = state, current == trimmed { return }
        state = .connected(computerName: trimmed)
    }

    private func tryNextHost() -> Bool {
        guard wantsConnection, !provedReachable, hostCursor + 1 < hostQueue.count, let target = pendingTarget else {
            return false
        }
        socketOpened = false
        hostCursor += 1
        let host = hostQueue[hostCursor]
        pendingTarget = (host, target.port, target.auth)
        lastError = nil
        state = .connecting
        openSocket(host: host, port: target.port)
        return true
    }

    private func scheduleReconnect() {
        guard wantsConnection, pendingTarget != nil else {
            if routedBackground == nil {
                state = .disconnected
            }
            return
        }
        stopWifiProbe()
        if !provedReachable, let first = hostQueue.first, let target = pendingTarget {
            hostCursor = 0
            pendingTarget = (first, target.port, target.auth)
        }
        if routedBackground != nil {
            reconnectAttempt += 1
            let delay = min(pow(2.0, Double(min(reconnectAttempt, 4))), 12)
            reconnectTask?.cancel()
            reconnectTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !Task.isCancelled, self.wantsConnection else { return }
                self.startPreferredTransport()
            }
            return
        }
        if case .reconnecting = state { return }

        reconnectAttempt += 1
        clearFocusTargets()
        state = .reconnecting(attempt: reconnectAttempt)
        let delay = min(pow(2.0, Double(min(reconnectAttempt, 4))), 12)

        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, self.wantsConnection else { return }
            self.state = .connecting
            self.startPreferredTransport()
        }
    }

    private func wifiTransportFailed(_ error: Error?) {
        primaryConnected = false
        refreshConnectedIds()
        guard wantsConnection else {
            if routedBackground == nil {
                state = .disconnected
            }
            return
        }
        if probingWifi {
            client.disconnect(notify: false)
            if tryNextProbeHost() { return }
            finishFailedProbe()
            return
        }
        if isBluetoothActive { return }
        wifiWatch?.cancel()
        authWatch?.cancel()
        authWatch = nil
        socketOpened = false
        if routedBackground == nil, let other = background.values.first(where: \.connected) {
            switchToComputer(other.computerId)
        }
        if tryNextHost() { return }
        if openBluetooth() { return }
        if routedBackground == nil {
            if !provedReachable {
                lastError = reachabilityError
            } else if lastError == nil, let error {
                lastError = error.localizedDescription
            }
        }
        scheduleReconnect()
    }

    /// Windows and Linux companions accept the phone over Wi-Fi only.
    private var wifiOnly: Bool {
        pendingPlatform == "windows" || pendingPlatform == "linux"
    }

    private func setRoutedBackground(_ session: BackgroundSession?) {
        routedBackground = session
        routeFlag.session = session
    }

    private func parkPrimary(except computerId: String) {
        guard !pendingComputerId.isEmpty else { return }
        if !computerId.isEmpty, pendingComputerId.caseInsensitiveCompare(computerId) == .orderedSame { return }
        guard settings.computer(id: pendingComputerId) != nil else { return }
        parkedComputerId = pendingComputerId
        primaryConnected = false
    }

    private func flushParkedBackground() {
        let parked = parkedComputerId
        parkedComputerId = ""
        guard !parked.isEmpty, let computer = settings.computer(id: parked) else { return }
        if pendingComputerId.caseInsensitiveCompare(parked) == .orderedSame { return }
        if needsRescan(parked) { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            guard self.settings.computer(id: parked) != nil else { return }
            if self.pendingComputerId.caseInsensitiveCompare(parked) == .orderedSame { return }
            if self.needsRescan(parked) { return }
            self.startBackground(computer)
        }
    }

    private func refreshBackgroundSessions() {
        let activePrimary = pendingComputerId
        for computer in settings.savedComputers {
            if !activePrimary.isEmpty, computer.computerId.caseInsensitiveCompare(activePrimary) == .orderedSame {
                background[computer.computerId]?.disconnect()
                background[computer.computerId] = nil
                continue
            }
            if needsRescan(computer.computerId) {
                background[computer.computerId]?.disconnect()
                continue
            }
            startBackground(computer)
        }
        for id in background.keys where settings.computer(id: id) == nil {
            background[id]?.disconnect()
            background[id] = nil
        }
        refreshConnectedIds()
    }

    private func needsRescan(_ computerId: String) -> Bool {
        rescanComputerIds.contains { $0.caseInsensitiveCompare(computerId) == .orderedSame }
    }

    private func startBackground(_ computer: SavedComputer) {
        if needsRescan(computer.computerId) { return }
        if let existing = background[computer.computerId] {
            existing.update(computer)
            if !existing.connected, !existing.needsRescan {
                existing.connect()
            }
            return
        }
        let session = BackgroundSession(computer: computer, clientId: settings.clientId, deviceName: deviceName)
        session.onChange = { [weak self] in
            self?.backgroundChanged(session)
        }
        session.onFocus = { [weak self] items in
            guard let self, self.routedBackground?.computerId == session.computerId else { return }
            self.focusTargets = items
        }
        background[computer.computerId] = session
        session.connect()
    }

    private func backgroundChanged(_ session: BackgroundSession) {
        if session.needsRescan {
            rescanComputerIds.insert(session.computerId)
            lastError = session.stopMessage.isEmpty ? Self.rescanMessage : session.stopMessage
        }
        if !session.connected, routedBackground?.computerId == session.computerId {
            setRoutedBackground(nil)
            if primaryConnected {
                switchToComputer(pendingComputerId)
            } else if let other = background.values.first(where: \.connected) {
                switchToComputer(other.computerId)
            } else {
                state = .disconnected
            }
        } else if routedBackground?.computerId == session.computerId, session.connected {
            computerPlatform = session.platform
            state = .connected(computerName: session.computerName)
        }
        refreshConnectedIds()
    }

    private func stopBackgroundSessions() {
        for session in background.values {
            session.disconnect()
        }
        background.removeAll()
    }

    private func refreshConnectedIds() {
        var ids = Set(background.values.filter(\.connected).map(\.computerId))
        if primaryConnected, !pendingComputerId.isEmpty {
            ids.insert(pendingComputerId)
        }
        connectedComputerIds = ids
    }

    private func handleParkedPrimary(_ command: Command, source: IncomingSource) {
        switch command {
        case .helloAck(let ok, _, let computerName, _, _, let platform):
            guard ok else { return }
            primaryConnected = true
            if !computerName.isEmpty { primaryName = computerName }
            if !platform.isEmpty { primaryPlatform = platform }
            refreshConnectedIds()
        case .focusTargets(let items):
            primaryFocus = items
        case .computerName(let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { primaryName = trimmed }
        case .ping:
            if source == .wifi {
                client.send(ProtocolCodec.pong())
            } else {
                bluetooth.send(ProtocolCodec.pong())
            }
        case .disconnect:
            primaryConnected = false
            refreshConnectedIds()
        case .error(let code, let message):
            guard code == "rescan" || code == "busy" else { return }
            if code == "rescan", !pendingComputerId.isEmpty {
                rescanComputerIds.insert(pendingComputerId)
            }
            lastError = message.isEmpty
                ? (code == "rescan" ? Self.rescanMessage : "This computer is already connected to another phone.")
                : message
            pendingPair = false
            wantsConnection = false
            reconnectTask?.cancel()
            reconnectTask = nil
            authWatch?.cancel()
            authWatch = nil
            wifiWatch?.cancel()
            wifiWatch = nil
            stopWifiProbe()
            client.disconnect(notify: false)
            bluetooth.disconnect(notify: false)
            setBluetoothActive(false)
            bluetoothLive = false
            socketOpened = false
            primaryConnected = false
            refreshConnectedIds()
        default:
            break
        }
    }

    private var reachabilityError: String {
        if wifiOnly || !hostQueue.isEmpty {
            return "Could not reach the computer over Wi-Fi. The phone and the computer need the same network."
        }
        return "Could not reach the computer. Use the same Wi-Fi, or turn Bluetooth on and try again."
    }
}

private enum IncomingSource {
    case wifi
    case bluetooth
}

extension ConnectionManager: WebSocketClientDelegate {
    nonisolated func webSocketClientDidOpen(_ client: WebSocketClient, generation: Int) {
        Task { @MainActor in
            guard generation == client.currentGeneration else { return }
            if self.probingWifi {
                self.authenticate()
                return
            }
            self.socketOpened = true
            self.bluetoothLive = false
            self.authenticate()
        }
    }

    nonisolated func webSocketClient(_ client: WebSocketClient, didReceive text: String, generation: Int) {
        Task { @MainActor in
            guard generation == client.currentGeneration else { return }
            self.handleIncoming(text, source: .wifi)
        }
    }

    nonisolated func webSocketClient(_ client: WebSocketClient, didFail error: Error, generation: Int) {
        Task { @MainActor in
            guard generation == client.currentGeneration else { return }
            self.wifiTransportFailed(error)
        }
    }

    nonisolated func webSocketClientDidClose(_ client: WebSocketClient, code: URLSessionWebSocketTask.CloseCode, generation: Int) {
        Task { @MainActor in
            guard generation == client.currentGeneration else { return }
            self.wifiTransportFailed(nil)
        }
    }
}

extension ConnectionManager: BluetoothLinkDelegate {
    nonisolated func bluetoothLinkDidOpen(_ link: BluetoothLink, generation: Int) {
        Task { @MainActor in
            guard generation == link.currentGeneration else { return }
            self.socketOpened = true
            self.bluetoothLive = true
            self.authenticate()
        }
    }

    nonisolated func bluetoothLink(_ link: BluetoothLink, didReceive text: String, generation: Int) {
        Task { @MainActor in
            guard generation == link.currentGeneration else { return }
            self.handleIncoming(text, source: .bluetooth)
        }
    }

    nonisolated func bluetoothLink(_ link: BluetoothLink, didFail error: Error, generation: Int) {
        Task { @MainActor in
            guard generation == link.currentGeneration else { return }
            guard self.wantsConnection else {
                self.state = .disconnected
                return
            }
            self.bluetoothLive = false
            if self.probingWifi {
                return
            }
            if !self.provedReachable, !self.hostQueue.isEmpty {
                self.setBluetoothActive(false)
                self.lastError = self.reachabilityError
                self.startPreferredTransport()
                return
            }
            if !self.provedReachable {
                self.lastError = error.localizedDescription
            } else if self.lastError == nil {
                self.lastError = error.localizedDescription
            }
            self.scheduleReconnect()
        }
    }

    nonisolated func bluetoothLinkDidClose(_ link: BluetoothLink, generation: Int) {
        Task { @MainActor in
            guard generation == link.currentGeneration else { return }
            guard self.wantsConnection else {
                self.state = .disconnected
                return
            }
            self.bluetoothLive = false
            // The Mac drops Bluetooth after the Wi-Fi hello replaces that session.
            // Send on the probe socket from here, instead of the closed Bluetooth link.
            if self.probingWifi {
                self.setBluetoothActive(false)
                return
            }
            if !self.isBluetoothActive {
                return
            }
            if self.wifiPathAvailable, !self.hostQueue.isEmpty {
                self.setBluetoothActive(false)
                self.startPreferredTransport()
                return
            }
            self.scheduleReconnect()
        }
    }
}

private final class BackgroundRouteFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value: BackgroundSession?

    var session: BackgroundSession? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }
}

private final class BluetoothLinkFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var active = false

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    func set(_ active: Bool) {
        lock.lock()
        self.active = active
        lock.unlock()
    }
}
