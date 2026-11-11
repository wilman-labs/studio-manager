import Foundation

/// The version of the app and the MCP server, which ship together.
///
/// This line is the one place it is set. `make_app.sh` reads it and stamps the
/// bundle's Info.plist, and the server reports it to clients, so they cannot
/// disagree. Bump it for a release and add an entry to CHANGELOG.md.
public enum AppVersion {
    public static let current = "0.6.0"

    /// The build number, which `make_app.sh` sets to the commit count. Nil when
    /// not running from a bundle, such as under `swift test`.
    public static var build: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }

    /// For showing to a person, for example "Version 0.4.0 (85)".
    public static var display: String {
        build.map { "Version \(current) (\($0))" } ?? "Version \(current)"
    }
}
