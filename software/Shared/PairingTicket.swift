import Foundation

/// The payload in the companion's pairing code. The phone scans it and connects.
struct PairingTicket: Equatable {
    var name: String
    var port: Int
    var code: String
    var hosts: [String]
    var computerId: String
    var platform: String = ""

    var urlString: String? {
        let hosts = hosts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let computerId = computerId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...65_535).contains(port), !code.isEmpty, !hosts.isEmpty || !computerId.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "openpointer"
        components.host = "pair"
        var items = [
            URLQueryItem(name: "v", value: "1"),
            URLQueryItem(name: "port", value: String(port)),
            URLQueryItem(name: "code", value: code),
        ]
        if !name.isEmpty {
            items.append(URLQueryItem(name: "name", value: name))
        }
        if !computerId.isEmpty {
            items.append(URLQueryItem(name: "id", value: computerId))
        }
        if !platform.isEmpty {
            items.append(URLQueryItem(name: "platform", value: platform))
        }
        items.append(contentsOf: hosts.map { URLQueryItem(name: "host", value: $0) })
        components.queryItems = items
        return components.url?.absoluteString
    }

    static func parse(_ raw: String) -> PairingTicket? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: text),
              components.scheme?.lowercased() == "openpointer",
              components.host?.lowercased() == "pair"
        else { return nil }
        let items = components.queryItems ?? []
        let hosts = items.filter { $0.name == "host" }.compactMap(\.value).filter { !$0.isEmpty }
        let computerId = items.first(where: { $0.name == "id" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let portText = items.first(where: { $0.name == "port" })?.value,
              let port = Int(portText),
              (1...65_535).contains(port),
              let code = items.first(where: { $0.name == "code" })?.value,
              !code.isEmpty,
              !hosts.isEmpty || !computerId.isEmpty
        else { return nil }
        let name = items.first(where: { $0.name == "name" })?.value ?? ""
        let platform = items.first(where: { $0.name == "platform" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return PairingTicket(name: name, port: port, code: code, hosts: hosts, computerId: computerId, platform: platform)
    }
}
