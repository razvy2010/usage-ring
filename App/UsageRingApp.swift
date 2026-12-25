import AppKit
import SwiftUI

@main
struct UsageRingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var monitor = UsageMonitor.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(monitor: monitor)
        } label: {
            MenuBarLabel(snapshot: monitor.snapshot)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The app has no Dock icon, so on a new Mac it opens a window instead of waiting to be found.
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            await UsageMonitor.shared.waitForFirstReading()
            Self.showSetupIfNeeded()
        }
    }

    /// Opening the app again or clicking the widget: finish the setup, or take it as a request for fresh numbers.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in
            Self.showSetupIfNeeded()
            UsageMonitor.shared.refreshIfOlder(than: 60)
        }
        return false
    }

    @MainActor private static func showSetupIfNeeded() {
        if UsageMonitor.shared.problem?.needsSetup == true { SetupWindow.shared.show() }
    }
}

private struct MenuBarLabel: View {
    let snapshot: UsageSnapshot?

    var body: some View {
        if let percent {
            Label("\(percent)%", systemImage: symbolName(for: percent))
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                .accessibilityLabel("Usage Ring")
        }
    }

    private var percent: Int? {
        let now = Date()
        return snapshot?.tightestLimit(at: now)?.remainingPercent(at: now)
    }

    private func symbolName(for percent: Int) -> String {
        switch percent {
        case ..<15: return "gauge.with.dots.needle.bottom.0percent"
        case ..<75: return "gauge.with.dots.needle.bottom.50percent"
        default: return "gauge.with.dots.needle.bottom.100percent"
        }
    }
}
