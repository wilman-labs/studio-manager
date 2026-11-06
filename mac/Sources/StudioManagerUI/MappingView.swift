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
                    ForEach(CalendarTier.allCases, id: \.self) { tier in
                        TierSection(tier: tier)
                    }
                    AssistantNameSection()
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
                Text(tier.displayName).font(.subheadline).bold()
                if assigned.isEmpty {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Text(tier.explanation)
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

/// The name the MCP server uses. Nothing to do with which days are free, so it
/// sits after the tiers.
public struct AssistantNameSection: View {
    @EnvironmentObject private var model: AppModel

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("AI assistants").font(.subheadline).bold()
            Text("The name the MCP server gives an assistant asking when you're free. Blank means \"\(OwnerName.fallback)\". Takes effect when the assistant next starts the server.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(OwnerName.fallback, text: $model.ownerName)
                .textFieldStyle(.roundedBorder)
                .font(.callout)
        }
    }
}
