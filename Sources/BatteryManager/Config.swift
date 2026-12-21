import Foundation

/// Mirrors config.json, which the background agent and lid helper read.
struct Config: Codable, Equatable {
    var managementEnabled = true
    var chargeLimit = 50
    var noDrain = true
    var lidAwake = true
    var macNotifications = true
    var restoreLimit = 80
    var drainRequest = 0
    var calibration = Calibration()
    var ntfy = Ntfy()

    struct Calibration: Codable, Equatable {
        var enabled = true
        var intervalMonths = 3
        var dischargeThreshold = 15

        init() {}
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
            intervalMonths = try c.decodeIfPresent(Int.self, forKey: .intervalMonths) ?? intervalMonths
            dischargeThreshold = try c.decodeIfPresent(Int.self, forKey: .dischargeThreshold) ?? dischargeThreshold
        }
    }

    struct Ntfy: Codable, Equatable {
        var enabled = false
        var url = ""

        init() {}
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
            url = try c.decodeIfPresent(String.self, forKey: .url) ?? url
        }
    }

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        managementEnabled = try c.decodeIfPresent(Bool.self, forKey: .managementEnabled) ?? managementEnabled
        chargeLimit = try c.decodeIfPresent(Int.self, forKey: .chargeLimit) ?? chargeLimit
        noDrain = try c.decodeIfPresent(Bool.self, forKey: .noDrain) ?? noDrain
        lidAwake = try c.decodeIfPresent(Bool.self, forKey: .lidAwake) ?? lidAwake
        macNotifications = try c.decodeIfPresent(Bool.self, forKey: .macNotifications) ?? macNotifications
        restoreLimit = try c.decodeIfPresent(Int.self, forKey: .restoreLimit) ?? restoreLimit
        drainRequest = try c.decodeIfPresent(Int.self, forKey: .drainRequest) ?? drainRequest
        calibration = try c.decodeIfPresent(Calibration.self, forKey: .calibration) ?? calibration
        ntfy = try c.decodeIfPresent(Ntfy.self, forKey: .ntfy) ?? ntfy
    }
}

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path
    static let supportDir = home + "/Library/Application Support/BatteryManager"
    static let config = supportDir + "/config.json"
    static let state = supportDir + "/state"
    static let agentLog = supportDir + "/agent.log"
    static let agentPlist = home + "/Library/LaunchAgents/com.batterymanager.agent.plist"
    static let helperPlist = "/Library/LaunchDaemons/com.batterymanager.helper.plist"
    static let helperLog = "/var/log/batterymanager-helper.log"
    static let agentLabel = "com.batterymanager.agent"
    static var resources: String { Bundle.main.resourcePath ?? "" }
    // Hand-made setup from before the app existed (migrated on install).
    static let legacySupportDir = home + "/Library/Application Support/BatteryKeeper"   // the app's former name
    static let legacyCalibrationPlist = home + "/Library/LaunchAgents/com.local.batt-calibrate.plist"
}

extension Config {
    static func load() -> Config? {
        guard let data = FileManager.default.contents(atPath: Paths.config) else { return nil }
        return try? JSONDecoder().decode(Config.self, from: data)
    }

    func save() throws {
        try FileManager.default.createDirectory(atPath: Paths.supportDir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: URL(fileURLWithPath: Paths.config), options: .atomic)
    }
}
