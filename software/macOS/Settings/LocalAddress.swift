import Darwin
import Foundation

struct NetworkAddress: Identifiable {
    var id: String { "\(interface)-\(ip)" }
    let interface: String
    let ip: String
}

enum LocalAddress {
    static func allIPv4() -> [NetworkAddress] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        var results: [NetworkAddress] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let name = String(cString: interface.ifa_name)
            pointer = interface.ifa_next

            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard interface.ifa_addr?.pointee.sa_family == UInt8(AF_INET) else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard
                let addr = interface.ifa_addr,
                getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0
            else {
                continue
            }

            let ip = String(cString: hostname)
            guard ip != "127.0.0.1", !ip.hasPrefix("169.254.") else { continue }
            results.append(NetworkAddress(interface: name, ip: ip))
        }

        return results.sorted { lhs, rhs in
            rank(lhs) < rank(rhs)
        }
    }

    private static func rank(_ address: NetworkAddress) -> Int {
        if address.interface == "en0" { return 0 }
        if address.ip.hasPrefix("192.168.") { return 1 }
        if address.ip.hasPrefix("10.") { return 2 }
        return 3
    }
}
