# Studio Manager

macOS menu bar app that answers "when am I free?" about David's photography
studio calendar. Reads the calendars subscribed in Calendar.app through
EventKit, works out availability in Swift, and surfaces it three ways: the menu
bar panel, a copy-for-email block, and a local MCP server.

Everything lives in `mac/`.

```
swift test                  # two test bundles, synthetic events only
./test_mcp.py               # the MCP server over real stdio, synthetic diary
./make_app.sh               # build, bundle and verify into build/
./make_app.sh install       # the same, then copy to /Applications
.build/debug/smcp --version
.build/debug/layoutcheck [--png <dir>]
.build/debug/layoutcheck --readme ../docs/images
```

## Ground rules

- **Never read David's calendars yourself.** Test with synthetic events built
  in code: `FakeCalendarSource`, `FakeEventSource`, `SMCP_FAKE_DIARY=1`. Calling
  the MCP tools reads the real calendar through the public projection, so do
  that only when David asks.
- **Dates, weekdays and statuses are computed in code, never by a model.** This
  was the fix for the original bug, where a model paired dates with the wrong
  weekdays. It is also why the MCP server hands a caller the weekday alongside
  each date.
- David prefers terse, direct replies. No em dashes.
- **A test that has never failed proves nothing.** Break the thing on purpose
  and watch the test catch it. Three checks here passed against known-broken
  code before being fixed or deleted: the MCP privacy harness (testing a stale
  binary), a panel size assertion (clamped by the frame it was measuring) and a
  layout collapse check (not reproducible offscreen).

## Layout

- `StudioManagerKit`: everything testable. Rules, labels, mapping, the read
  pipeline, the MCP service, the EventKit adapters.
- `StudioManagerUI`: SwiftUI panels and `AppModel`.
- `StudioManagerApp`: the `@main` entry point, nothing else.
- `smcp`: the MCP server. JSON-RPC over stdio, plus the synthetic diary.
- `layoutcheck`: renders panels offscreen.
- `tools/make_icon.swift`: draws the app icon.

## The read pipeline

There is one path from events to days, so the panel and the MCP server cannot
disagree:

```
mapping -> TierMappingStore.reconcile -> EventSource -> AvailabilityReader
        -> AvailabilityEngine -> [DayAvailability]
                                   |-> panel and EmailBlock
                                   |-> publicProjection -> PublicDay -> MCP
```

`AppModel.refresh()` re-reads the calendar list as well as the events every
time, so a calendar removed while the app runs is noticed on the next refresh,
including the one a store change triggers. If the list can't be read it answers
nothing rather than a diary that looks empty.

It also refreshes when the day changes, on waking from sleep and when the panel
opens, and copying checks too, so a panel left running doesn't answer from
yesterday. The "Calendars updated" line shows its date once it isn't today.

With a mapped calendar missing, nothing goes out to anyone. The server refuses
(`AvailabilityService.requireComplete`) and the panel's copy buttons switch off
(`AppModel.canCopy`). The panel still shows the days under a warning, since that
view is only for David. A healed calendar blocks neither.

A required tier with no calendar is stricter. The main panel shows a message and a Choose
calendars button instead of days (`AppModel.daysToShow`), with copying off. The
app always opens there, first run included, so settings is only ever reached from
it: its button reads Back while a tier is empty and Done otherwise. Quit lives on
the main panel.

## Opening Calendar.app

Each date is a button that opens Calendar.app's day view on it. An event under
a day is a link only if clicking it can show it selected
(`StudioEvent.opensInCalendar`): a one-off event with both IDs, or an
occurrence of a repeating one within 14 days of the series' first occurrence
(`repeatLinkWindowDays`). That one opens at the first occurrence, which is all
`show` can reach, so within the window it lands near the one clicked. The
series' start comes from `EKEventStore.event(withIdentifier:)`, documented to
return the first occurrence, looked up once per series. Later occurrences and
moved ones are plain text; their date opens the day. Same layout as before:
`DayAvailability.noteParts` is `note` one event at a time.

Both go through AppleScript (`CalendarLinks`), which needs
`NSAppleEventsUsageDescription` and asks once. Ad-hoc signing means a rebuild
can ask again. A date runs `view calendar at` in day view. An event shows that
day first, then `show event id <uid> of calendar id <calendar>` inside a
`try`, so an event Calendar.app can't find still leaves you on the day. The day
is the row clicked, not the day the event starts. The IDs are EventKit's
`calendarItemExternalIdentifier` and `calendarIdentifier`, which Calendar's
scripting uses as its ids. If the script is refused, Calendar.app opens as it
was left rather than nothing happening.

What was tried and why it isn't used, all seen in Calendar.app:

- The undocumented `ical://ekevent/<id>?method=show` link opened an unrelated
  date and showed nothing.
- AppleScript reaches a repeating event only as a series. `show` goes to its
  first occurrence, sometimes years back, and can't select the one on a given
  day. Showing it and then the day left the previous selection highlighted,
  which read as the wrong event. Hence the 14-day window.
- Calendar.app ignores the time in `view calendar at` and has no scroll or
  selection commands, so an event can't be scrolled into view.

The IDs come from calendar feeds, which anyone can publish, so they are escaped
into AppleScript strings (`CalendarLinks.quoted`). Unescaped, a test ID ran a
shell command.

The date is set from numbers with the day moved to 1 first: in AppleScript,
31 Oct with its month set to November lands in December.

The IDs live on `StudioEvent.link` and go nowhere else. The panel's links carry
only the event's position in the row.

## Availability rules

`AvailabilityEngine` settles every day. Its tests are the specification: change
a rule and change them together.

Priority, highest first: confirmed > 1st option > personal block > 2nd option >
plain personal note.

| Situation | `gridLabel` | `clientLabel` | Marker | Panel dot |
|---|---|---|---|---|
| Confirmed job | Unavailable (Confirmed) | Unavailable | red | red |
| 1st option | Unavailable (1st optioned) | Unavailable (1st optioned) | orange | orange |
| Personal block | Unavailable (Personal: name) | Unavailable | red | purple |
| 2nd option | Available (2nd optioned) | Available (2nd optioned) | yellow | yellow |
| Short personal event | Available (Note: name) | Available | green | green |
| Nothing | Available | Available | green | green |

The table is in the default words. `HoldWording` holds every tier name and
hold label, for options and pencils and for one or two kinds of hold, and
nothing else spells them. Pencils read "Unavailable (heavy pencil)" and
"Available (light pencil)". With the weaker hold off, the stronger one reads
"Unavailable (optioned)" or "Unavailable (pencilled)": no "1st" inviting a
client to ask for a 2nd. `AvailabilityReader` stamps the wording on each
`DayAvailability`, so the panel, the email and the server can't word a day
differently. It never changes which tier wins a day.

Working days are Monday to Friday; weekends appear only when asked for.

A **timed** personal event blocks a day when it takes up `personalBlockHours`
(4) or more of 09:00-18:00, judged per day, so a trip leaving Friday evening
leaves Friday available.

An **all-day** personal event blocks only when it spans
`allDayBlockMinimumDays` (2) or more days. An all-day entry carries no time
information: it says something pertains to that day, not that it consumes it.
Treating every one as a commitment had a routine reminder turning
away work. The cost: a real single-day commitment entered as all-day reads as a
note, so give those a time.

**Show As counts only on the personal calendar.** A personal event reported as
Free never blocks a day; it still appears in the notes. On the confirmed and
option calendars Show As is ignored and every event decides the day. Busy,
tentative, unavailable and unset all count as commitments, because
over-blocking is the safer error.

Free used to be excluded on every tier, so a tax deadline on the bookings
calendar wouldn't block. In December 2026 that sent an all-day 1st option
marked Free to a client as Available. Feeds can mark all-day events Free
without anyone choosing it (Google does by default), and Calendar.app showed no
Show As control on the all-day events looked at, so Free on a booking or hold
calendar can't be trusted to mean "not a hold". Reminders belong on personal,
where a single-day all-day event is a note anyway.

`StudioEvent.daySpan` treats an end as exclusive only when it lands exactly on
midnight, which handles an exclusive all-day end and a 23:59:59 one alike.

`gridLabel` has no shipping caller today. It stays because it is what a model
would be handed if a question box returns.

## The copy-for-email block

`EmailBlock` has two halves: the client list, then "Notes (your reference
only)" with what is actually on each day. The panel has three buttons under a
"Copy to clipboard" label, which carries the verb so the three fit: "Free days"
(`freeOnly`: the client lines of available days only, 2nd options included,
since a client already reads those as available), "All days" (the client list,
also Cmd-C) and "With notes" (both halves). The footer confirms each copy for a
moment. With nothing to copy the clipboard is left alone and the footer says so.
The clipboard is injected into `AppModel`, so tests never touch the real one.

Weeks are separated by a blank line in both halves, Monday-start. Client lines
carry a traffic light from `clientMarker`. A confirmed job and a personal block
share red deliberately: both read "Unavailable", and the colour must not hint
which it was. The panel's purple is for David only. The notes half is unmarked.

`clientOnly` splits on the notes heading, not on a blank line, so week breaks
cannot bleed notes into the client half.

## Date ranges

`DateRangePreset`. Weeks start Monday, computed from the weekday number rather
than `Calendar.firstWeekday`, which follows the Mac's region.

"Next 2 weeks" and "Next 4 weeks" run from today and end on a Sunday. This week
counts as one of them only on a Monday or Tuesday; from Wednesday on, that many
whole weeks are added after it.

## Tier mapping

Stored in UserDefaults suite `io.w-labs.studio-manager.shared`, so the app and
the server read the same mapping. Deliberately not the bundle identifier.

Bindings keep the identifier, the title and the account. A subscription removed and re-added
in Calendar.app can come back with a new identifier; without the title the tier
would empty silently and a booked day would read as free.

A name match has to be the only calendar with that name, in the same account,
and not already mapped; anything else is reported as missing. A match stays
reported until David confirms it, because it can't prove it's the same calendar.
The flag is stored on the binding, so it survives a restart and still shows when
the server made the match. Bindings saved before accounts were recorded pick one
up the next time the calendar is found.

The same suite holds the hold words (`holdStyle`) and whether the weaker hold
is used (`usesWeakerHold`). That is off until ticked, offered once the stronger
tier has a calendar, and the weaker tier is required only while it is on. A
calendar in the weaker tier turns it on whatever the flag says, saving one sets
the flag, and the checkbox is locked while it has one. So removing that
calendar leaves the tier flagged empty rather than quietly dropping it, and a
mapping from before the setting existed is treated the same way.

Only `TierMappingStore.shared` opens that suite, so tests and `layoutcheck`
never touch the real mapping. The adoption of the suite used before the rename to
W-Labs identifiers was removed in 0.4.1, once the mapping had moved.

## The app

`./make_app.sh` assembles `build/Studio Manager.app`, with the MCP server bundled
at `Contents/MacOS/smcp`, and refuses to finish if `test_mcp.py` fails against
that exact helper. Menu bar only, no Dock icon.

The script strips debug symbols, which otherwise name every source folder by
full path, and stops if a `/Users/` path survives anywhere in the bundle. It
searches raw bytes: `strings` skips the symbol table, which is where the paths
were, so it reported the bundle clean when it wasn't.

Bundle identifiers are `io.w-labs.studio-manager` and `.smcp`. Copyright reads
"Copyright 2026 Wilman Laboratories Ltd".

**Versioning:** `AppVersion.current` is the one place the version is set. The
script stamps it into the bundle and stops if the app or server disagree. The
build number is the commit count. It shows in settings, the server reports it,
and `smcp --version` prints it. Bump it for a release and update `CHANGELOG.md`.

**Signing is ad-hoc**, and the designated requirement is a hash of the code. So
it is not a stable identity: macOS can treat any rebuild that changes the code
as a new program, which can mean a fresh calendar prompt. A Developer ID would
give a stable one. Gatekeeper rejects this build on other Macs.

**The panel is a fixed size** (`RootView.panelWidth` / `panelHeight`, 340x480).
A MenuBarExtra window was seen growing to fit its content and not shrinking
back, which left a dead region under the footer. Lists fill the space between
header and footer and scroll inside it.

Every screen has the power button bottom right (`QuitButton`), including the
ones before calendar access: with no Dock icon or menu, it's the only way out.

macOS's calendar access dialog takes focus and closes the panel.
`MenuBarPanel.reopen` clicks the app's own status item once the dialog is
answered, since MenuBarExtra has no API to open its window. It skips the click
if the panel is already open, which would close it. It finds the item through
the private `NSStatusBarWindow` class name, so if that changes it finds
nothing and does nothing.

**Open at login** is `SMAppService.mainApp`, behind `LoginItem` so tests use
a fake and previews a fixed one. Nothing stores the choice: the checkbox reads
the system's status, again whenever settings opens, so a change made in System
Settings shows, and after a change it reads back what actually happened. A
refusal is shown under it. If macOS wants approval first, it says so and offers
Login Items.

The icon is drawn in code. The only binaries in the repo are the README's
pictures in `docs/images`, drawn by `layoutcheck --readme` from an invented
fortnight with fixed dates (the panel, settings and the footer states): redraw
them after a visible change. It regenerates
only when `tools/make_icon.swift` changes. An aperture is a disc with a
hexagonal opening, with each hexagon edge continued past its vertex to the rim;
blades drawn as separate wedges read as a star.

EventKit reads whatever Calendar.app last synced. There is no public API to
force a refresh of a subscribed calendar and no last-refreshed timestamp, so
"Calendars updated" means when the app last read them, not when the feed last
synced. Decision was to accept that and rely on Calendar.app's refresh interval.

## MCP server

Local, read-only, stdio. No network, no port, no auth: the client launches it.
Nothing can be asked about beyond 90 days from today, counting today. A start
beyond that is refused, and a request running past it stops there. Wrong-typed or
misspelt arguments and impossible dates are refused too (`ToolArguments`), never
answered with a default: that would answer a different question from the one
asked. Out-of-range numbers such as `days: 9999` are clamped, since the answer
shows what it covered.
Tools are `get_availability(start, days, include_weekends)` and
`find_free_days(count, start, include_weekends)`, named so a future `hold_day`
sits beside them. The instructions and tool descriptions name whoever is set
under "MCP assistants" in settings, or "the user" if nobody is
(`OwnerName`). Nothing names David in code, so a copy given away doesn't either.
The server reads the name, and the status words the descriptions list, at
launch, so a change shows there when the client next starts it. The statuses in
each answer are worded from the settings at the time of asking. The synthetic
run reads none of it and answers in the default words.

Point a client at `/Applications/Studio Manager.app/Contents/MacOS/smcp`.
**Merge** that into a client config rather than replacing the file.

After changing `smcp` or the Kit, run `./make_app.sh install` and restart the
client. The installed copy goes stale with no symptom otherwise.

### The privacy boundary

**`PublicDay` is the only thing that leaves.** Date, weekday, client-safe status
and a coarse available flag, with no reference to the events behind a day. To
leak a title you would have to add a property to that type first, and
`PublicAvailabilityTests` fails if its field set grows.

Option status is disclosed on purpose, matching the email wording. Availability
still leaks shape without any titles: five unavailable weekdays reads as "away".

### Testing it

`SMCP_FAKE_DIARY=1` answers from `SyntheticDiary`, announced on stderr, without
touching EventKit or asking for calendar access. `./test_mcp.py` drives the real
binary over stdio. With no argument it builds a fresh debug binary first (`swift
build --show-bin-path` only prints a path, which once had the harness testing a
stale binary); give it a path to test a specific one.

`StudioManagerUITests` covers `AppModel` against injected fakes. `swift test`
reports each bundle separately, so read both totals rather than the last line.

`layoutcheck` measures the inner screens. It cannot reproduce MenuBarExtra's
sizing, so it cannot clear a layout for the menu bar: use `--png` to look at a
panel, and open the real app to be sure.

From 0.5.0 until 0.6.1 every `--png` render showed an empty diary:
`AppModel.preview` set the days before the hold style, and the preview suite
remembers the style between runs, so changing it refreshed from the empty fake
source. Look at a render before trusting it.

## Known issues

Found in the November 2026 review and left unfixed pending David's say-so.
"Confirmed" means reproduced; the rest come from reading the code.

1. Two calendars with the same name look identical in the chooser.
2. Access granted later in System Settings may not be noticed until relaunch.
3. Malformed JSON is logged and ignored rather than answered with a parse error.
4. Confirmed: a first call waiting on the permission prompt can time out the client.

A subscribed calendar whose feed has died is not detected. It stays listed with
its old events, and macOS doesn't tell apps when a feed last synced.

## Open threads

- Remote access: HTTP transport, a busy-only `.ics` feed, a launchd agent, then
  Tailscale private. Planned, not started. Whether Claude's connectors can reach
  a tailnet address needs checking first.
- `hold_day`, a write tool for the MCP server.
- Distribution: Developer ID and notarisation. Shelved.
- A question box in the app. Undecided.

## History

Started as a Python CLI, `studio_manager.py`, that fetched webcal feeds and asked
a local LLM to phrase the answer. Retired in November 2026 along with its setup
harness `smctl`; both are in git history.

The repo is public under MIT. Nothing from the real diary goes in code,
fixtures, docs or commit messages: invent names and dates.
