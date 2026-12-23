import Darwin
import Foundation

struct BrowserProfile {
    /// Stable token for the carousel key (`Default`, `Profile 1`, or a display name).
    var token: String
    /// Shown under the app name. Empty for a single default profile.
    var detail: String
}

enum BrowserIdentity {
    static func resolve(bundleId: String, pid: pid_t, windowTitle: String) -> BrowserProfile? {
        guard let browser = ChromiumBrowser(bundleId: bundleId) else { return nil }

        let args = processArguments(pid: pid)
        let directory = argumentValue(args, prefix: "--profile-directory=") ?? "Default"
        let names = profileNames(in: browser.supportFolder)
        let fromTitle = profileName(in: windowTitle, suffixes: browser.titleSuffixes, known: Set(names.values))
        let token: String = {
            if directory != "Default" { return directory }
            if let fromTitle, let match = names.first(where: { $0.value.caseInsensitiveCompare(fromTitle) == .orderedSame }) {
                return match.key
            }
            return "Default"
        }()
        let display = names[token] ?? fromTitle
        let detail = names.count <= 1 && token == "Default" ? "" : (display ?? "")
        return BrowserProfile(token: token, detail: detail)
    }

    private static var nameCache: [String: (at: Date, names: [String: String])] = [:]

    private static func profileNames(in supportFolder: String) -> [String: String] {
        if let cached = nameCache[supportFolder], Date().timeIntervalSince(cached.at) < 20 {
            return cached.names
        }
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(supportFolder)/Local State")
        guard
            let data = try? Data(contentsOf: url),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let profile = json["profile"] as? [String: Any],
            let cache = profile["info_cache"] as? [String: Any]
        else {
            nameCache[supportFolder] = (Date(), [:])
            return [:]
        }

        var names: [String: String] = [:]
        for (directory, raw) in cache {
            guard let info = raw as? [String: Any] else { continue }
            let name = [info["shortcut_name"], info["name"], info["gaia_given_name"], info["gaia_name"]]
                .compactMap { $0 as? String }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            names[directory] = name ?? directory
        }
        nameCache[supportFolder] = (Date(), names)
        return names
    }

    private static func profileName(in title: String, suffixes: [String], known: Set<String>) -> String? {
        var trimmed = title
        for suffix in suffixes {
            if let range = trimmed.range(of: suffix, options: [.anchored, .backwards, .caseInsensitive]) {
                trimmed = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        let ranked = known.sorted { $0.count > $1.count }
        for name in ranked {
            if trimmed == name { return name }
            if trimmed.hasSuffix(" - \(name)") { return name }
        }
        return nil
    }

    private static func argumentValue(_ args: [String], prefix: String) -> String? {
        for arg in args {
            if arg.hasPrefix(prefix) {
                let value = String(arg.dropFirst(prefix.count))
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    private static func processArguments(pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        let ok = buffer.withUnsafeMutableBytes { raw in
            sysctl(&mib, u_int(mib.count), raw.baseAddress, &size, nil, 0) == 0
        }
        guard ok, size > 4 else { return [] }

        let argc = buffer.prefix(4).withUnsafeBytes { ptr in
            ptr.load(as: Int32.self)
        }
        var index = 4
        while index < buffer.count, buffer[index] != 0 { index += 1 }
        while index < buffer.count, buffer[index] == 0 { index += 1 }

        var args: [String] = []
        for _ in 0..<max(Int(argc), 0) {
            let start = index
            while index < buffer.count, buffer[index] != 0 { index += 1 }
            if index > start, let arg = String(bytes: buffer[start..<index], encoding: .utf8) {
                args.append(arg)
            }
            index += 1
            if index >= buffer.count { break }
        }
        return args
    }
}

private struct ChromiumBrowser {
    var supportFolder: String
    var titleSuffixes: [String]

    init?(bundleId: String) {
        switch bundleId {
        case "com.google.Chrome":
            supportFolder = "Google/Chrome"
            titleSuffixes = [" - Google Chrome", " \u{2013} Google Chrome"]
        case "com.google.Chrome.beta":
            supportFolder = "Google/Chrome Beta"
            titleSuffixes = [" - Google Chrome", " \u{2013} Google Chrome"]
        case "com.google.Chrome.dev":
            supportFolder = "Google/Chrome Dev"
            titleSuffixes = [" - Google Chrome", " \u{2013} Google Chrome"]
        case "com.google.Chrome.canary":
            supportFolder = "Google/Chrome Canary"
            titleSuffixes = [" - Google Chrome Canary", " - Google Chrome"]
        case "com.microsoft.edgemac":
            supportFolder = "Microsoft Edge"
            titleSuffixes = [" - Microsoft Edge", " \u{2013} Microsoft Edge"]
        case "com.brave.Browser":
            supportFolder = "BraveSoftware/Brave-Browser"
            titleSuffixes = [" - Brave", " \u{2013} Brave"]
        default:
            return nil
        }
    }
}
