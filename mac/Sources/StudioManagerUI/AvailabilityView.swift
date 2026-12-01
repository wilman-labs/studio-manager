import SwiftUI
import StudioManagerKit

public struct AvailabilityView: View {
    @EnvironmentObject private var model: AppModel

    private static let dayFormatter = DayAvailability.dayFormatter()

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()

            if let problems = model.problems, problems.hasProblems {
                ProblemBanner(problems: problems) { model.confirmRematched() }
                Divider()
            }

            if let error = model.errorText {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(10)
                Divider()
            }

            if model.daysToShow.isEmpty {
                VStack(spacing: 12) {
                    Text(model.emptyMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if !model.unmappedTiers.isEmpty {
                        Button("Choose calendars") { model.showingSettings = true }
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.daysToShow, id: \.date) { day in
                            DayRow(day: day, label: Self.dayFormatter.string(from: day.date))
                        }
                    }
                }
                // Fills whatever is left between header and footer. The panel
                // is a fixed size, so the ScrollView is offered a definite
                // height, which it needs in order not to collapse.
                .frame(maxHeight: .infinity)
                .scrollIndicators(.visible)
            }

            Divider()
            footer
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $model.preset) {
                ForEach(DateRangePreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()

            Toggle("Include weekends", isOn: $model.includeWeekends)
                .toggleStyle(.checkbox)
                .font(.callout)
        }
        .padding(12)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            // The label carries "copy", so each button names only what it
            // copies, and three fit across the panel.
            VStack(spacing: 4) {
                Text("Copy to clipboard")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button("Free days") { model.copyFreeDays() }
                        .help("Only the days you're free, 2nd options included. For a client.")
                    Button("All days") { model.copyClientList() }
                        .keyboardShortcut("c", modifiers: [.command])
                        .help("Every day, available or not. For a client.")
                    Button("With notes") { model.copyWithNotes() }
                        .help("Every day, then what's on each. The notes are for you, not a client.")
                }
            }
            .frame(maxWidth: .infinity)
            .disabled(!model.canCopy)

            HStack {
                if let notice = model.copyConfirmation {
                    HStack(spacing: 4) {
                        Image(systemName: notice.copied ? "checkmark.circle.fill" : "info.circle")
                            .foregroundStyle(notice.copied ? Color.green : Color.secondary)
                        Text(notice.text)
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption2)
                    .lineLimit(1)
                } else if let updated = model.lastRefreshedText {
                    // "Updated" on its own read as the app having updated
                    // itself. This is when the calendars were last read.
                    Text("Calendars updated \(updated)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    model.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh")

                Button {
                    model.showingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Calendar settings")

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(.borderless)
                .help("Quit")
            }
        }
        .padding(12)
    }
}

struct DayRow: View {
    @EnvironmentObject private var model: AppModel
    let day: DayAvailability
    let label: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(day.kind.tint)
                .frame(width: 8, height: 8)
                .padding(.top, 4)

            Button(label) { model.openDay(day.date) }
                .buttonStyle(.plain)
                .font(.system(.callout, design: .monospaced))
                .frame(width: 92, alignment: .leading)
                .help("Open this day in Calendar")
                .pointingHandOnHover()

            VStack(alignment: .leading, spacing: 2) {
                Text(day.shortLabel)
                    .font(.callout)
                    .foregroundStyle(day.kind.isAvailable ? .primary : .secondary)
                if !day.note.isEmpty {
                    // No line limit. Truncating here hid the event that
                    // actually blocked the day behind an ellipsis.
                    Text(Self.linkedNote(for: day))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .environment(\.openURL, OpenURLAction { url in
                            guard let event = Self.event(for: url, in: day) else { return .discarded }
                            model.open(event, listedOn: day.date)
                            return .handled
                        })
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    /// The same words as `day.note`, with each event Calendar.app can show
    /// made a link. The links only say which event in the row was clicked;
    /// nothing about the event itself goes in them.
    static func linkedNote(for day: DayAvailability) -> AttributedString {
        var text = AttributedString()
        for (index, part) in day.noteParts.enumerated() {
            if index > 0 { text += AttributedString("; ") }
            var piece = AttributedString(part)
            if day.events[index].opensInCalendar(calendar: .current) {
                piece.link = URL(string: "\(Self.linkScheme)://event/\(index)")
            }
            text += piece
        }
        return text
    }

    static let linkScheme = "studiomanager"

    static func event(for url: URL, in day: DayAvailability) -> StudioEvent? {
        guard url.scheme == linkScheme, url.host == "event",
              let index = Int(url.lastPathComponent), day.events.indices.contains(index)
        else { return nil }
        return day.events[index]
    }
}

private extension View {
    /// A plain button gives no sign it can be clicked.
    func pointingHandOnHover() -> some View {
        onHover { inside in
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}

extension DayAvailability.Kind {
    var tint: Color {
        switch self {
        case .confirmed:         return .red
        case .firstOption:       return .orange
        case .personalBlock:     return .purple
        case .secondOption:      return .yellow
        case .availableWithNote: return .green
        case .available:         return .green
        }
    }
}

extension DayAvailability {
    /// The row already shows the detail underneath, so the status itself stays
    /// short. The full wording is what gets copied.
    var shortLabel: String {
        switch kind {
        case .confirmed:         return "Unavailable"
        case .firstOption:       return holds.strongerLabel
        case .personalBlock:     return "Unavailable (personal)"
        case .secondOption:      return holds.weakerLabel
        case .availableWithNote: return "Available"
        case .available:         return "Available"
        }
    }
}

struct ProblemBanner: View {
    let problems: ResolvedMapping
    let confirmRematched: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !problems.missing.isEmpty {
                Label("Missing: \(problems.missing.map(\.title).joined(separator: ", "))",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Days from that calendar are missing below, so a booked day can read as free. Copying is off until it's back or removed in Calendar settings (the gear).")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !problems.healed.isEmpty {
                Label("Re-matched by name: \(problems.healed.map(\.title).joined(separator: ", "))",
                      systemImage: "questionmark.circle.fill")
                    .foregroundStyle(.orange)
                Text("Its ID changed, so this is now reading the calendar with that name in the same account. Check it's the right one.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("It's the right calendar", action: confirmRematched)
                    .controlSize(.small)
            }
        }
        .font(.caption)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
