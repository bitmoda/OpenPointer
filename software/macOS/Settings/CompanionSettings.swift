import Foundation

final class CompanionSettings: ObservableObject {
    private enum Key {
        static let computerId = "computerId"
        static let computerName = "computerName"
        static let port = "port"
        static let pin = "pin"
        static let launchAtLogin = "launchAtLogin"
    }

    let computerId: String

    var onComputerNameChange: ((String) -> Void)?

    @Published var computerName: String {
        didSet {
            UserDefaults.standard.set(computerName, forKey: Key.computerName)
            onComputerNameChange?(computerName)
        }
    }

    func normalizedComputerName() -> String {
        let trimmed = computerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = trimmed.isEmpty ? (Host.current().localizedName ?? "Mac") : trimmed
        return String(resolved.prefix(64))
    }

    @Published var port: Int {
        didSet { UserDefaults.standard.set(port, forKey: Key.port) }
    }

    @Published var pin: String {
        didSet { UserDefaults.standard.set(pin, forKey: Key.pin) }
    }

    @Published var launchAtLogin: Bool {
        didSet { UserDefaults.standard.set(launchAtLogin, forKey: Key.launchAtLogin) }
    }

    init() {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: Key.computerId), !existing.isEmpty {
            computerId = existing
        } else {
            computerId = UUID().uuidString
            defaults.set(computerId, forKey: Key.computerId)
        }

        computerName = defaults.string(forKey: Key.computerName) ?? Host.current().localizedName ?? "Mac"
        port = defaults.object(forKey: Key.port) as? Int ?? 48123
        pin = defaults.string(forKey: Key.pin) ?? Self.makePIN()
        launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
        if defaults.string(forKey: Key.pin) == nil {
            defaults.set(pin, forKey: Key.pin)
        }
    }

    func regeneratePIN() {
        pin = Self.makePIN()
    }

    private static func makePIN() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }
}
