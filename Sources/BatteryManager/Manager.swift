import Foundation
import ServiceManagement
import SwiftUI

/// Live state of the battery and the BatteryManager components.
struct Status {
    var brewInstalled = false
    var battInstalled = false
    var daemonRunning = false
    var agentInstalled = false
    var agentRunning = false
    var helperInstalled = false
    var helperRunning = false
    var legacyPresent = false

    var charge: Int?
    var state = "—"
    var limit: Int?
    var adapterEnabled = true
    var noDrain = "—"
    var health = "—"
    var cycles = "—"
    var plugged = false
    var lidClosed = false
    var sleepDisabled = false
    var calibrationPhase = "—"
    var draining = false
    var lastCalibration = "—"

    var fullyInstalled: Bool { battInstalled && daemonRunning && agentRunning && helperRunning }
}

@MainActor
final class Manager: ObservableObject {
    @Published var config = Config()        // edited in the UI
    @Published var saved = Config()         // what is deployed
    @Published var status = Status()
    @Published var busy: String?
    @Published var message = ""
    @Published var drainAfterApply = true
    @Published var uninstallBatt = false
    @Published var confirmRemove = false
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var timer: Timer?

    init() {
        if let c = Config.load() { config = c; saved = c }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var hasChanges: Bool { config != saved }

    // MARK: Status

    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let s = Manager.gatherStatus()
            DispatchQueue.main.async { self.status = s }
        }
    }

    nonisolated static func gatherStatus() -> Status {
        var s = Status()
        let fm = FileManager.default
        s.brewInstalled = fm.isExecutableFile(atPath: Shell.brew)
        s.battInstalled = fm.isExecutableFile(atPath: Shell.batt)
        s.agentInstalled = fm.fileExists(atPath: Paths.agentPlist)
        s.helperInstalled = fm.fileExists(atPath: Paths.helperPlist)
        s.legacyPresent = fm.fileExists(atPath: "/Library/LaunchDaemons/com.local.lidawake.plist")
            || fm.fileExists(atPath: Paths.legacyCalibrationPlist)
        s.agentRunning = Shell.run("/bin/launchctl", ["print", "gui/\(getuid())/\(Paths.agentLabel)"]).out.contains("state = running")
        s.helperRunning = Shell.run("/bin/launchctl", ["print", "system/com.batterymanager.helper"]).out.contains("state = running")

        if s.battInstalled {
            let st = Shell.run(Shell.batt, ["status"])
            s.daemonRunning = st.code == 0 && !st.out.contains("daemon not running")
            if s.daemonRunning {
                let o = st.out
                s.charge = Int(field(o, "Current charge")?.replacingOccurrences(of: "%", with: "") ?? "")
                s.state = field(o, "State") ?? "—"
                s.limit = Int(field(o, "Upper limit")?.replacingOccurrences(of: "%", with: "") ?? "")
                s.adapterEnabled = field(o, "Use power adapter") != "✘"
                s.noDrain = field(o, "No-drain (powerd)") ?? "—"
                if let full = field(o, "Full capacity"), let pct = full.split(separator: "(").last {
                    s.health = String(pct.dropLast())
                }
                s.calibrationPhase = field(Shell.run(Shell.batt, ["calibration", "status"]).out, "Phase") ?? "—"
            }
        }
        let bat = Shell.run("/usr/sbin/ioreg", ["-rn", "AppleSmartBattery"]).out
        // Charger physically attached: "AdapterDetails" keeps its wattage even while batt cuts wall power.
        s.plugged = bat.split(separator: "\n").contains { $0.contains("\"AdapterDetails\" = {") && $0.range(of: "\"Watts\"=[1-9]", options: .regularExpression) != nil }
        if s.charge == nil, let v = ioregValue(bat, "CurrentCapacity") { s.charge = Int(v) }
        s.cycles = ioregValue(bat, "CycleCount") ?? "—"
        s.lidClosed = Shell.run("/usr/sbin/ioreg", ["-r", "-k", "AppleClamshellState", "-d", "1"]).out
            .contains("\"AppleClamshellState\" = Yes")
        s.sleepDisabled = Shell.run("/usr/bin/pmset", ["-g"]).out
            .split(separator: "\n").contains { $0.contains("SleepDisabled") && $0.hasSuffix("1") }
        s.draining = fm.fileExists(atPath: Paths.state + "/draining")
        if let d = fm.contents(atPath: Paths.state + "/cal-last-run") {
            s.lastCalibration = String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    /// Value after "Key:" on a line of batt output.
    nonisolated private static func field(_ text: String, _ key: String) -> String? {
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix(key + ":") {
                return t.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    nonisolated private static func ioregValue(_ text: String, _ key: String) -> String? {
        for line in text.split(separator: "\n") where line.contains("\"\(key)\" = ") {
            return line.components(separatedBy: " = ").last?.trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// First day of the next calibration period (calibration runs on the first check on/after it).
    var nextCalibration: String {
        let n = [1, 2, 3, 4, 6, 12].contains(saved.calibration.intervalMonths) ? saved.calibration.intervalMonths : 3
        let cal = Calendar.current
        let now = Date()
        let y = cal.component(.year, from: now), m = cal.component(.month, from: now)
        let periodStart = String(format: "%04d-%02d-01", y, (m - 1) / n * n + 1)
        if status.lastCalibration < periodStart { return "due now (starts when plugged in)" }
        var nm = (m - 1) / n * n + 1 + n, ny = y
        if nm > 12 { nm -= 12; ny += 1 }
        return String(format: "%04d-%02d-01", ny, nm)
    }

    // MARK: Deploy

    func apply() {
        var c = config
        c.chargeLimit = min(100, max(10, c.chargeLimit))
        if drainAfterApply, c.managementEnabled, let charge = status.charge, charge > c.chargeLimit {
            c.drainRequest += 1
        }
        deploy(c, note: "Settings applied")
    }

    func drainNow() {
        var c = saved
        c.drainRequest += 1
        deploy(c, note: "Draining to \(c.chargeLimit)%")
    }

    private func deploy(_ c: Config, note: String) {
        do {
            try c.save()
            config = c; saved = c
            kickAgent()
            message = "\(note). The background service applies it within a few seconds."
        } catch {
            message = "Could not save settings: \(error.localizedDescription)"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.refresh() }
    }

    func revert() { config = saved }

    private func kickAgent() {
        Shell.run("/bin/launchctl", ["kickstart", "-k", "gui/\(getuid())/\(Paths.agentLabel)"])
    }

    // MARK: One-off actions

    func batt(_ args: [String], _ label: String) {
        background(label) {
            let r = Shell.run(Shell.batt, args)
            return r.code == 0 ? "\(label): done" : "\(label) failed: \(Manager.lastLine(r.out))"
        }
    }

    func testNtfy() {
        let url = config.ntfy.url
        background("Sending test") {
            let r = Shell.run("/usr/bin/curl", ["-fsS", "-m", "20", "-H", "Title: Mac battery: test", "-H", "Tags: battery",
                                                "--data-binary", "Test from BatteryManager — notifications work.", url])
            return r.code == 0 ? "Test notification sent" : "Test failed: \(Manager.lastLine(r.out))"
        }
    }

    func newNtfyTopic() {
        let hex = (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        config.ntfy.url = "https://ntfy.sh/battery-\(hex)"
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "Login item: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func background(_ label: String, _ work: @escaping () -> String) {
        busy = label
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work()
            DispatchQueue.main.async {
                self.busy = nil
                self.message = result
                self.refresh()
            }
        }
    }

    nonisolated static func lastLine(_ s: String) -> String {
        s.split(separator: "\n").last.map(String.init) ?? s
    }

    // MARK: Install / remove

    func install() {
        migrateIfNeeded()
        let res = Paths.resources
        busy = "Installing"
        DispatchQueue.global(qos: .userInitiated).async {
            let user = Shell.run("/bin/bash", [res + "/bm-user.sh", "install", res])
            DispatchQueue.main.async {
                guard user.code == 0 else {
                    self.busy = nil
                    self.message = "Install failed: \(Manager.lastLine(user.out))"
                    return
                }
                let cmd = "/bin/bash \(Shell.q(res + "/bm-root.sh")) install \(Shell.q(NSUserName())) \(Shell.q(Paths.config)) \(Shell.q(res))"
                let root = Shell.admin(cmd)
                self.busy = nil
                self.message = root.ok ? "Installed. Everything runs in the background now."
                                       : "Admin step failed or was cancelled: \(Manager.lastLine(root.out))"
                if root.ok { Shell.run("/bin/bash", [res + "/bm-user.sh", "cleanup-legacy"]) }
                self.refresh()
            }
        }
    }

    func removeEverything(uninstallBatt: Bool) {
        let res = Paths.resources
        let restore = saved.restoreLimit
        busy = "Removing"
        DispatchQueue.global(qos: .userInitiated).async {
            let user = Shell.run("/bin/bash", [res + "/bm-user.sh", "uninstall", String(restore)])
            DispatchQueue.main.async {
                let root = Shell.admin("/bin/bash \(Shell.q(res + "/bm-root.sh")) uninstall")
                var msg = root.ok
                    ? "Removed. Charge limit set to \(restore)% (macOS setting), normal sleep restored."
                    : "Admin step failed or was cancelled: \(Manager.lastLine(root.out))"
                if user.code != 0 { msg += " (agent cleanup: \(Manager.lastLine(user.out)))" }
                if root.ok && uninstallBatt {
                    let r = Shell.run("/bin/bash", [res + "/bm-user.sh", "remove-batt"])
                    msg += r.code == 0 ? " batt uninstalled." : " batt uninstall failed: \(Manager.lastLine(r.out))"
                }
                self.busy = nil
                self.message = msg
                self.refresh()
            }
        }
    }

    /// First install on a Mac that has the earlier hand-made setup: keep its limit, ntfy topic and last calibration.
    private func migrateIfNeeded() {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: Paths.supportDir, withIntermediateDirectories: true)
        // Settings and state from the app's former name (BatteryKeeper).
        if !fm.fileExists(atPath: Paths.config), fm.fileExists(atPath: Paths.legacySupportDir + "/config.json") {
            try? fm.copyItem(atPath: Paths.legacySupportDir + "/config.json", toPath: Paths.config)
            if !fm.fileExists(atPath: Paths.state) {
                try? fm.copyItem(atPath: Paths.legacySupportDir + "/state", toPath: Paths.state)
            }
            if let c = Config.load() { config = c; saved = c }
        }
        try? fm.createDirectory(atPath: Paths.state, withIntermediateDirectories: true)
        if Config.load() == nil {
            var c = config
            if let l = status.limit, (10...99).contains(l) { c.chargeLimit = l }
            if let dir = legacyCalibrationDir(),
               let text = try? String(contentsOfFile: dir + "/config", encoding: .utf8),
               let line = text.split(separator: "\n").first(where: { $0.hasPrefix("NTFY_URL=") }) {
                c.ntfy.url = String(line.dropFirst("NTFY_URL=".count))
                c.ntfy.enabled = !c.ntfy.url.isEmpty
            }
            try? c.save()
            config = c; saved = c
        }
        let lastRun = Paths.state + "/cal-last-run"
        if !fm.fileExists(atPath: lastRun), let dir = legacyCalibrationDir(), fm.fileExists(atPath: dir + "/last-run") {
            try? fm.copyItem(atPath: dir + "/last-run", toPath: lastRun)
        }
    }

    private func legacyCalibrationDir() -> String? {
        guard let data = FileManager.default.contents(atPath: Paths.legacyCalibrationPlist),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String], let script = args.first else { return nil }
        return (script as NSString).deletingLastPathComponent
    }
}
