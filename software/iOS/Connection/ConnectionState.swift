import Foundation

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case authenticating
    case connected(computerName: String)
    case reconnecting(attempt: Int)

    var title: String {
        switch self {
        case .disconnected:
            return "Not connected"
        case .connecting:
            return "Connecting…"
        case .authenticating:
            return "Authenticating…"
        case .connected(let name):
            return "Connected: \(name)"
        case .reconnecting(let attempt):
            return attempt > 1 ? "Reconnecting… (\(attempt))" : "Reconnecting…"
        }
    }

    var isActive: Bool {
        switch self {
        case .connected: return true
        default: return false
        }
    }
}
