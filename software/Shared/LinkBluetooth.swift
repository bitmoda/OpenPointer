import CoreBluetooth
import Foundation

/// Phone-to-companion Bluetooth link. Wi-Fi stays the first choice when both devices share a network.
enum LinkBluetooth {
    static let service = CBUUID(string: "A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F48")
    static let command = CBUUID(string: "A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F49")
    static let event = CBUUID(string: "A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F4A")
    /// Readable computer id. macOS often omits the advertised name, so the phone confirms the Mac after connecting.
    static let identity = CBUUID(string: "A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F4B")

    static func advertisedName(for computerId: String) -> String {
        "OPMac-\(shortId(computerId))"
    }

    static func computerId(fromServiceData data: Data) -> String? {
        guard data.count == 16 else { return nil }
        let uuid = data.withUnsafeBytes { raw -> UUID in
            let bytes = raw.bindMemory(to: UInt8.self)
            return UUID(uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3],
                bytes[4], bytes[5], bytes[6], bytes[7],
                bytes[8], bytes[9], bytes[10], bytes[11],
                bytes[12], bytes[13], bytes[14], bytes[15]
            ))
        }
        return uuid.uuidString
    }

    static func matches(_ computerId: String, advertisement: [String: Any]) -> Bool {
        guard !computerId.isEmpty else { return false }
        if let data = (advertisement[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data])?[service],
           let found = Self.computerId(fromServiceData: data),
           found.caseInsensitiveCompare(computerId) == .orderedSame {
            return true
        }
        let name = advertisement[CBAdvertisementDataLocalNameKey] as? String
        if name == advertisedName(for: computerId) { return true }
        // A different OpenPointer name is another Mac. Any other name, or no name, is checked after connecting.
        if let name, name.hasPrefix("OPMac-") { return false }
        return true
    }

    private static func shortId(_ computerId: String) -> String {
        let hex = computerId.replacingOccurrences(of: "-", with: "").uppercased()
        if hex.count >= 8 { return String(hex.prefix(8)) }
        return hex.isEmpty ? "COMPANION" : hex
    }
}

/// Length-prefixed UTF-8 frames. Bluetooth writes arrive in pieces smaller than one JSON message.
enum LinkFraming {
    static let maxPayload = 4 * 1024 * 1024

    static func encode(_ text: String) -> Data {
        let payload = Data(text.utf8)
        var length = UInt32(payload.count).bigEndian
        var data = Data(bytes: &length, count: 4)
        data.append(payload)
        return data
    }

    static func pop(from buffer: inout Data) -> String? {
        guard buffer.count >= 4 else { return nil }
        let length = buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard length >= 0, length <= maxPayload else {
            buffer.removeAll()
            return nil
        }
        guard buffer.count >= 4 + length else { return nil }
        let payload = buffer.subdata(in: 4..<(4 + length))
        buffer.removeSubrange(0..<(4 + length))
        return String(data: payload, encoding: .utf8)
    }
}
