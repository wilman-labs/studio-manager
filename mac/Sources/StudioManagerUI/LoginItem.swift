import ServiceManagement

/// Whether the app opens at login. The system's Login Items list is the only
/// record, read fresh each time, so a change made in System Settings shows
/// here too and the two can't disagree.
public protocol LoginItem {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    /// System Settings at Login Items, where a pending approval is given.
    func openSettings()
}

public enum LoginItemStatus: Equatable, Sendable {
    case off
    case on
    /// Registered, but macOS wants it allowed in System Settings first.
    case needsApproval
}

/// The real Login Items entry for this app.
struct SystemLoginItem: LoginItem {
    var status: LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        case .notRegistered, .notFound: return .off
        @unknown default: return .off
        }
    }

    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// For previews and pictures, which must not read or change the real list.
struct FixedLoginItem: LoginItem {
    var status: LoginItemStatus = .off
    func register() throws {}
    func unregister() throws {}
    func openSettings() {}
}
