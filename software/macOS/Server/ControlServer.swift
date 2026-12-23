import CryptoKit
import Foundation
import Network

protocol CompanionSession: AnyObject {
    var authenticated: Bool { get set }
    var onText: ((String) -> Void)? { get set }
    var onClose: (() -> Void)? { get set }
    func send(_ text: String)
    func send(_ text: String, completion: (() -> Void)?)
    func cancel()
}

extension CompanionSession {
    func send(_ text: String) {
        send(text, completion: nil)
    }
}

final class ControlServer: @unchecked Sendable {
    var onCommand: ((Command) -> Void)?
    var onClientChange: ((String?, Bool) -> Void)?
    var onError: ((String) -> Void)?

    private let settings: CompanionSettings
    private let queue = DispatchQueue(label: "com.openpointer.companion.server", qos: .userInteractive)
    private let gate = NSLock()
    private var listener: NWListener?
    private var session: CompanionSession?
    private var sessionClientId = ""
    /// Phones that lost this computer to a scanned pairing code. They must scan again.
    private var revokedClientIds: Set<String> = []
    private var pending: [ObjectIdentifier: CompanionSession] = [:]
    private let bluetooth = CompanionBluetooth()

    init(settings: CompanionSettings) {
        self.settings = settings
        bluetooth.onSession = { [weak self] session in
            self?.accept(session)
        }
        bluetooth.onError = { [weak self] message in
            self?.onError?(message)
        }
    }

    func start(port: UInt16) throws {
        stop()
        bluetooth.start(computerId: settings.computerId)

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        if let tcp = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.enableKeepalive = true
        }

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw CompanionError.invalidPort
        }

        let listener = try NWListener(using: parameters, on: nwPort)
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state {
                self?.onError?("Server failed: \(error.localizedDescription)")
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    func stop() {
        disconnectClient()
        bluetooth.stop()
        listener?.cancel()
        listener = nil
    }

    func disconnectClient(notifyingPhone: Bool = false) {
        gate.lock()
        let existing = session
        let extras = Array(pending.values)
        session = nil
        sessionClientId = ""
        pending.removeAll()
        gate.unlock()
        extras.forEach { $0.cancel() }
        if notifyingPhone, let existing, existing.authenticated {
            let finishLock = NSLock()
            var finished = false
            let finish = {
                finishLock.lock()
                let already = finished
                finished = true
                finishLock.unlock()
                guard !already else { return }
                existing.cancel()
            }
            existing.send(ProtocolCodec.disconnect(), completion: finish)
            queue.asyncAfter(deadline: .now() + 0.4, execute: finish)
        } else {
            existing?.cancel()
        }
        onClientChange?(nil, false)
    }

    func sendToClient(_ text: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.gate.lock()
            let current = self.session
            let allowed = current?.authenticated == true
            self.gate.unlock()
            guard allowed, let current else { return }
            current.send(text)
        }
    }

    private static let rescanMessage = "Another phone connected by scanning the pairing code. Scan the code to connect again."

    /// Tell the previous phone to scan again, then close that session.
    private func replaceSession(_ previous: CompanionSession) {
        let finishLock = NSLock()
        var finished = false
        let finish = {
            finishLock.lock()
            let already = finished
            finished = true
            finishLock.unlock()
            guard !already else { return }
            previous.cancel()
        }
        previous.send(ProtocolCodec.error(code: "rescan", message: Self.rescanMessage), completion: finish)
        queue.asyncAfter(deadline: .now() + 0.4, execute: finish)
    }

    private func accept(_ incoming: NWConnection) {
        let next = WebSocketSession(connection: incoming, queue: queue)
        accept(next)
        next.start()
    }

    private func accept(_ next: CompanionSession) {
        gate.lock()
        pending[ObjectIdentifier(next)] = next
        gate.unlock()
        next.onClose = { [weak self, weak next] in
            guard let self, let next else { return }
            self.gate.lock()
            let wasSession = self.session === next
            if wasSession {
                self.session = nil
                self.sessionClientId = ""
            }
            self.pending.removeValue(forKey: ObjectIdentifier(next))
            self.gate.unlock()
            if wasSession {
                self.onClientChange?(nil, false)
            }
        }
        next.onText = { [weak self, weak next] text in
            guard let self, let next else { return }
            self.queue.async {
                self.handle(text, incoming: next)
            }
        }
    }

    private func handle(_ text: String, incoming: CompanionSession) {
        guard let data = text.data(using: .utf8), let command = Command.parse(data) else { return }

        switch command {
        case .hello(let clientId, let name, let auth, let resetFocus, let computerId, let pair):
            if !computerId.isEmpty, computerId.caseInsensitiveCompare(settings.computerId) != .orderedSame {
                incoming.send(ProtocolCodec.error(code: "wrong_computer", message: "This pairing is for a different computer."))
                incoming.cancel()
                return
            }
            if auth == settings.pin {
                gate.lock()
                let occupied = session
                let occupiedId = sessionClientId
                let sameClient = !clientId.isEmpty && clientId == occupiedId
                let revoked = !clientId.isEmpty && revokedClientIds.contains(clientId)
                if revoked, !pair {
                    gate.unlock()
                    incoming.send(ProtocolCodec.error(code: "rescan", message: Self.rescanMessage))
                    incoming.cancel()
                    return
                }
                if let occupied, occupied !== incoming, !sameClient, !pair {
                    gate.unlock()
                    incoming.send(ProtocolCodec.error(code: "busy", message: "This computer is already connected to another phone."))
                    incoming.cancel()
                    return
                }
                let previous = occupied === incoming ? nil : occupied
                let previousId = previous == nil ? "" : occupiedId
                pending.removeValue(forKey: ObjectIdentifier(incoming))
                session = incoming
                sessionClientId = clientId
                if !clientId.isEmpty {
                    revokedClientIds.remove(clientId)
                }
                if pair, previous != nil, !previousId.isEmpty, previousId != clientId {
                    revokedClientIds.insert(previousId)
                }
                gate.unlock()
                if let previous {
                    if pair {
                        replaceSession(previous)
                    } else {
                        previous.cancel()
                    }
                }
                incoming.authenticated = true
                let clientName = name.isEmpty ? "iPhone" : name
                incoming.send(ProtocolCodec.helloAck(computerId: settings.computerId, computerName: settings.computerName))
                onClientChange?(clientName, resetFocus)
            } else {
                incoming.send(ProtocolCodec.error(code: "unauthorized", message: "Invalid pairing code"))
                incoming.cancel()
            }
        case .ping:
            incoming.send(ProtocolCodec.pong())
        default:
            guard incoming.authenticated else { return }
            gate.lock()
            let active = session === incoming
            gate.unlock()
            guard active else { return }
            onCommand?(command)
        }
    }
}

enum CompanionError: LocalizedError {
    case invalidPort

    var errorDescription: String? {
        switch self {
        case .invalidPort:
            return "The listening port is invalid."
        }
    }
}

/// Standard HTTP/1.1 WebSocket so URLSession on iOS and Kestrel on Windows share one protocol.
final class WebSocketSession: CompanionSession, @unchecked Sendable {
    var authenticated = false
    var onText: ((String) -> Void)?
    var onClose: (() -> Void)?

    private let connection: NWConnection
    private let queue: DispatchQueue
    private var buffer = Data()
    private var upgraded = false
    private var closed = false

    init(connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    func start() {
        queue.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, !self.upgraded, !self.closed else { return }
            self.cancel()
        }
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.receive()
            case .failed, .cancelled:
                self.finish()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    func send(_ text: String, completion: (() -> Void)?) {
        guard !closed else {
            completion?()
            return
        }
        connection.send(content: Self.encodeText(text), completion: .contentProcessed({ _ in
            completion?()
        }))
    }

    func cancel() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose?()
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        onClose?()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                self.consume()
            }
            if isComplete || error != nil {
                self.finish()
                return
            }
            self.receive()
        }
    }

    private func consume() {
        if !upgraded {
            if buffer.count > 16_384 {
                cancel()
                return
            }
            guard let range = buffer.range(of: Data("\r\n\r\n".utf8)) else { return }
            let headerData = buffer.subdata(in: buffer.startIndex..<range.upperBound)
            buffer.removeSubrange(buffer.startIndex..<range.upperBound)
            guard let request = String(data: headerData, encoding: .utf8),
                  let key = Self.header(named: "Sec-WebSocket-Key", in: request)
            else {
                cancel()
                return
            }
            connection.send(content: Self.handshakeResponse(for: key), completion: .contentProcessed({ _ in }))
            upgraded = true
        }

        while true {
            switch Self.popFrame(from: &buffer) {
            case .incomplete:
                return
            case .invalid:
                cancel()
                return
            case .frame(let frame):
                switch frame.opcode {
                case 0x1:
                    if let text = String(data: frame.payload, encoding: .utf8) {
                        onText?(text)
                    }
                case 0x8:
                    cancel()
                    return
                case 0x9:
                    connection.send(content: Self.encodeFrame(opcode: 0xA, payload: frame.payload), completion: .contentProcessed({ _ in }))
                default:
                    break
                }
            }
        }
    }

    private static func header(named name: String, in request: String) -> String? {
        for line in request.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame else {
                continue
            }
            return parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private static func handshakeResponse(for key: String) -> Data {
        let accept = acceptKey(for: key)
        let response = """
        HTTP/1.1 101 Switching Protocols\r
        Upgrade: websocket\r
        Connection: Upgrade\r
        Sec-WebSocket-Accept: \(accept)\r
        \r

        """
        return Data(response.utf8)
    }

    private static func acceptKey(for key: String) -> String {
        let magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data((key + magic).utf8))
        return Data(digest).base64EncodedString()
    }

    private static func encodeText(_ text: String) -> Data {
        encodeFrame(opcode: 0x1, payload: Data(text.utf8))
    }

    private static func encodeFrame(opcode: UInt8, payload: Data) -> Data {
        var data = Data()
        data.append(0x80 | opcode)
        let count = payload.count
        if count < 126 {
            data.append(UInt8(count))
        } else if count <= Int(UInt16.max) {
            data.append(126)
            data.append(UInt8((count >> 8) & 0xFF))
            data.append(UInt8(count & 0xFF))
        } else {
            data.append(127)
            var length = UInt64(count).bigEndian
            data.append(Data(bytes: &length, count: 8))
        }
        data.append(payload)
        return data
    }

    private enum FramePop {
        case incomplete
        case invalid
        case frame(opcode: UInt8, payload: Data)
    }

    private static func popFrame(from buffer: inout Data) -> FramePop {
        guard buffer.count >= 2 else { return .incomplete }
        let bytes = [UInt8](buffer)
        let opcode = bytes[0] & 0x0F
        let masked = bytes[1] & 0x80 != 0
        var length = Int(bytes[1] & 0x7F)
        var offset = 2

        if length == 126 {
            guard bytes.count >= offset + 2 else { return .incomplete }
            length = Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
            offset += 2
        } else if length == 127 {
            guard bytes.count >= offset + 8 else { return .incomplete }
            length = 0
            for i in 0..<8 {
                length = (length << 8) | Int(bytes[offset + i])
            }
            offset += 8
        }

        // A length that can never become valid would otherwise stall the socket and grow the buffer.
        guard length >= 0, length <= 4 * 1024 * 1024 else { return .invalid }

        var mask = [UInt8](repeating: 0, count: 4)
        if masked {
            guard bytes.count >= offset + 4 else { return .incomplete }
            mask = Array(bytes[offset..<offset + 4])
            offset += 4
        }

        guard offset >= 0, bytes.count >= offset, bytes.count - offset >= length else { return .incomplete }
        var payload = Array(bytes[offset..<offset + length])
        if masked {
            for i in payload.indices {
                payload[i] ^= mask[i % 4]
            }
        }

        buffer.removeSubrange(0..<(offset + length))
        return .frame(opcode: opcode, payload: Data(payload))
    }
}
