import Foundation

enum ProtocolVersion {
    static let current = 1
}

enum MessageType: String {
    case hello
    case helloAck = "hello_ack"
    case mouseMove = "mouse_move"
    case mouseDown = "mouse_down"
    case mouseUp = "mouse_up"
    case mouseClick = "mouse_click"
    case tapAnchor = "tap_anchor"
    case tapRestore = "tap_restore"
    case tapCancel = "tap_cancel"
    case scroll
    case text
    case key
    case undoInsert = "undo_insert"
    case image
    case focusTargets = "focus_targets"
    case focusTarget = "focus_target"
    case mute
    case ping
    case pong
    case error
    case zoom
    case computerName = "computer_name"
    case search
    case disconnect
}

struct FocusTarget: Identifiable, Equatable, Hashable {
    var id: String
    var key: String
    var app: String
    var detail: String
    var isField: Bool
    var isCurrent: Bool
    var icon: Data?

    var identity: String { key.isEmpty ? id : key }

    init(id: String, key: String = "", app: String, detail: String, isField: Bool, isCurrent: Bool = false, icon: Data? = nil) {
        self.id = id
        self.key = key.isEmpty ? id : key
        self.app = app
        self.detail = detail
        self.isField = isField
        self.isCurrent = isCurrent
        self.icon = icon
    }

    init?(object: [String: Any]) {
        let id = string(object, "id")
        let app = string(object, "app")
        guard !id.isEmpty, !app.isEmpty else { return nil }
        self.id = id
        let rawKey = string(object, "key")
        self.key = rawKey.isEmpty ? id : rawKey
        self.app = app
        self.detail = string(object, "detail")
        self.isField = bool(object, "field")
        self.isCurrent = bool(object, "current")
        if let raw = object["icon"] as? String, let data = Data(base64Encoded: raw), !data.isEmpty {
            self.icon = data
        } else {
            self.icon = nil
        }
    }
}

enum MouseButtonName: String {
    case left
    case right
    case middle
}

enum ModifierName: String {
    case ctrl = "CTRL"
    case alt = "ALT"
    case shift = "SHIFT"
    case meta = "META"
}

enum TextInsertMode: String {
    case type
    case replace
}

enum Command {
    case hello(clientId: String, name: String, auth: String, resetFocus: Bool, computerId: String, pair: Bool)
    case helloAck(ok: Bool, computerId: String, computerName: String, protocolVersion: Int, buildStamp: String, platform: String)
    case mouseMove(dx: Double, dy: Double)
    case mouseDown(button: MouseButtonName)
    case mouseUp(button: MouseButtonName)
    case mouseClick(button: MouseButtonName, count: Int)
    /// The cursor position when a tap began. A later restore puts a nudged pointer back there.
    case tapAnchor
    case tapRestore
    case tapCancel
    case scroll(dx: Double, dy: Double)
    case text(String, mode: TextInsertMode)
    case key(key: String, modifiers: [ModifierName])
    case undoInsert
    case image(mime: String, data: Data)
    case focusTargets([FocusTarget])
    case focusTarget(id: String)
    case mute(on: Bool)
    case ping
    case pong
    case error(code: String, message: String)
    /// Show or hide the magnifying lens. Amount is 0 at the start of the upward hold and 1 at full travel.
    case zoom(on: Bool, amount: Double)
    /// The companion renamed this computer. The phone keeps the saved name in step.
    case computerName(String)
    /// Open Spotlight on macOS, Windows Search on Windows, or GNOME search on Linux.
    case search
    /// The companion ended this session on purpose. The phone stays disconnected.
    case disconnect

    static func parse(_ data: Data) -> Command? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rawType = object["type"] as? String,
            let type = MessageType(rawValue: rawType)
        else {
            return nil
        }

        switch type {
        case .hello:
            return .hello(
                clientId: string(object, "clientId"),
                name: string(object, "name"),
                auth: string(object, "auth"),
                resetFocus: bool(object, "resetFocus"),
                computerId: string(object, "computerId"),
                pair: bool(object, "pair")
            )
        case .helloAck:
            return .helloAck(
                ok: bool(object, "ok"),
                computerId: string(object, "computerId"),
                computerName: string(object, "computerName"),
                protocolVersion: int(object, "protocol", fallback: ProtocolVersion.current),
                buildStamp: string(object, "buildStamp"),
                platform: string(object, "platform")
            )
        case .mouseMove:
            return .mouseMove(dx: number(object, "dx"), dy: number(object, "dy"))
        case .mouseDown:
            return .mouseDown(button: button(object))
        case .mouseUp:
            return .mouseUp(button: button(object))
        case .mouseClick:
            return .mouseClick(button: button(object), count: max(1, int(object, "count", fallback: 1)))
        case .tapAnchor:
            return .tapAnchor
        case .tapRestore:
            return .tapRestore
        case .tapCancel:
            return .tapCancel
        case .scroll:
            return .scroll(dx: number(object, "dx"), dy: number(object, "dy"))
        case .text:
            let mode = TextInsertMode(rawValue: string(object, "mode")) ?? .type
            return .text(string(object, "text"), mode: mode)
        case .key:
            let modifiers = (object["modifiers"] as? [String] ?? []).compactMap(ModifierName.init(rawValue:))
            return .key(key: string(object, "key"), modifiers: modifiers)
        case .undoInsert:
            return .undoInsert
        case .image:
            let payload = Data(base64Encoded: string(object, "data")) ?? Data()
            guard !payload.isEmpty else { return nil }
            return .image(mime: string(object, "mime"), data: payload)
        case .focusTargets:
            let raw = object["items"] as? [Any] ?? []
            return .focusTargets(raw.compactMap { item in
                guard let dict = item as? [String: Any] else { return nil }
                return FocusTarget(object: dict)
            })
        case .focusTarget:
            let id = string(object, "id")
            guard !id.isEmpty else { return nil }
            return .focusTarget(id: id)
        case .mute:
            return .mute(on: bool(object, "on"))
        case .ping:
            return .ping
        case .pong:
            return .pong
        case .error:
            return .error(code: string(object, "code"), message: string(object, "message"))
        case .zoom:
            let on = bool(object, "on")
            let amount = object["amount"] == nil ? 0 : min(max(number(object, "amount"), 0), 1)
            return .zoom(on: on, amount: amount)
        case .computerName:
            let name = string(object, "name")
            guard !name.isEmpty else { return nil }
            return .computerName(name)
        case .search:
            return .search
        case .disconnect:
            return .disconnect
        }
    }
}

enum ProtocolCodec {
    static func mouseMove(dx: Double, dy: Double) -> String {
        "{\"v\":1,\"type\":\"mouse_move\",\"dx\":\(fmt(dx)),\"dy\":\(fmt(dy))}"
    }

    static func mouseClick(button: MouseButtonName, count: Int = 1) -> String {
        "{\"v\":1,\"type\":\"mouse_click\",\"button\":\"\(button.rawValue)\",\"count\":\(count)}"
    }

    static func tapAnchor() -> String {
        "{\"v\":1,\"type\":\"tap_anchor\"}"
    }

    static func tapRestore() -> String {
        "{\"v\":1,\"type\":\"tap_restore\"}"
    }

    static func tapCancel() -> String {
        "{\"v\":1,\"type\":\"tap_cancel\"}"
    }

    static func mouseDown(button: MouseButtonName) -> String {
        "{\"v\":1,\"type\":\"mouse_down\",\"button\":\"\(button.rawValue)\"}"
    }

    static func mouseUp(button: MouseButtonName) -> String {
        "{\"v\":1,\"type\":\"mouse_up\",\"button\":\"\(button.rawValue)\"}"
    }

    static func scroll(dx: Double, dy: Double) -> String {
        "{\"v\":1,\"type\":\"scroll\",\"dx\":\(fmt(dx)),\"dy\":\(fmt(dy))}"
    }

    static func text(_ text: String, mode: TextInsertMode = .type) -> String {
        json([
            "v": 1,
            "type": MessageType.text.rawValue,
            "text": text,
            "mode": mode.rawValue
        ])
    }

    static func key(_ key: String, modifiers: [ModifierName] = []) -> String {
        json([
            "v": 1,
            "type": MessageType.key.rawValue,
            "key": key,
            "modifiers": modifiers.map(\.rawValue)
        ])
    }

    static func image(jpeg data: Data) -> String {
        json([
            "v": 1,
            "type": MessageType.image.rawValue,
            "mime": "image/jpeg",
            "data": data.base64EncodedString()
        ])
    }

    static func focusTargets(_ items: [FocusTarget]) -> String {
        json([
            "v": 1,
            "type": MessageType.focusTargets.rawValue,
            "items": items.map { item -> [String: Any] in
                var object: [String: Any] = [
                    "id": item.id,
                    "key": item.identity,
                    "app": item.app,
                    "detail": item.detail,
                    "field": item.isField,
                    "current": item.isCurrent
                ]
                if let icon = item.icon, !icon.isEmpty {
                    object["icon"] = icon.base64EncodedString()
                }
                return object
            }
        ])
    }

    static func focusTarget(id: String) -> String {
        json([
            "v": 1,
            "type": MessageType.focusTarget.rawValue,
            "id": id
        ])
    }

    static func mute(on: Bool) -> String {
        json([
            "v": 1,
            "type": MessageType.mute.rawValue,
            "on": on
        ])
    }

    static func search() -> String {
        "{\"v\":1,\"type\":\"search\"}"
    }

    static func hello(clientId: String, name: String, auth: String, resetFocus: Bool = false, computerId: String = "", pair: Bool = false) -> String {
        var object: [String: Any] = [
            "v": 1,
            "type": MessageType.hello.rawValue,
            "clientId": clientId,
            "name": name,
            "auth": auth
        ]
        if resetFocus {
            object["resetFocus"] = true
        }
        if pair {
            object["pair"] = true
        }
        let computerId = computerId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !computerId.isEmpty {
            object["computerId"] = computerId
        }
        return json(object)
    }

    static func computerName(_ name: String) -> String {
        json([
            "v": 1,
            "type": MessageType.computerName.rawValue,
            "name": name
        ])
    }

    static func helloAck(computerId: String, computerName: String, buildStamp: String = AppBuildStamp.current) -> String {
        json([
            "v": 1,
            "type": MessageType.helloAck.rawValue,
            "ok": true,
            "computerId": computerId,
            "computerName": computerName,
            "protocol": ProtocolVersion.current,
            "buildStamp": buildStamp,
            "platform": "macos"
        ])
    }

    static func error(code: String, message: String) -> String {
        json([
            "v": 1,
            "type": MessageType.error.rawValue,
            "code": code,
            "message": message
        ])
    }

    static func zoom(on: Bool, amount: Double = 0) -> String {
        guard on else { return "{\"v\":1,\"type\":\"zoom\",\"on\":false}" }
        let held = min(max(amount, 0), 1)
        return "{\"v\":1,\"type\":\"zoom\",\"on\":true,\"amount\":\(String(format: "%.3f", held))}"
    }

    static func pong() -> String { "{\"v\":1,\"type\":\"pong\"}" }

    static func disconnect() -> String { "{\"v\":1,\"type\":\"disconnect\"}" }

    private static func fmt(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    private static func json(_ object: [String: Any]) -> String {
        guard
            let data = try? JSONSerialization.data(withJSONObject: object, options: []),
            let text = String(data: data, encoding: .utf8)
        else {
            return "{\"v\":1,\"type\":\"error\",\"code\":\"encode\",\"message\":\"failed\"}"
        }
        return text
    }
}

private func string(_ object: [String: Any], _ key: String) -> String {
    object[key] as? String ?? ""
}

private func bool(_ object: [String: Any], _ key: String) -> Bool {
    if let value = object[key] as? Bool { return value }
    if let number = object[key] as? NSNumber { return number.boolValue }
    return false
}

private func number(_ object: [String: Any], _ key: String) -> Double {
    if let value = object[key] as? Double { return value }
    if let value = object[key] as? Int { return Double(value) }
    if let value = object[key] as? NSNumber { return value.doubleValue }
    if let value = object[key] as? String { return Double(value) ?? 0 }
    return 0
}

private func int(_ object: [String: Any], _ key: String, fallback: Int) -> Int {
    if let value = object[key] as? Int { return value }
    if let value = object[key] as? Double { return Int(value) }
    if let value = object[key] as? NSNumber { return value.intValue }
    return fallback
}

private func button(_ object: [String: Any]) -> MouseButtonName {
    MouseButtonName(rawValue: string(object, "button")) ?? .left
}
