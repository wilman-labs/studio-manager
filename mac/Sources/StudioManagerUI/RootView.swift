import SwiftUI
import StudioManagerKit

public struct RootView: View {
    @EnvironmentObject private var model: AppModel

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            switch model.access {
            case .unknown:
                ProgressView().padding(40)
            case .notRequested:
                PermissionView()
            case .denied, .restricted:
                AccessProblemView()
            case .granted:
                if model.showingSettings || !model.unmappedTiers.isEmpty {
                    MappingView()
                } else {
                    AvailabilityView()
                }
            }
        }
        .frame(width: 340)
        // A MenuBarExtra window draws no background of its own, so without
        // this the panel is transparent and whatever app is behind shows
        // through. It also fills the strip left when the window is taller
        // than its content, which otherwise reads as a gap.
        .background(
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        )
        // Sized to its content, so the window doesn't keep height from a
        // previous, taller panel after switching between screens.
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct PermissionView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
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

struct AccessProblemView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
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
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(16)
    }
}
