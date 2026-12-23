import Combine
import Foundation
import simd

struct SavedFocusFavorite: Codable, Equatable, Identifiable {
    var key: String
    var app: String
    var detail: String
    var icon: Data?

    var id: String { key }
}

struct AimPose: Codable, Equatable {
    var x: Double
    var y: Double
    var z: Double

    var vector: SIMD3<Double> { SIMD3(x, y, z) }

    init(_ vector: SIMD3<Double>) {
        let length = simd_length(vector)
        let unit = length > 0.0001 ? vector / length : SIMD3(0, 1, 0)
        x = unit.x
        y = unit.y
        z = unit.z
    }
}

struct SavedComputer: Codable, Equatable, Identifiable {
    var computerId: String
    var name: String
    var host: String
    var port: Int
    var authToken: String
    var hosts: [String]
    var platform: String
    var aim: AimPose?
    var aimFrame: String

    var id: String { computerId }
    var hasFusedAim: Bool { aim != nil && aimFrame == AimMath.frameName }

    init(computerId: String, name: String, host: String, port: Int, authToken: String, hosts: [String] = [], platform: String = "", aim: AimPose? = nil, aimFrame: String = "") {
        self.computerId = computerId
        self.name = name
        self.host = host
        self.port = port
        self.authToken = authToken
        self.hosts = hosts
        self.platform = platform
        self.aim = aim
        self.aimFrame = aimFrame
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        computerId = try container.decode(String.self, forKey: .computerId)
        name = try container.decode(String.self, forKey: .name)
        host = try container.decode(String.self, forKey: .host)
        port = try container.decode(Int.self, forKey: .port)
        authToken = try container.decode(String.self, forKey: .authToken)
        hosts = try container.decodeIfPresent([String].self, forKey: .hosts) ?? []
        platform = try container.decodeIfPresent(String.self, forKey: .platform) ?? ""
        aim = try container.decodeIfPresent(AimPose.self, forKey: .aim)
        aimFrame = try container.decodeIfPresent(String.self, forKey: .aimFrame) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(computerId, forKey: .computerId)
        try container.encode(name, forKey: .name)
        try container.encode(host, forKey: .host)
        try container.encode(port, forKey: .port)
        try container.encode(authToken, forKey: .authToken)
        try container.encode(hosts, forKey: .hosts)
        try container.encode(platform, forKey: .platform)
        try container.encodeIfPresent(aim, forKey: .aim)
        try container.encode(aimFrame, forKey: .aimFrame)
    }

    private enum CodingKeys: String, CodingKey {
        case computerId, name, host, port, authToken, hosts, platform, aim, aimFrame
    }
}

final class SettingsStore: ObservableObject {
    private enum Key {
        static let computer = "savedComputer"
        static let computers = "savedComputers"
        static let activeComputerId = "activeComputerId"
        static let clientId = "clientId"
        static let sensitivity = "sensitivity"
        static let acceleration = "acceleration"
        static let smoothing = "smoothing"
        static let deadZone = "deadZone"
        static let invertX = "invertX"
        static let invertY = "invertY"
        static let airMouseDefaultsVersion = "airMouseDefaultsVersion"
        static let rightHanded = "rightHanded"
        static let focusFavorites = "focusFavorites"
        static let focusFavoritesByComputer = "focusFavoritesByComputer"
        static let lastAppBuildStamp = "lastAppBuildStamp"
        static let lastCompanionBuildStamp = "lastCompanionBuildStamp"
        static let companionBuildStamps = "companionBuildStamps"
        static let pendingFocusReset = "pendingFocusReset"
    }

    @Published var savedComputers: [SavedComputer] {
        didSet { persist(savedComputers, key: Key.computers) }
    }

    @Published var activeComputerId: String {
        didSet {
            UserDefaults.standard.set(activeComputerId, forKey: Key.activeComputerId)
            if oldValue != activeComputerId {
                loadFavorites(for: activeComputerId)
            }
        }
    }

    var savedComputer: SavedComputer? {
        savedComputers.first { $0.computerId == activeComputerId } ?? savedComputers.first
    }

    @Published var sensitivity: Double {
        didSet { UserDefaults.standard.set(sensitivity, forKey: Key.sensitivity) }
    }

    @Published var acceleration: Double {
        didSet { UserDefaults.standard.set(acceleration, forKey: Key.acceleration) }
    }

    @Published var smoothing: Double {
        didSet { UserDefaults.standard.set(smoothing, forKey: Key.smoothing) }
    }

    @Published var deadZone: Double {
        didSet { UserDefaults.standard.set(deadZone, forKey: Key.deadZone) }
    }

    @Published var invertX: Bool {
        didSet { UserDefaults.standard.set(invertX, forKey: Key.invertX) }
    }

    @Published var invertY: Bool {
        didSet { UserDefaults.standard.set(invertY, forKey: Key.invertY) }
    }

    @Published var rightHanded: Bool {
        didSet { UserDefaults.standard.set(rightHanded, forKey: Key.rightHanded) }
    }

    @Published var focusFavorites: [SavedFocusFavorite] {
        didSet { persistFavorites() }
    }

    private(set) var pendingFocusReset: Bool
    private var lastCompanionBuildStamp: String
    private var favoritesByComputer: [String: [SavedFocusFavorite]] = [:]
    private var companionBuildStamps: [String: String] = [:]

    let clientId: String

    var hasSavedComputer: Bool { !savedComputers.isEmpty }

    var calibratedComputers: [SavedComputer] {
        savedComputers.filter(\.hasFusedAim)
    }

    var needsPointingCalibration: Bool {
        savedComputers.count > 1 && savedComputers.contains { !$0.hasFusedAim }
    }

    init() {
        let defaults = UserDefaults.standard
        favoritesByComputer = [:]
        companionBuildStamps = [:]
        if let existing = defaults.string(forKey: Key.clientId), !existing.isEmpty {
            clientId = existing
        } else {
            clientId = UUID().uuidString
            defaults.set(clientId, forKey: Key.clientId)
        }

        let computers: [SavedComputer]
        if
            let data = defaults.data(forKey: Key.computers),
            let decoded = try? JSONDecoder().decode([SavedComputer].self, from: data)
        {
            computers = decoded
        } else if
            let data = defaults.data(forKey: Key.computer),
            let computer = try? JSONDecoder().decode(SavedComputer.self, from: data)
        {
            computers = [computer]
        } else {
            computers = []
        }
        savedComputers = computers
        if defaults.data(forKey: Key.computers) == nil, !computers.isEmpty,
           let data = try? JSONEncoder().encode(computers) {
            defaults.set(data, forKey: Key.computers)
        }
        let storedActive = defaults.string(forKey: Key.activeComputerId) ?? ""
        if computers.contains(where: { $0.computerId == storedActive }) {
            activeComputerId = storedActive
        } else {
            activeComputerId = computers.first?.computerId ?? ""
        }

        let defaultsVersion = defaults.integer(forKey: Key.airMouseDefaultsVersion)
        if defaultsVersion < 2 {
            defaults.removeObject(forKey: Key.sensitivity)
            defaults.removeObject(forKey: Key.acceleration)
            defaults.removeObject(forKey: Key.smoothing)
            defaults.removeObject(forKey: Key.deadZone)
        }
        if defaultsVersion < 3 {
            defaults.set(false, forKey: Key.invertY)
        }
        if defaultsVersion < 4 {
            defaults.set(4, forKey: Key.airMouseDefaultsVersion)
            defaults.removeObject(forKey: Key.sensitivity)
            defaults.set(1.0, forKey: Key.acceleration)
        }
        if defaultsVersion < 5 {
            defaults.set(5, forKey: Key.airMouseDefaultsVersion)
            defaults.removeObject(forKey: Key.smoothing)
        }

        sensitivity = defaults.object(forKey: Key.sensitivity) as? Double ?? 1.0
        acceleration = defaults.object(forKey: Key.acceleration) as? Double ?? 1.0
        smoothing = defaults.object(forKey: Key.smoothing) as? Double ?? 0.36
        deadZone = defaults.object(forKey: Key.deadZone) as? Double ?? 0.03
        invertX = defaults.bool(forKey: Key.invertX)
        invertY = defaults.bool(forKey: Key.invertY)
        rightHanded = defaults.object(forKey: Key.rightHanded) as? Bool ?? true
        lastCompanionBuildStamp = defaults.string(forKey: Key.lastCompanionBuildStamp) ?? ""

        let stamp = AppBuildStamp.current
        let lastStamp = defaults.string(forKey: Key.lastAppBuildStamp) ?? ""
        if lastStamp != stamp {
            defaults.set(stamp, forKey: Key.lastAppBuildStamp)
            defaults.set(true, forKey: Key.pendingFocusReset)
            defaults.removeObject(forKey: Key.focusFavorites)
            pendingFocusReset = true
            favoritesByComputer = [:]
            focusFavorites = []
        } else {
            pendingFocusReset = defaults.bool(forKey: Key.pendingFocusReset)
            if let data = defaults.data(forKey: Key.focusFavoritesByComputer),
               let saved = try? JSONDecoder().decode([String: [SavedFocusFavorite]].self, from: data) {
                favoritesByComputer = saved
            } else if let data = defaults.data(forKey: Key.focusFavorites),
                      let saved = try? JSONDecoder().decode([SavedFocusFavorite].self, from: data),
                      let computerId = computers.first?.computerId {
                favoritesByComputer = [computerId: saved]
            }
            let activeId = computers.contains(where: { $0.computerId == storedActive }) ? storedActive : (computers.first?.computerId ?? "")
            focusFavorites = favoritesByComputer[activeId] ?? []
        }
        if let data = defaults.data(forKey: Key.companionBuildStamps),
           let stamps = try? JSONDecoder().decode([String: String].self, from: data) {
            companionBuildStamps = stamps
        }
        let activeId = computers.contains(where: { $0.computerId == storedActive }) ? storedActive : (computers.first?.computerId ?? "")
        lastCompanionBuildStamp = companionBuildStamps[activeId] ?? lastCompanionBuildStamp
    }

    func markFocusResetSent() {
        guard pendingFocusReset else { return }
        pendingFocusReset = false
        UserDefaults.standard.set(false, forKey: Key.pendingFocusReset)
    }

    func applyCompanionBuildStamp(_ stamp: String) {
        guard !stamp.isEmpty else { return }
        let previous = companionBuildStamps[activeComputerId] ?? ""
        guard stamp != previous else { return }
        if !previous.isEmpty {
            focusFavorites = []
        }
        companionBuildStamps[activeComputerId] = stamp
        lastCompanionBuildStamp = stamp
        persist(companionBuildStamps, key: Key.companionBuildStamps)
        UserDefaults.standard.set(stamp, forKey: Key.lastCompanionBuildStamp)
    }

    func toggleFocusFavorite(_ target: FocusTarget) {
        let identity = target.identity
        guard !identity.isEmpty else { return }
        if let index = focusFavorites.firstIndex(where: { $0.key == identity }) {
            focusFavorites.remove(at: index)
        } else if focusFavorites.count < 6 {
            focusFavorites.append(
                SavedFocusFavorite(key: identity, app: target.app, detail: target.detail, icon: target.icon)
            )
        }
    }

    func remember(computerId: String, name: String, host: String, hosts: [String], port: Int, auth: String, platform: String = "") {
        var ordered = hosts.filter { !$0.isEmpty }
        if !host.isEmpty {
            ordered.removeAll { $0 == host }
            ordered.insert(host, at: 0)
        }
        let previous = savedComputers.first { $0.computerId == computerId }
        let computer = SavedComputer(
            computerId: computerId,
            name: name,
            host: host,
            port: port,
            authToken: auth,
            hosts: ordered,
            platform: platform,
            aim: previous?.aim,
            aimFrame: previous?.aimFrame ?? ""
        )
        if let index = savedComputers.firstIndex(where: { $0.computerId == computerId }) {
            savedComputers[index] = computer
        } else {
            savedComputers.append(computer)
        }
        if activeComputerId != computerId {
            persistFavorites()
        }
        activeComputerId = computerId
    }

    func forgetComputer() {
        forgetComputer(id: activeComputerId)
    }

    func forgetComputer(id: String) {
        savedComputers.removeAll { $0.computerId == id }
        favoritesByComputer[id] = nil
        companionBuildStamps[id] = nil
        persistFavorites()
        persist(companionBuildStamps, key: Key.companionBuildStamps)
        if activeComputerId == id {
            activeComputerId = savedComputers.first?.computerId ?? ""
        }
    }

    func selectComputer(id: String) {
        guard savedComputers.contains(where: { $0.computerId == id }) else { return }
        if activeComputerId != id {
            persistFavorites()
        }
        activeComputerId = id
    }

    func renameSavedComputer(_ name: String) {
        renameComputer(id: activeComputerId, name: name)
    }

    func renameComputer(id: String, name: String) {
        guard let index = savedComputers.firstIndex(where: { $0.computerId == id }) else { return }
        guard savedComputers[index].name != name else { return }
        savedComputers[index].name = name
    }

    func setAim(_ pose: AimPose, for computerId: String) {
        guard let index = savedComputers.firstIndex(where: { $0.computerId == computerId }) else { return }
        savedComputers[index].aim = pose
        savedComputers[index].aimFrame = AimMath.frameName
    }

    func computer(id: String) -> SavedComputer? {
        savedComputers.first { $0.computerId == id }
    }

    private func loadFavorites(for computerId: String) {
        lastCompanionBuildStamp = companionBuildStamps[computerId] ?? ""
        focusFavorites = favoritesByComputer[computerId] ?? []
    }

    private func persistFavorites() {
        if !activeComputerId.isEmpty {
            favoritesByComputer[activeComputerId] = focusFavorites
        }
        persist(favoritesByComputer, key: Key.focusFavoritesByComputer)
    }

    private func persist(_ favorites: [SavedFocusFavorite], key: String) {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func persist(_ stamps: [String: String], key: String) {
        if let data = try? JSONEncoder().encode(stamps) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func persist(_ favorites: [String: [SavedFocusFavorite]], key: String) {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func persist(_ computers: [SavedComputer], key: String) {
        if computers.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: Key.computer)
        } else if let data = try? JSONEncoder().encode(computers) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
