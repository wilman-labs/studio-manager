import SwiftUI
import StudioManagerKit

public struct RootView: View {
    /// One size for every screen. Tune here rather than per view.
    public static let panelWidth: CGFloat = 340
    public static let panelHeight: CGFloat = 480

    @EnvironmentObject private var model: AppModel

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            switch model.access {
            case .unknown:
                ProgressView().padding(40)
                    .frame(maxHeight: .infinity)
                QuitFooter()
            case .notRequested:
                PermissionView()
                    .frame(maxHeight: .infinity)
                QuitFooter()
            case .denied, .restricted:
                AccessProblemView()
                    .frame(maxHeight: .infinity)
                QuitFooter()
            case .granted:
                if model.showingSettings {
                    MappingView()
                } else {
                    AvailabilityView()
                }
            }
        }
        // A fixed panel, because a MenuBarExtra window grows to fit its
        // content but will not shrink back. Sizing to content left the window
        // stuck at the height of the tallest range shown, with a dead region
        // under the footer. A constant size has nothing to shrink, and the
        // panel stops jumping about as the range changes.
        .frame(width: Self.panelWidth, height: Self.panelHeight)
        .background(
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        )
        // Opening the panel is the moment an out-of-date answer would be read.
        .onAppear { model.refreshIfStale() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            model.refreshIfStale()
        }
    }
}

/// The menu bar app has no Dock icon and no menu, so this is the only way to
/// quit. Every screen has it, in the same place.
struct QuitButton: View {
    var body: some View {
        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Image(systemName: "power")
        }
        .buttonStyle(.borderless)
        .help("Quit")
    }
}

/// The bottom row on the screens before calendar access, where the power
/// button sits as it does on the main panel.
struct QuitFooter: View {
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Spacer()
                QuitButton()
            }
            .padding(12)
        }
    }
}

public struct PermissionView: View {
    @EnvironmentObject private var model: AppModel

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Calendar access").font(.headline)
            Text("Studio Manager reads the calendars already subscribed in Calendar.app. Nothing leaves your Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Grant access") {
                Task { await model.requestAccess() }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }
}

public struct AccessProblemView: View {
    @EnvironmentObject private var model: AppModel

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("No calendar access", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(model.access == .restricted
                 ? "Calendar access is restricted on this Mac."
                 : "Turn Studio Manager on in System Settings, under Privacy & Security > Calendars.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
        .padding(16)
    }
}
