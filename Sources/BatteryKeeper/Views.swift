import SwiftUI

// MARK: Menu bar

struct MenuContent: View {
    @ObservedObject var keeper: Keeper
    let openWindow: () -> Void

    var body: some View {
        let s = keeper.status
        Text("Battery \(s.charge.map { "\($0)%" } ?? "—") · \(s.state)")
        Text("Limit \(keeper.saved.managementEnabled ? "\(keeper.saved.chargeLimit)%" : "off") · Health \(s.health)")
        if s.draining { Text("Draining to \(keeper.saved.chargeLimit)%…") }
        if s.calibrationPhase != "Idle" && s.calibrationPhase != "—" { Text("Calibrating: \(s.calibrationPhase)") }
        if !s.fullyInstalled { Text("⚠︎ Setup incomplete — open BatteryKeeper") }
        Divider()
        Button("Charge to 100% once") { keeper.batt(["charge", "full"], "Full charge") }
        Button("Cancel full charge") { keeper.batt(["charge", "cancel"], "Cancel full charge") }
        Button("Drain to \(keeper.saved.chargeLimit)% now") { keeper.drainNow() }
            .disabled(!keeper.saved.managementEnabled || (s.charge ?? 0) <= keeper.saved.chargeLimit)
        Divider()
        Button("Open BatteryKeeper…") { openWindow() }
        Button("Quit menu bar app") { NSApp.terminate(nil) }
    }
}

// MARK: Main window

struct MainView: View {
    @ObservedObject var keeper: Keeper

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                StatusTab(keeper: keeper).tabItem { Label("Status", systemImage: "gauge") }
                BatteryTab(keeper: keeper).tabItem { Label("Battery", systemImage: "battery.50percent") }
                LidTab(keeper: keeper).tabItem { Label("Lid", systemImage: "laptopcomputer") }
                CalibrationTab(keeper: keeper).tabItem { Label("Calibration", systemImage: "arrow.triangle.2.circlepath") }
                NotificationsTab(keeper: keeper).tabItem { Label("Notifications", systemImage: "bell") }
                SetupTab(keeper: keeper).tabItem { Label("Setup", systemImage: "wrench.and.screwdriver") }
            }
            .padding([.horizontal, .top])
            Divider().padding(.top, 8)
            HStack {
                if let busy = keeper.busy { ProgressView().controlSize(.small); Text(busy + "…") }
                Text(keeper.message).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button("Revert") { keeper.revert() }.disabled(!keeper.hasChanges)
                Button("Apply") { keeper.apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!keeper.hasChanges || keeper.busy != nil)
            }
            .padding(12)
        }
        .frame(minWidth: 620, minHeight: 520)
        .onAppear { keeper.refresh() }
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
    @ObservedObject var keeper: Keeper
    var body: some View {
        let s = keeper.status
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
                row("Drain", s.draining ? "draining to \(keeper.saved.chargeLimit)%" : "idle")
                row("Calibration", s.calibrationPhase)
                row("Last calibration", s.lastCalibration)
                row("Next calibration", keeper.saved.calibration.enabled && keeper.saved.managementEnabled ? keeper.nextCalibration : "off")
            }
            Section {
                HStack {
                    Button("Charge to 100% once") { keeper.batt(["charge", "full"], "Full charge") }
                    Button("Cancel full charge") { keeper.batt(["charge", "cancel"], "Cancel full charge") }
                    Button("Drain to limit now") { keeper.drainNow() }
                        .disabled(!keeper.saved.managementEnabled || (s.charge ?? 0) <= keeper.saved.chargeLimit)
                    Spacer()
                    Button("Refresh") { keeper.refresh() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct BatteryTab: View {
    @ObservedObject var keeper: Keeper
    var body: some View {
        Form {
            Section {
                Toggle("Manage battery charging", isOn: $keeper.config.managementEnabled)
                Text("Off = macOS charges normally (to 100%). Lid and other settings are separate.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Charge limit") {
                HStack {
                    Slider(value: Binding(get: { Double(keeper.config.chargeLimit) },
                                          set: { keeper.config.chargeLimit = Int($0) }),
                           in: 10...100, step: 5)
                    Stepper("\(keeper.config.chargeLimit)%", value: $keeper.config.chargeLimit, in: 10...100)
                        .frame(width: 90)
                }
                Text("Stops charging at this level. 30–50% ages the battery slowest for a Mac that stays plugged in; 80% if you unplug it often.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("No-drain: run from wall power and leave the battery untouched", isOn: $keeper.config.noDrain)
                Toggle("After Apply, drain down to the new limit if the battery is above it", isOn: $keeper.drainAfterApply)
                Text("Draining runs the Mac on battery (charger stays plugged in) and switches wall power back automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(!keeper.config.managementEnabled)
        }
        .formStyle(.grouped)
    }
}

struct LidTab: View {
    @ObservedObject var keeper: Keeper
    var body: some View {
        Form {
            Section {
                Toggle("Stay awake with the lid closed while plugged in", isOn: $keeper.config.lidAwake)
                Text("Unplugged, the Mac sleeps normally when you close the lid, so it is safe in a bag. Off = normal Mac behaviour.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct CalibrationTab: View {
    @ObservedObject var keeper: Keeper
    var body: some View {
        Form {
            Section {
                Toggle("Calibrate automatically", isOn: $keeper.config.calibration.enabled)
                Picker("How often", selection: $keeper.config.calibration.intervalMonths) {
                    Text("Every month").tag(1)
                    Text("Every 2 months").tag(2)
                    Text("Every 3 months").tag(3)
                    Text("Every 4 months").tag(4)
                    Text("Every 6 months").tag(6)
                    Text("Once a year").tag(12)
                }
                Stepper("Drain down to \(keeper.config.calibration.dischargeThreshold)% first",
                        value: $keeper.config.calibration.dischargeThreshold, in: 10...50, step: 5)
                Text("Runs on the 1st of the period, or the first time the Mac is on and plugged in after that. Discharges, charges to 100%, holds, then returns to your limit. Keeps the battery percentage accurate.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(!keeper.config.managementEnabled)
            Section {
                row("Last calibration", keeper.status.lastCalibration)
                row("Current phase", keeper.status.calibrationPhase)
                HStack {
                    Button("Calibrate now") { keeper.batt(["calibration", "start"], "Start calibration") }
                    Button("Cancel calibration") { keeper.batt(["calibration", "cancel"], "Cancel calibration") }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct NotificationsTab: View {
    @ObservedObject var keeper: Keeper
    var body: some View {
        Form {
            Section {
                Toggle("macOS notifications on this Mac", isOn: $keeper.config.macNotifications)
            }
            Section("ntfy (phone / other devices)") {
                Toggle("Send to ntfy", isOn: $keeper.config.ntfy.enabled)
                TextField("Topic URL", text: $keeper.config.ntfy.url, prompt: Text("https://ntfy.sh/your-topic"))
                HStack {
                    Button("New random topic") { keeper.newNtfyTopic() }
                    Button("Send test") { keeper.testNtfy() }.disabled(keeper.config.ntfy.url.isEmpty)
                }
                Text("Subscribe to the same URL in the ntfy app. Topics on ntfy.sh are public to anyone who knows the name, so keep it random. Reports drains, calibration start/progress/finish, and problems.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct SetupTab: View {
    @ObservedObject var keeper: Keeper

    var body: some View {
        let s = keeper.status
        Form {
            Section("Components") {
                check("Homebrew", s.brewInstalled, s.brewInstalled ? "" : "install from brew.sh first")
                check("batt installed", s.battInstalled)
                check("batt service running", s.daemonRunning)
                check("Background agent (battery, drain, calibration)", s.agentRunning, s.agentInstalled && !s.agentRunning ? "installed, not running" : "")
                check("Lid helper (admin)", s.helperRunning, s.helperInstalled && !s.helperRunning ? "installed, not running" : "")
                if s.legacyPresent { Text("Older hand-made helpers found; Install replaces them.").font(.caption) }
                HStack {
                    Button(s.fullyInstalled ? "Repair / reinstall" : "Install") { keeper.install() }
                        .disabled(!s.brewInstalled || keeper.busy != nil)
                    Text("Asks for your password once.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Menu bar app") {
                Toggle("Open at login", isOn: Binding(get: { keeper.launchAtLogin }, set: { keeper.setLaunchAtLogin($0) }))
                Text("The background services run without the app; this only controls the menu bar icon.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Remove everything") {
                Picker("macOS charge limit afterwards", selection: $keeper.config.restoreLimit) {
                    Text("80% (macOS optimised)").tag(80)
                    Text("100% (no limit)").tag(100)
                }
                Toggle("Also uninstall batt", isOn: $keeper.uninstallBatt)
                Button("Restore Mac defaults…", role: .destructive) { keeper.confirmRemove = true }
                    .disabled(keeper.busy != nil)
                Text("Stops all BatteryKeeper services, turns off no-drain, restores normal sleep and the charge limit above. Your settings file is kept so you can reinstall later.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Logs") {
                row("Agent", Paths.agentLog)
                row("Lid helper", Paths.helperLog)
                Button("Open agent log") { NSWorkspace.shared.open(URL(fileURLWithPath: Paths.agentLog)) }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove BatteryKeeper and restore Mac defaults?", isPresented: $keeper.confirmRemove) {
            Button("Remove", role: .destructive) {
                if keeper.config.restoreLimit != keeper.saved.restoreLimit {
                    keeper.saved.restoreLimit = keeper.config.restoreLimit
                }
                keeper.removeEverything(uninstallBatt: keeper.uninstallBatt)
            }
        }
    }
}
