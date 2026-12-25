import Foundation
import ServiceManagement

/// Starting with the Mac, which the widget needs to stay up to date.
enum LoginItem {
    private static let configuredKey = "didConfigureLoginItem"

    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        UserDefaults.standard.set(true, forKey: configuredKey)
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Could not change the login item: \(error.localizedDescription)")
        }
    }

    /// Turned on after the first successful reading, and never again once the person has chosen otherwise.
    static func enableOnce() {
        guard AppLocation.isInstalled, !UserDefaults.standard.bool(forKey: configuredKey) else { return }
        set(true)
    }
}

enum AppLocation {
    /// macOS only offers the widget reliably when the app sits in an Applications folder.
    static var isInstalled: Bool {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().path
        return folder == "/Applications" || folder == FileManager.default.homeDirectoryForCurrentUser.path + "/Applications"
    }
}
