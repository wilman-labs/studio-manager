import SwiftUI
import StudioManagerKit

/// Which calendar feeds which tier. Shown automatically until every tier has
/// something behind it, because an unmapped tier reads exactly like a free day.
struct MappingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Calendars").font(.headline)
                Spacer()
                if model.unmappedTiers.isEmpty {
                    Button("Done") { model.showingSettings = false }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(12)

            Divider()

            if !model.unmappedTiers.isEmpty {
                Text("Pick a calendar for each of these before Studio Manager can answer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                Divider()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(CalendarTier.allCases, id: \.self) { tier in
                        TierSection(tier: tier)
                    }
                }
                .padding(12)
            }
            .frame(maxHeight: 420)

            Divider()

            HStack {
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.borderless)
                    .font(.caption)
                Spacer()
                Button("Reload calendars") { model.loadCalendars() }
                    .buttonStyle(.borderless)
                    .font(.caption)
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

            ForEach(assigned, id: \.identifier) { binding in
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(binding.title).font(.callout)
                    Spacer()
                    if let ref = model.calendars.first(where: { $0.id == binding.identifier }) {
                        Button {
                            model.unassign(ref)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    } else {
                        Text("not found")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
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
