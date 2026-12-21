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
    // One setup per Mac, shared by every account (the battery belongs to the whole Mac).
    static let prefDir = "/Library/Preferences/BatteryManager"          // admins may write
    static let config = prefDir + "/config.json"
    static let appDir = "/Library/Application Support/BatteryManager"   // root only
    static let state = appDir + "/state"
    static let agentLog = "/var/log/batterymanager-agent.log"
    static let helperLog = "/var/log/batterymanager-helper.log"
    static let agentPlist = "/Library/LaunchDaemons/com.batterymanager.agent.plist"
    static let helperPlist = "/Library/LaunchDaemons/com.batterymanager.helper.plist"
    static var resources: String { Bundle.main.resourcePath ?? "" }
    // This account's settings from before settings were shared; Install migrates them.
    static let home = FileManager.default.homeDirectoryForCurrentUser.path
    static let perUserConfig = home + "/Library/Application Support/BatteryManager/config.json"
    static let perUserAgentPlist = home + "/Library/LaunchAgents/com.batterymanager.agent.plist"
}

enum SaveError: LocalizedError {
    case notWritable
    var errorDescription: String? {
        "settings can only be changed from an administrator account, once BatteryManager is installed (Setup > Install)"
    }
}

extension Config {
    static func load(_ path: String = Paths.config) -> Config? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? JSONDecoder().decode(Config.self, from: data)
    }

    func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(self)
    }

    /// Writes the shared settings. The atomic write replaces the file with one owned by this
    /// account, so reset it to group admin, mode 664, to keep it editable from every admin account.
    func save() throws {
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: Paths.prefDir) else { throw SaveError.notWritable }
        try encoded().write(to: URL(fileURLWithPath: Paths.config), options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o664, .groupOwnerAccountName: "admin"], ofItemAtPath: Paths.config)
    }
}
