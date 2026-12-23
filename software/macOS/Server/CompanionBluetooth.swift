import CoreBluetooth
import Foundation

/// Advertises the companion so the phone can send the same JSON commands over Bluetooth.
final class CompanionBluetooth: NSObject, CBPeripheralManagerDelegate {
    var onSession: ((BluetoothCompanionSession) -> Void)?
    var onError: ((String) -> Void)?

    private var manager: CBPeripheralManager?
    private var commandCharacteristic: CBMutableCharacteristic?
    private var eventCharacteristic: CBMutableCharacteristic?
    private var computerId = ""
    private var sessions: [UUID: BluetoothCompanionSession] = [:]
    private var wantsAdvertising = false

    func start(computerId: String) {
        self.computerId = computerId
        wantsAdvertising = true
        if manager == nil {
            manager = CBPeripheralManager(delegate: self, queue: .main)
        } else if manager?.state == .poweredOn {
            publish()
        }
    }

    func stop() {
        wantsAdvertising = false
        let open = Array(sessions.values)
        sessions.removeAll()
        open.forEach { $0.cancel() }
        manager?.stopAdvertising()
        manager?.removeAllServices()
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            if wantsAdvertising { publish() }
        case .unauthorized:
            onError?("Allow Bluetooth for OpenPointer Companion.")
        case .poweredOff:
            onError?("Turn Bluetooth on so the iPhone can connect away from Wi-Fi.")
        default:
            break
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            if request.characteristic.uuid == LinkBluetooth.command, let value = request.value {
                sessions[request.central.identifier]?.receive(value)
            }
            peripheral.respond(to: request, withResult: .success)
        }
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            onError?("Bluetooth could not start: \(error.localizedDescription)")
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard wantsAdvertising, service.uuid == LinkBluetooth.service else { return }
        if let error {
            onError?("Bluetooth could not start: \(error.localizedDescription)")
            return
        }
        peripheral.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [LinkBluetooth.service],
            CBAdvertisementDataLocalNameKey: LinkBluetooth.advertisedName(for: computerId),
        ])
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        guard characteristic.uuid == LinkBluetooth.event else { return }
        sessions[central.identifier]?.cancel()
        let next = BluetoothCompanionSession(manager: peripheral, central: central, characteristic: eventCharacteristic)
        sessions[central.identifier] = next
        next.onClose = { [weak self, weak next] in
            guard let self, let next else { return }
            if self.sessions[central.identifier] === next {
                self.sessions.removeValue(forKey: central.identifier)
            }
        }
        onSession?(next)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard characteristic.uuid == LinkBluetooth.event else { return }
        sessions[central.identifier]?.cancel()
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        sessions.values.forEach { $0.flush() }
    }

    private func publish() {
        guard let manager, manager.state == .poweredOn else { return }
        manager.stopAdvertising()
        manager.removeAllServices()

        let command = CBMutableCharacteristic(
            type: LinkBluetooth.command,
            properties: [.write, .writeWithoutResponse],
            value: nil,
            permissions: [.writeable]
        )
        let event = CBMutableCharacteristic(
            type: LinkBluetooth.event,
            properties: [.notify],
            value: nil,
            permissions: [.readable]
        )
        let identity = CBMutableCharacteristic(
            type: LinkBluetooth.identity,
            properties: [.read],
            value: Data(computerId.utf8),
            permissions: [.readable]
        )
        commandCharacteristic = command
        eventCharacteristic = event

        let service = CBMutableService(type: LinkBluetooth.service, primary: true)
        service.characteristics = [command, event, identity]
        manager.add(service)
    }
}

final class BluetoothCompanionSession: CompanionSession, @unchecked Sendable {
    var authenticated = false
    var onText: ((String) -> Void)?
    var onClose: (() -> Void)?

    private weak var manager: CBPeripheralManager?
    private let central: CBCentral
    private let characteristic: CBMutableCharacteristic?
    private let lock = NSLock()
    private var incoming = Data()
    private var outgoing = Data()
    private var sendCompletion: (() -> Void)?
    private var closed = false

    init(manager: CBPeripheralManager, central: CBCentral, characteristic: CBMutableCharacteristic?) {
        self.manager = manager
        self.central = central
        self.characteristic = characteristic
    }

    func receive(_ data: Data) {
        lock.lock()
        incoming.append(data)
        var messages: [String] = []
        while let text = LinkFraming.pop(from: &incoming) {
            messages.append(text)
        }
        lock.unlock()
        for text in messages {
            onText?(text)
        }
    }

    func send(_ text: String, completion: (() -> Void)?) {
        lock.lock()
        guard !closed else {
            lock.unlock()
            completion?()
            return
        }
        outgoing.append(LinkFraming.encode(text))
        if let completion {
            sendCompletion = completion
        }
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            self?.flush()
        }
    }

    func flush() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.flush()
            }
            return
        }
        lock.lock()
        guard !closed, let manager, let characteristic else {
            let completion = sendCompletion
            sendCompletion = nil
            lock.unlock()
            completion?()
            return
        }
        let mtu = max(20, central.maximumUpdateValueLength)
        while !outgoing.isEmpty {
            let count = min(mtu, outgoing.count)
            let chunk = outgoing.prefix(count)
            let sent = manager.updateValue(Data(chunk), for: characteristic, onSubscribedCentrals: [central])
            guard sent else {
                lock.unlock()
                return
            }
            outgoing.removeSubrange(0..<count)
        }
        let completion = sendCompletion
        sendCompletion = nil
        lock.unlock()
        completion?()
    }

    func cancel() {
        lock.lock()
        let already = closed
        closed = true
        incoming.removeAll()
        outgoing.removeAll()
        let completion = sendCompletion
        sendCompletion = nil
        lock.unlock()
        completion?()
        guard !already else { return }
        onClose?()
    }
}
