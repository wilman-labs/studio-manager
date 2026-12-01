import SwiftUI
import StudioManagerKit

/// Which calendar feeds which tier. Always reached from the main panel, which
/// says when a tier is empty, so Back is accurate.
public struct MappingView: View {
    @EnvironmentObject private var model: AppModel

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Calendars").font(.headline)
                Spacer()
                HoldStylePicker()
                if model.unmappedTiers.isEmpty {
                    Button("Done") { model.showingSettings = false }
                        .keyboardShortcut(.defaultAction)
                } else {
                    // Not Done, because it isn't.
                    Button("Back") { model.showingSettings = false }
                }
            }
            .padding(12)

            Divider()

            if !model.unmappedTiers.isEmpty {
                Text("Pick a calendar for each of these before Studio Manager can answer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    // Without this the text clips to one line instead of
                    // wrapping.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                Divider()
            }

            // The panel is a fixed size, so this gets the definite height a
            // ScrollView needs in order not to collapse. With enough calendars
            // the tier sections do overflow.
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TierSection(tier: .confirmed)
                    TierSection(tier: .firstOption)
                    WeakerHoldToggle()
                    if model.holds.usesWeaker {
                        TierSection(tier: .secondOption)
                    }
                    TierSection(tier: .personal)
                    // Calendars, the MCP server and the app itself are
                    // separate concerns, so a light rule between each.
                    Divider().opacity(0.6)
                    AssistantNameSection()
                    Divider().opacity(0.6)
                    OpenAtLoginToggle()
                }
                .padding(12)
            }
            .frame(maxHeight: .infinity)
            .scrollIndicators(.visible)

            Divider()

            // Layered rather than spaced out, so the version sits on the panel's
            // centre however wide the text either side of it is.
            ZStack {
                HStack {
                    Text("W-Labs")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reload calendars") { model.refresh() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                Text(AppVersion.display)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }
}

struct TierSection: View {
    @EnvironmentObject private var model: AppModel
    let tier: CalendarTier

    private var assigned: [CalendarBinding] { model.mapping[tier] }

    /// Calendars not already spoken for. A calendar can only feed one tier,
    /// so anything already assigned is off the list.
    private var selectable: [CalendarRef] {
        model.calendars.filter { model.mapping.tier(for: $0) == nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(model.holds.tierName(tier)).font(.subheadline).bold()
                if assigned.isEmpty {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Text(model.holds.explanation(tier))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(assigned, id: \.identifier) { binding in
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(binding.title).font(.callout)
                    Spacer()
                    if !model.calendars.contains(where: { $0.id == binding.identifier }) {
                        Text("not found")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    // Offered for a calendar that has gone too. Without it a
                    // deleted calendar stays mapped for good, and the MCP
                    // server refuses to answer until it is removed.
                    Button {
                        model.unassign(identifier: binding.identifier)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove")
                }
            }

            Menu {
                if selectable.isEmpty {
                    Text("Every calendar is already assigned")
                } else {
                    ForEach(selectable) { ref in
                        Button {
                            model.assign(ref, to: tier)
                        } label: {
                            Text(ref.isSubscribed ? "\(ref.title) (subscribed)" : ref.title)
                        }
                    }
                }
            } label: {
                Label(assigned.isEmpty ? "Choose calendar" : "Add another", systemImage: "plus")
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }
}

/// Options or pencils, in the header. It renames every hold on the screen
/// below it, so it sits above all of them rather than among them.
struct HoldStylePicker: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Picker("Holds", selection: $model.holdStyle) {
            ForEach(HoldWording.Style.allCases) { style in
                Text(style.title).tag(style)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("What clients see a held date called")
    }
}

/// Offered once the stronger hold has a calendar, so someone with one kind of
/// hold is never asked about a second. Locked on while the weaker hold has a
/// calendar: turning it off then would drop that calendar out of sight.
struct WeakerHoldToggle: View {
    @EnvironmentObject private var model: AppModel

    private var locked: Bool { !model.mapping[.secondOption].isEmpty }

    var body: some View {
        if !model.mapping[.firstOption].isEmpty || model.holds.usesWeaker {
            VStack(alignment: .leading, spacing: 2) {
                Toggle(model.holds.weakerToggleTitle, isOn: Binding(
                    get: { model.holds.usesWeaker },
                    set: { model.setUsesWeaker($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.callout)
                .disabled(locked)
                if locked {
                    Text("Remove its calendar to turn this off.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The name the MCP server uses. Nothing to do with which days are free, so it
/// sits after the tiers.
public struct AssistantNameSection: View {
    @EnvironmentObject private var model: AppModel

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("MCP assistants").font(.subheadline).bold()
            Text("The name the MCP server uses for you, or \"\(OwnerName.fallback)\" if left blank.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(OwnerName.fallback, text: $model.ownerName)
                .textFieldStyle(.roundedBorder)
                .font(.callout)
        }
    }
}

/// Opening at login, as System Settings → Login Items has it.
struct OpenAtLoginToggle: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Open at login", isOn: Binding(
                get: { model.opensAtLogin != .off },
                set: { model.setOpensAtLogin($0) }
            ))
            .toggleStyle(.checkbox)
            .font(.callout)

            if model.opensAtLogin == .needsApproval {
                Text("macOS needs you to allow it in Login Items first.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button("Open Login Items") { model.openLoginItemsSettings() }
                    .buttonStyle(.link)
                    .font(.caption2)
            }
            if let error = model.loginItemError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
