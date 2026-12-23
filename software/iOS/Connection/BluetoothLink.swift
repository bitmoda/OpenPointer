import CoreBluetooth
import Foundation

protocol BluetoothLinkDelegate: AnyObject {
    func bluetoothLinkDidOpen(_ link: BluetoothLink, generation: Int)
    func bluetoothLink(_ link: BluetoothLink, didReceive text: String, generation: Int)
    func bluetoothLink(_ link: BluetoothLink, didFail error: Error, generation: Int)
    func bluetoothLinkDidClose(_ link: BluetoothLink, generation: Int)
}

/// Finds the paired Mac by its computer id and carries the same JSON messages as the Wi-Fi socket.
final class BluetoothLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    weak var delegate: BluetoothLinkDelegate?

    private let lock = NSLock()
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var command: CBCharacteristic?
    private var event: CBCharacteristic?
    private var computerId = ""
    private var generation = 0
    private var finished = false
    private var incoming = Data()
    private var outgoing: [OutgoingFrame] = []
    private var sending: OutgoingFrame?
    private var sendingOffset = 0
    private var skipped: Set<UUID> = []
    private var writing = false
    private var opened = false
    private var identityConfirmed = false
    private var scanTimeout: DispatchWorkItem?

    private let queue = DispatchQueue(label: "com.openpointer.bluetooth", qos: .userInteractive)

    var confirmedComputer: Bool {
        lock.lock()
        defer { lock.unlock() }
        return identityConfirmed
    }

    var currentGeneration: Int {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }

    func connect(computerId: String) {
        disconnect(notify: false)
        lock.lock()
        generation += 1
        finished = false
        self.computerId = computerId
        incoming.removeAll()
        outgoing.removeAll()
        sending = nil
        sendingOffset = 0
        skipped.removeAll()
        writing = false
        opened = false
        identityConfirmed = false
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            if self.central == nil {
                self.central = CBCentralManager(delegate: self, queue: self.queue)
            } else {
                self.beginScan()
            }
        }
    }

    func sendFast(_ text: String) {
        enqueue(text, fast: true)
    }

    func send(_ text: String) {
        enqueue(text, fast: false)
    }

    /// Drop this Mac and keep looking for the paired computer id.
    func rejectAndContinue() {
        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            if let id = self.peripheral?.identifier {
                self.skipped.insert(id)
            }
            let peripheral = self.peripheral
            self.peripheral = nil
            self.command = nil
            self.event = nil
            self.incoming.removeAll()
            self.outgoing.removeAll()
            self.sending = nil
            self.sendingOffset = 0
            self.writing = false
            self.opened = false
            self.identityConfirmed = false
            self.lock.unlock()
            if let peripheral {
                self.central?.cancelPeripheralConnection(peripheral)
            }
            self.beginScan()
        }
    }

    func disconnect(notify: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            self.scanTimeout?.cancel()
            self.scanTimeout = nil
            self.central?.stopScan()
            if let peripheral = self.peripheral {
                self.central?.cancelPeripheralConnection(peripheral)
            }
            self.peripheral = nil
            self.command = nil
            self.event = nil
        }
        lock.lock()
        let already = finished
        finished = true
        outgoing.removeAll()
        sending = nil
        sendingOffset = 0
        writing = false
        let generation = self.generation
        lock.unlock()
        if notify && !already {
            delegate?.bluetoothLinkDidClose(self, generation: generation)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            beginScan()
        case .unauthorized:
            fail(BluetoothLinkError.unauthorized)
        case .poweredOff:
            fail(BluetoothLinkError.poweredOff)
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        lock.lock()
        let wanted = computerId
        let already = self.peripheral != nil
        lock.unlock()
        guard !already, !skipped.contains(peripheral.identifier), LinkBluetooth.matches(wanted, advertisement: advertisementData) else { return }
        central.stopScan()
        lock.lock()
        self.peripheral = peripheral
        lock.unlock()
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([LinkBluetooth.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        fail(error ?? BluetoothLinkError.failed)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        lock.lock()
        let current = self.peripheral === peripheral
        lock.unlock()
        guard current else { return }
        close()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == LinkBluetooth.service }) else {
            fail(error ?? BluetoothLinkError.failed)
            return
        }
        peripheral.discoverCharacteristics([LinkBluetooth.command, LinkBluetooth.event, LinkBluetooth.identity], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else {
            fail(error ?? BluetoothLinkError.failed)
            return
        }
        let command = service.characteristics?.first(where: { $0.uuid == LinkBluetooth.command })
        let event = service.characteristics?.first(where: { $0.uuid == LinkBluetooth.event })
        let identity = service.characteristics?.first(where: { $0.uuid == LinkBluetooth.identity })
        guard let command, let event else {
            fail(BluetoothLinkError.failed)
            return
        }
        lock.lock()
        self.command = command
        self.event = event
        let wanted = computerId
        lock.unlock()
        if let identity, !wanted.isEmpty {
            peripheral.readValue(for: identity)
        } else {
            peripheral.setNotifyValue(true, for: event)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == LinkBluetooth.event, error == nil, characteristic.isNotifying else {
            fail(error ?? BluetoothLinkError.failed)
            return
        }
        lock.lock()
        opened = true
        lock.unlock()
        scanTimeout?.cancel()
        let generation = currentGeneration
        delegate?.bluetoothLinkDidOpen(self, generation: generation)
        flush()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.uuid == LinkBluetooth.identity {
            confirmIdentity(peripheral, value: characteristic.value, error: error)
            return
        }
        guard characteristic.uuid == LinkBluetooth.event, let data = characteristic.value else { return }
        lock.lock()
        incoming.append(data)
        var messages: [String] = []
        while let text = LinkFraming.pop(from: &incoming) {
            messages.append(text)
        }
        let generation = self.generation
        lock.unlock()
        for text in messages {
            delegate?.bluetoothLink(self, didReceive: text, generation: generation)
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        flush()
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        lock.lock()
        writing = false
        lock.unlock()
        if let error {
            fail(error)
            return
        }
        flush()
    }

    private func confirmIdentity(_ peripheral: CBPeripheral, value: Data?, error: Error?) {
        lock.lock()
        let wanted = computerId
        let event = self.event
        lock.unlock()
        if let error {
            fail(error)
            return
        }
        let found = value.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        if found.isEmpty || (!wanted.isEmpty && found.caseInsensitiveCompare(wanted) != .orderedSame) {
            rejectAndContinue()
            return
        }
        lock.lock()
        identityConfirmed = true
        lock.unlock()
        guard let event else {
            fail(BluetoothLinkError.failed)
            return
        }
        peripheral.setNotifyValue(true, for: event)
    }

    private func beginScan() {
        guard let central, central.state == .poweredOn else { return }
        central.stopScan()
        central.scanForPeripherals(withServices: [LinkBluetooth.service], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        scanTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let ready = self.opened
            let stopped = self.finished
            self.lock.unlock()
            guard !ready, !stopped else { return }
            self.central?.stopScan()
            self.fail(BluetoothLinkError.notFound)
        }
        scanTimeout = work
        queue.asyncAfter(deadline: .now() + 12, execute: work)
    }

    private func enqueue(_ text: String, fast: Bool) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        if fast, let last = outgoing.last, last.fast, let merged = Self.coalesced(last.text, with: text) {
            outgoing[outgoing.count - 1] = OutgoingFrame(text: merged, fast: true)
        } else {
            outgoing.append(OutgoingFrame(text: text, fast: fast))
        }
        lock.unlock()
        queue.async { [weak self] in
            self?.flush()
        }
    }

    private func flush() {
        while true {
            lock.lock()
            guard !writing, !finished, let peripheral, let command else {
                lock.unlock()
                return
            }
            if sending == nil {
                guard let next = outgoing.first else {
                    lock.unlock()
                    return
                }
                outgoing.removeFirst()
                sending = next
                sendingOffset = 0
            }
            guard let frame = sending else {
                lock.unlock()
                return
            }
            let useFast = frame.fast && command.properties.contains(.writeWithoutResponse)
            let type: CBCharacteristicWriteType = useFast ? .withoutResponse : .withResponse
            let mtu = max(20, peripheral.maximumWriteValueLength(for: type))
            if useFast {
                guard peripheral.canSendWriteWithoutResponse else {
                    lock.unlock()
                    return
                }
                let end = min(frame.data.count, sendingOffset + mtu)
                let chunk = frame.data.subdata(in: sendingOffset..<end)
                sendingOffset = end
                if sendingOffset >= frame.data.count {
                    sending = nil
                    sendingOffset = 0
                }
                lock.unlock()
                peripheral.writeValue(chunk, for: command, type: .withoutResponse)
                continue
            }
            let end = min(frame.data.count, sendingOffset + mtu)
            let chunk = frame.data.subdata(in: sendingOffset..<end)
            sendingOffset = end
            if sendingOffset >= frame.data.count {
                sending = nil
                sendingOffset = 0
            }
            writing = true
            lock.unlock()
            peripheral.writeValue(chunk, for: command, type: .withResponse)
            return
        }
    }

    /// Keep only the latest unsent motion so a slow radio cannot build a backlog of stale deltas.
    private static func coalesced(_ previous: String, with next: String) -> String? {
        guard
            let earlier = motion(previous),
            let later = motion(next),
            earlier.kind == later.kind
        else { return nil }
        switch earlier.kind {
        case "mouse_move":
            return ProtocolCodec.mouseMove(dx: earlier.dx + later.dx, dy: earlier.dy + later.dy)
        case "scroll":
            return ProtocolCodec.scroll(dx: earlier.dx + later.dx, dy: earlier.dy + later.dy)
        default:
            return nil
        }
    }

    private static func motion(_ text: String) -> (kind: String, dx: Double, dy: Double)? {
        guard
            let data = text.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let kind = object["type"] as? String
        else { return nil }
        switch kind {
        case "mouse_move", "scroll":
            let dx = (object["dx"] as? NSNumber)?.doubleValue ?? 0
            let dy = (object["dy"] as? NSNumber)?.doubleValue ?? 0
            return (kind, dx, dy)
        default:
            return nil
        }
    }

    private func fail(_ error: Error) {
        lock.lock()
        let already = finished
        finished = true
        let generation = self.generation
        let peripheral = self.peripheral
        lock.unlock()
        guard !already else { return }
        scanTimeout?.cancel()
        central?.stopScan()
        if let peripheral {
            central?.cancelPeripheralConnection(peripheral)
        }
        delegate?.bluetoothLink(self, didFail: error, generation: generation)
    }

    private func close() {
        lock.lock()
        let already = finished
        finished = true
        let generation = self.generation
        lock.unlock()
        guard !already else { return }
        delegate?.bluetoothLinkDidClose(self, generation: generation)
    }
}

private struct OutgoingFrame {
    var text: String
    var fast: Bool
    var data: Data

    init(text: String, fast: Bool) {
        self.text = text
        self.fast = fast
        self.data = LinkFraming.encode(text)
    }
}

private enum BluetoothLinkError: LocalizedError {
    case unauthorized
    case poweredOff
    case notFound
    case failed

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Allow Bluetooth so OpenPointer can reach the computer."
        case .poweredOff:
            return "Turn Bluetooth on to reach the computer."
        case .notFound:
            return "Could not find the computer over Bluetooth."
        case .failed:
            return "The Bluetooth connection failed."
        }
    }
}
