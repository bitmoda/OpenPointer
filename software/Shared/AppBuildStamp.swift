import Foundation

enum AppBuildStamp {
    static var current: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let modified = (try? Bundle.main.executableURL?
            .resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate)?
            .timeIntervalSince1970 ?? 0
        return "\(version).\(build).\(Int(modified))"
    }
}
