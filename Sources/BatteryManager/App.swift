import AppKit
import SwiftUI

/// Owns the shared model and the settings window. The window is AppKit-managed so it can be shown
/// from anywhere: at launch, when the app is opened again from Finder/Spotlight, or from the menu bar.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let manager = Manager()
    private var window: NSWindow?
    private static let showNotification = Notification.Name("com.batterymanager.app.show")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single instance: if another copy is already running, ask it to show its window and quit.
        let me = NSRunningApplication.current
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != me.processIdentifier }
        if !others.isEmpty {
            DistributedNotificationCenter.default().postNotificationName(Self.showNotification, object: nil,
                                                                         userInfo: nil, deliverImmediately: true)
            NSApp.terminate(nil)
            return
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.showNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in self.showWindow() }
        }
        showWindow()
    }

    /// Opening the app from Finder/Spotlight while it runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }

    /// Closing the window hides the Dock icon again; the menu bar icon and background services stay.
    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func showWindow() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: MainView(manager: manager)))
            w.title = "BatteryManager"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 680, height: 600))
            w.isReleasedWhenClosed = false
            w.center()
            w.delegate = self
            window = w
        }
        manager.refresh()
        NSApp.setActivationPolicy(.regular)   // Dock icon + app menu while the window is open
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

@main
struct BatteryManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(manager: delegate.manager, openWindow: { delegate.showWindow() })
        } label: {
            MenuLabel(manager: delegate.manager)
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuLabel: View {
    @ObservedObject var manager: Manager
    var body: some View {
        let pct = manager.status.charge ?? 0
        let icon = pct >= 88 ? "battery.100percent" : pct >= 63 ? "battery.75percent"
            : pct >= 38 ? "battery.50percent" : pct >= 13 ? "battery.25percent" : "battery.0percent"
        Image(systemName: manager.status.fullyInstalled ? icon : "exclamationmark.triangle")
    }
}
