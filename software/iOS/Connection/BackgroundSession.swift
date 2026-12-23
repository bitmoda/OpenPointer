import Foundation

/// Wi-Fi session kept open for a saved machine that is not using the primary link.
final class BackgroundSession: NSObject, WebSocketClientDelegate, @unchecked Sendable {
    let computerId: String
    private(set) var computer: SavedComputer
    private(set) var connected = false
    private(set) var computerName: String
    private(set) var platform: String
    private(set) var focusTargets: [FocusTarget] = []
    private(set) var needsRescan = false
    private(set) var stopMessage = ""

    var onChange: (() -> Void)?
    var onFocus: (([FocusTarget]) -> Void)?

    private let client = WebSocketClient()
    private let clientId: String
    private let deviceName: String
    private var hostCursor = 0
    private var wantsConnection = false
    private var reconnectAttempt = 0
    private var reconnectWork: DispatchWorkItem?
    private var authWork: DispatchWorkItem?

    init(computer: SavedComputer, clientId: String, deviceName: String) {
        self.computerId = computer.computerId
        self.computer = computer
        self.computerName = computer.name
        self.platform = computer.platform
        self.clientId = clientId
        self.deviceName = deviceName
        super.init()
        client.delegate = self
    }

    func update(_ computer: SavedComputer) {
        self.computer = computer
        if computerName.isEmpty {
            computerName = computer.name
        }
    }

    func allowReconnect() {
        needsRescan = false
        stopMessage = ""
    }

    func connect() {
        guard !needsRescan else { return }
        wantsConnection = true
        reconnectAttempt = 0
        reconnectWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.wantsConnection else { return }
            self.openCurrentHost()
        }
        reconnectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func disconnect() {
        wantsConnection = false
        reconnectWork?.cancel()
        authWork?.cancel()
        connected = false
        client.disconnect(notify: false)
        onChange?()
    }

    func send(_ text: String) {
        guard connected else { return }
        client.send(text)
    }

    func sendFast(_ text: String) {
        guard connected else { return }
        client.sendFast(text)
    }

    private var hosts: [String] {
        var ordered = computer.hosts.filter { !$0.isEmpty }
        if !computer.host.isEmpty {
            ordered.removeAll { $0 == computer.host }
            ordered.insert(computer.host, at: 0)
        }
        return ordered
    }

    private func openCurrentHost() {
        let hosts = hosts
        guard wantsConnection, hostCursor < hosts.count else {
            scheduleReconnect()
            return
        }
        var components = URLComponents()
        components.scheme = "ws"
        components.host = hosts[hostCursor]
        components.port = computer.port
        components.path = "/ws"
        guard let url = components.url else {
            scheduleReconnect()
            return
        }
        connected = false
        client.connect(url: url)
    }

    private func authenticate() {
        let hello = ProtocolCodec.hello(
            clientId: clientId,
            name: deviceName,
            auth: computer.authToken,
            resetFocus: false,
            computerId: computer.computerId
        )
        client.send(hello)
        authWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.wantsConnection, !self.connected else { return }
            self.client.disconnect(notify: false)
            self.tryNextHostOrReconnect()
        }
        authWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func tryNextHostOrReconnect() {
        hostCursor += 1
        if hostCursor < hosts.count {
            openCurrentHost()
        } else {
            hostCursor = 0
            scheduleReconnect()
        }
    }

    private func scheduleReconnect() {
        guard wantsConnection else { return }
        reconnectAttempt += 1
        let delay = min(pow(2.0, Double(min(reconnectAttempt, 4))), 12)
        reconnectWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.wantsConnection else { return }
            self.hostCursor = 0
            self.openCurrentHost()
        }
        reconnectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    nonisolated func webSocketClientDidOpen(_ client: WebSocketClient, generation: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == client.currentGeneration else { return }
            self.authenticate()
        }
    }

    nonisolated func webSocketClient(_ client: WebSocketClient, didReceive text: String, generation: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == client.currentGeneration else { return }
            self.handle(text)
        }
    }

    nonisolated func webSocketClient(_ client: WebSocketClient, didFail error: Error, generation: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == client.currentGeneration, self.wantsConnection else { return }
            self.connected = false
            self.tryNextHostOrReconnect()
            self.onChange?()
        }
    }

    nonisolated func webSocketClientDidClose(_ client: WebSocketClient, code: URLSessionWebSocketTask.CloseCode, generation: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == client.currentGeneration, self.wantsConnection else { return }
            self.connected = false
            self.scheduleReconnect()
            self.onChange?()
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8), let command = Command.parse(data) else { return }
        switch command {
        case .helloAck(let ok, let computerId, let name, _, _, let platform):
            guard ok else {
                client.disconnect(notify: false)
                tryNextHostOrReconnect()
                return
            }
            if !computer.computerId.isEmpty, !computerId.isEmpty,
               computer.computerId.caseInsensitiveCompare(computerId) != .orderedSame {
                client.disconnect(notify: false)
                tryNextHostOrReconnect()
                return
            }
            authWork?.cancel()
            reconnectAttempt = 0
            connected = true
            if !name.isEmpty { computerName = name }
            if !platform.isEmpty { self.platform = platform }
            onChange?()
        case .focusTargets(let items):
            focusTargets = items
            onFocus?(items)
        case .computerName(let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            computerName = trimmed
            onChange?()
        case .ping:
            client.send(ProtocolCodec.pong())
        case .error(let code, let message):
            if code == "rescan" {
                needsRescan = true
                stopMessage = message
                wantsConnection = false
                reconnectWork?.cancel()
                authWork?.cancel()
                connected = false
                client.disconnect(notify: false)
                onChange?()
                return
            }
            client.disconnect(notify: false)
            connected = false
            tryNextHostOrReconnect()
            onChange?()
        case .disconnect:
            connected = false
            tryNextHostOrReconnect()
            onChange?()
        default:
            break
        }
    }
}
