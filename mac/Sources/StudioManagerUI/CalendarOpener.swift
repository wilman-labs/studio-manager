import AppKit
import OSLog
import StudioManagerKit

/// Why a hand-off to Calendar.app failed. Error codes and messages only: no
/// titles, no IDs. Read with
/// `log show --last 10m --predicate 'subsystem == "io.w-labs.studio-manager"'`.
let openLog = Logger(subsystem: "io.w-labs.studio-manager", category: "open")

/// What the panel needs to hand off to Calendar.app. A protocol so tests can
/// see what would have been opened without anything opening.
protocol CalendarOpening {
    /// False if the script failed, which includes permission being refused.
    func run(appleScript: String) -> Bool
    /// The last resort: Calendar.app as it was left.
    func activateCalendar()
}

struct SystemCalendarOpener: CalendarOpening {
    func run(appleScript source: String) -> Bool {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else {
            openLog.error("script could not be built")
            return false
        }
        _ = script.executeAndReturnError(&error)
        if let error {
            let number = error[NSAppleScript.errorNumber] as? Int ?? 0
            let message = error[NSAppleScript.errorMessage] as? String ?? ""
            openLog.error("script failed: \(number, privacy: .public) \(message, privacy: .public)")
            return false
        }
        return true
    }

    func activateCalendar() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }
}
