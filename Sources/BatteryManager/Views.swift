import SwiftUI

// MARK: Menu bar

struct MenuContent: View {
    @ObservedObject var manager: Manager
    let openWindow: () -> Void

    var body: some View {
        let s = manager.status
        Text("Battery \(s.charge.map { "\($0)%" } ?? "—") · \(s.state)")
        Text("Limit \(manager.saved.managementEnabled ? "\(manager.saved.chargeLimit)%" : "off") · Health \(s.health)")
        if s.draining { Text("Draining to \(manager.saved.chargeLimit)%…") }
        if s.calibrationPhase != "Idle" && s.calibrationPhase != "—" { Text("Calibrating: \(s.calibrationPhase)") }
        if !s.fullyInstalled { Text("⚠︎ Setup incomplete — open BatteryManager") }
        Divider()
        Button("Charge to 100% once") { manager.batt(["charge", "full"], "Full charge") }
        Button("Cancel full charge") { manager.batt(["charge", "cancel"], "Cancel full charge") }
        Button("Drain to \(manager.saved.chargeLimit)% now") { manager.drainNow() }
            .disabled(!manager.saved.managementEnabled || (s.charge ?? 0) <= manager.saved.chargeLimit)
        Divider()
        Button("Open BatteryManager…") { openWindow() }
        Button("Quit menu bar app") { NSApp.terminate(nil) }
    }
}

// MARK: Main window

struct MainView: View {
    @ObservedObject var manager: Manager

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                StatusTab(manager: manager).tabItem { Label("Status", systemImage: "gauge") }
                BatteryTab(manager: manager).tabItem { Label("Battery", systemImage: "battery.50percent") }
                LidTab(manager: manager).tabItem { Label("Lid", systemImage: "laptopcomputer") }
                CalibrationTab(manager: manager).tabItem { Label("Calibration", systemImage: "arrow.triangle.2.circlepath") }
                NotificationsTab(manager: manager).tabItem { Label("Notifications", systemImage: "bell") }
                SetupTab(manager: manager).tabItem { Label("Setup", systemImage: "wrench.and.screwdriver") }
            }
            .padding([.horizontal, .top])
            Divider().padding(.top, 8)
            HStack {
                if let busy = manager.busy { ProgressView().controlSize(.small); Text(busy + "…") }
                Text(manager.message).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button("Revert") { manager.revert() }.disabled(!manager.hasChanges)
                Button("Apply") { manager.apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!manager.hasChanges || manager.busy != nil)
            }
            .padding(12)
        }
        .frame(minWidth: 620, minHeight: 520)
        .onAppear { manager.refresh() }
    }
}

private func row(_ title: String, _ value: String) -> some View {
    LabeledContent(title) { Text(value).textSelection(.enabled) }
}

private func check(_ title: String, _ ok: Bool, _ detail: String = "") -> some View {
    LabeledContent {
        Text(detail).foregroundStyle(.secondary)
    } label: {
        Label(title, systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
            .foregroundStyle(ok ? .green : .red)
    }
}

struct StatusTab: View {
    @ObservedObject var manager: Manager
    var body: some View {
        let s = manager.status
        Form {
            Section("Battery") {
                row("Charge", s.charge.map { "\($0)%" } ?? "—")
                row("State", s.state)
                row("Charge limit (active)", s.limit.map { "\($0)%" } ?? "—")
                row("Wall power", s.plugged ? (s.adapterEnabled ? "connected" : "connected, cut by batt (draining)") : "unplugged")
                row("No-drain", s.noDrain)
                row("Health / cycles", "\(s.health) · \(s.cycles) cycles")
            }
            Section("Lid") {
                row("Lid", s.lidClosed ? "closed" : "open")
                row("Sleep", s.sleepDisabled ? "blocked (stays awake)" : "normal")
            }
            Section("Activity") {
                row("Drain", s.draining ? "draining to \(manager.saved.chargeLimit)%" : "idle")
                row("Calibration", s.calibrationPhase)
                row("Last calibration", s.lastCalibration)
                row("Next calibration", manager.saved.calibration.enabled && manager.saved.managementEnabled ? manager.nextCalibration : "off")
            }
            Section {
                HStack {
                    Button("Charge to 100% once") { manager.batt(["charge", "full"], "Full charge") }
                    Button("Cancel full charge") { manager.batt(["charge", "cancel"], "Cancel full charge") }
                    Button("Drain to limit now") { manager.drainNow() }
                        .disabled(!manager.saved.managementEnabled || (s.charge ?? 0) <= manager.saved.chargeLimit)
                    Spacer()
                    Button("Refresh") { manager.refresh() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct BatteryTab: View {
    @ObservedObject var manager: Manager
    var body: some View {
        Form {
            Section {
                Toggle("Manage battery charging", isOn: $manager.config.managementEnabled)
                Text("Off = macOS charges normally (to 100%). Lid and other settings are separate.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Charge limit") {
                HStack {
                    Slider(value: Binding(get: { Double(manager.config.chargeLimit) },
                                          set: { manager.config.chargeLimit = Int($0) }),
                           in: 10...100, step: 5)
                    Stepper("\(manager.config.chargeLimit)%", value: $manager.config.chargeLimit, in: 10...100)
                        .frame(width: 90)
                }
                Text("Stops charging at this level. 30–50% ages the battery slowest for a Mac that stays plugged in; 80% if you unplug it often.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("No-drain: run from wall power and leave the battery untouched", isOn: $manager.config.noDrain)
                Toggle("After Apply, drain down to the new limit if the battery is above it", isOn: $manager.drainAfterApply)
                Text("Draining runs the Mac on battery (charger stays plugged in) and switches wall power back automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(!manager.config.managementEnabled)
        }
        .formStyle(.grouped)
    }
}

struct LidTab: View {
    @ObservedObject var manager: Manager
    var body: some View {
        Form {
            Section {
                Toggle("Stay awake with the lid closed while plugged in", isOn: $manager.config.lidAwake)
                Text("With the lid closed the built-in display is switched off; the Mac keeps running. Unplugged, it sleeps normally when you close the lid, so it is safe in a bag. Off = normal Mac behaviour.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct CalibrationTab: View {
    @ObservedObject var manager: Manager
    var body: some View {
        Form {
            Section {
                Toggle("Calibrate automatically", isOn: $manager.config.calibration.enabled)
                Picker("How often", selection: $manager.config.calibration.intervalMonths) {
                    Text("Every month").tag(1)
                    Text("Every 2 months").tag(2)
                    Text("Every 3 months").tag(3)
                    Text("Every 4 months").tag(4)
                    Text("Every 6 months").tag(6)
                    Text("Once a year").tag(12)
                }
                Stepper("Drain down to \(manager.config.calibration.dischargeThreshold)% first",
                        value: $manager.config.calibration.dischargeThreshold, in: 10...50, step: 5)
                Text("Runs on the 1st of the period, or the first time the Mac is on and plugged in after that. Discharges, charges to 100%, holds, then returns to your limit. Keeps the battery percentage accurate.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(!manager.config.managementEnabled)
            Section {
                row("Last calibration", manager.status.lastCalibration)
                row("Current phase", manager.status.calibrationPhase)
                HStack {
                    Button("Calibrate now") { manager.batt(["calibration", "start"], "Start calibration") }
                    Button("Cancel calibration") { manager.batt(["calibration", "cancel"], "Cancel calibration") }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct NotificationsTab: View {
    @ObservedObject var manager: Manager
    var body: some View {
        Form {
            Section {
                Toggle("macOS notifications on this Mac", isOn: $manager.config.macNotifications)
            }
            Section("ntfy (phone / other devices)") {
                Toggle("Send to ntfy", isOn: $manager.config.ntfy.enabled)
                TextField("Topic URL", text: $manager.config.ntfy.url, prompt: Text("https://ntfy.sh/your-topic"))
                HStack {
                    Button("New random topic") { manager.newNtfyTopic() }
                    Button("Send test") { manager.testNtfy() }.disabled(manager.config.ntfy.url.isEmpty)
                }
                Text("Subscribe to the same URL in the ntfy app. Topics on ntfy.sh are public to anyone who knows the name, so keep it random. Reports drains, calibration start/progress/finish, and problems.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct SetupTab: View {
    @ObservedObject var manager: Manager

    var body: some View {
        let s = manager.status
        Form {
            Section("Components") {
                check("Homebrew", s.brewInstalled, s.brewInstalled ? "" : "install from brew.sh first")
                check("batt installed", s.battInstalled)
                check("batt service running", s.daemonRunning)
                check("Background agent (battery, drain, calibration)", s.agentRunning, s.agentInstalled && !s.agentRunning ? "installed, not running" : "")
                check("Lid helper (admin)", s.helperRunning, s.helperInstalled && !s.helperRunning ? "installed, not running" : "")
                if s.legacyPresent { Text("An older per-account setup was found; Install moves it to the shared setup.").font(.caption) }
                Text("One setup for the whole Mac: every account sees and changes the same settings.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(s.fullyInstalled ? "Repair / reinstall" : "Install") { manager.install() }
                        .disabled(!s.brewInstalled || manager.busy != nil)
                    Text("Asks for your password once.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Menu bar app") {
                Toggle("Open at login", isOn: Binding(get: { manager.launchAtLogin }, set: { manager.setLaunchAtLogin($0) }))
                Text("The background services run without the app; this only controls the menu bar icon.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Remove everything") {
                Picker("macOS charge limit afterwards", selection: $manager.config.restoreLimit) {
                    Text("80% (macOS optimised)").tag(80)
                    Text("100% (no limit)").tag(100)
                }
                Toggle("Also uninstall batt", isOn: $manager.uninstallBatt)
                Button("Restore Mac defaults…", role: .destructive) { manager.confirmRemove = true }
                    .disabled(manager.busy != nil)
                Text("Stops all BatteryManager services, turns off no-drain, restores normal sleep and the charge limit above. Your settings file is kept so you can reinstall later.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Logs") {
                row("Agent", Paths.agentLog)
                row("Lid helper", Paths.helperLog)
                Button("Open agent log") { NSWorkspace.shared.open(URL(fileURLWithPath: Paths.agentLog)) }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove BatteryManager and restore Mac defaults?", isPresented: $manager.confirmRemove) {
            Button("Remove", role: .destructive) {
                if manager.config.restoreLimit != manager.saved.restoreLimit {
                    manager.saved.restoreLimit = manager.config.restoreLimit
                }
                manager.removeEverything(uninstallBatt: manager.uninstallBatt)
            }
        }
    }
}
