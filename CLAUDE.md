# Studio Manager

CLI tool that answers "when am I free?" questions about David's photography studio calendar. Pulls live iCal feeds, works out availability in Python, then asks a local LLM (LM Studio) to phrase the answer.

Run: `python3 studio_manager.py` (underscore, not hyphen). Deps: `requests icalendar recurring_ical_events openai python-dotenv`.

## Ground rules

- **Never access David's calendars directly** (don't fetch the feed URLs, don't read them out of `.env`). Test with synthetic events built in code.
- Don't edit `.env`. David edits it himself.
- The LLM must never calculate dates, weekdays or statuses. All of that is done in Python and handed to the model as a finished grid. This was the fix for the original bug (model paired dates with the wrong weekdays).
- David prefers terse, direct replies. No em dashes.

## Config (`.env`)

```
CAL_CONFIRMED=
CAL_1ST=
CAL_2ND=
CAL_PERSONAL=
LM_STUDIO_KEY=
```

Each `CAL_` line can hold several links separated by commas; they're merged into that tier. If `.env` is missing the script writes this template and exits.

`MODEL_NAME` near the top of the script is currently `qwen/qwen3.8-27b`. If left as `"model-identifier"` it auto-picks the only loaded LM Studio model, or lists them if several are loaded.

## Availability rules

Priority, highest first: CONFIRMED > 1ST_OPTION > PERSONAL_BLOCK > 2ND_OPTION > plain PERSONAL.

| Situation | Grid / LLM label | Email label |
|---|---|---|
| Confirmed job | Unavailable (Confirmed) | Unavailable |
| 1st option | Unavailable (1st optioned) | Unavailable (1st optioned) |
| Personal event that blocks | Unavailable (Personal: name) | Unavailable |
| 2nd option | Available (2nd optioned) | Available (2nd optioned) |
| Short personal event | Available (Note: name) | Available |
| Nothing | Available | Available |

A personal event blocks a day if it's all-day, or overlaps 09:00-18:00 by `PERSONAL_BLOCK_HOURS` (4) or more.

- Working days Mon-Fri; weekends are dropped unless the query mentions weekend/Saturday/Sunday.
- Lookahead 90 days.
- Multi-day events are spread across every day they cover. iCal DTEND is exclusive (all-day end date, or a timed end at 00:00, doesn't count as a covered day). Timezone-aware times are converted to local time first.
- Recurring events are expanded with `recurring_ical_events`.
- If any calendar link fails to download or parse, the query is aborted rather than answered with gaps.

## Query windowing (token saving)

Python parses the query and only sends the relevant grid rows to the LLM:
- explicit dates ("8th", "8th sep", "Sep 8") -> padded window around the date
- "this/next week", "next two weeks", "this/next month", "next two months"
- a bare month name ("what's on in September")
- "all/everything/full/whole/entire" -> full range
- otherwise -> full 90 days, with runs of identical days collapsed into ranges

`max_tokens=2000` caps the LLM reply; a cut-off reply prints a warning.

## Output

1. LLM response, then a timing line `⏱ Xs (model)` covering only the LLM call.
2. "Copy for email" block built in Python (not by the LLM): `Mon 28 Sep: Available` lines with no notes, then "Notes (your reference only)" listing what's on each day. For a named date the email block covers just that Mon-Sun week.

Note the Swift version separates weeks with a blank line in both halves of the
block, and prefixes each client line with a traffic light (green available,
yellow 2nd optioned, orange 1st optioned, red unavailable). The Python one
does neither.

`DayAvailability.clientMarker` pairs with `clientLabel`. A confirmed job and a
personal block share red deliberately: both read "Unavailable", and the colour
must not hint which it was. The notes section carries no markers, since it is
for David rather than a client scanning for free days.

## History / open threads

- Model speed: qwen3.8-27b (dense, thinking on) is ~18 tok/s on M1 Max 64GB and can think for a very long time. Options discussed: gpt-oss-20b with reasoning effort set low/medium, or Qwen3-30B-A3B-Instruct-2507 (no thinking). Also suggested lowering LM Studio context length to ~8-16k.
- Personal events on a second calendar weren't being picked up; fixed by comma-separated links. David is adding the second link himself.

## macOS app (`mac/`)

Swift package, the eventual replacement for the CLI. Reads calendars through
**EventKit** (whatever is subscribed in Calendar.app) rather than fetching
webcal URLs, which deletes the feed fetching, `.env` credentials, iCal
parsing, recurrence expansion and timezone handling.

- `StudioManagerKit` — library. Tiers, calendar refs, tier mapping, EventKit
  source, and the availability rules (`AvailabilityEngine`, `DayAvailability`,
  `EmailBlock`).
- `smctl` — terminal harness for setup, not the shipping app.
- `swift test` runs the suite. `swift run smctl demo` exercises the mapping
  against fake calendars and needs no calendar permission.

Same rule as the Python side: **don't run the commands that read David's real
calendars** (`smctl calendars`, `map`, `unmap`, `show`). Write and build them,
let David run them. Use `FakeCalendarSource` for anything that needs data.

Tier mapping is stored in UserDefaults suite `com.davidwilman.studio-manager`,
keyed by identifier with the calendar title kept as a fallback: a subscription
removed and re-added in Calendar.app comes back with a new identifier, and
without the fallback the tier silently empties and a booked day reads as free.
Ambiguous titles are reported rather than guessed.

Known tradeoff vs the CLI: EventKit reads whatever Calendar.app last synced.
There is no public API to force-refresh a subscribed calendar and no exposed
last-refreshed timestamp, so the CLI's "abort rather than answer with gaps"
guarantee can't be reproduced exactly. Decision was to accept it and rely on
Calendar.app's refresh interval.

### Availability rules in Swift

Ported from the Python, with the Python's synthetic-event tests translated to
XCTest. Those tests are the specification: change a rule and change them
together.

`StudioEvent.daySpan` treats an end as exclusive only when it lands exactly on
midnight. That single rule covers both conventions at once: iCal's exclusive
DTEND and EventKit's habit of reporting an all-day end as 23:59:59 on the last
covered day. Neither needs special-casing.

Priority, highest first: confirmed > 1st option > personal block > 2nd option >
plain personal note.

A **timed** personal event blocks a day when it takes up `personalBlockHours`
(4) or more of 09:00-18:00, judged per day, so a trip leaving Friday evening
leaves Friday available.

An **all-day** personal event blocks only when it spans
`allDayBlockMinimumDays` (2) or more days. An all-day entry carries no time
information: it says something pertains to that day, not that it consumes it.
Treating every one as a full-day commitment made the least informative entries
the most restrictive, so a fortnightly bin-day reminder was turning away work
every other Friday. Length is what separates a marker (bin day, a birthday, a
deadline) from a trip or a holiday. Set the threshold to 1 to restore the old
behaviour.

An event whose Show As is **Free** never decides a status, on any tier. It
still appears in the notes. This is how a VAT return sitting on the bookings
calendar stops reading as a booking.

Caveat worth knowing: Calendar.app does not expose a Show As control for
all-day events, so David cannot set this himself. Whether an event reports
free or busy is decided by the calendar it lives on, and it varies across his
accounts: the VAT return reports free while bin day and birthdays report busy.
So Free is a signal to respect where it appears, not a lever to rely on.
Putting an event on the right calendar is the part he controls.

Note the Python CLI still has the old all-day rule and so still loses those
Fridays.

`DayAvailability.kind` is the structured answer the UI colours by.
`gridLabel` and `clientLabel` keep the exact wording of the Python output;
`clientLabel` discloses options on purpose but never a job name or a personal
plan.

### The app itself

`./make_app.sh` assembles `mac/build/Studio Manager.app` from the SwiftPM
build and ad-hoc signs it. The signature matters: without a stable one macOS
treats each rebuild as a new app and re-asks for calendar access every time.
`swift build` alone produces a bare binary, which can't be a menu bar app
because `LSUIElement` and the calendar usage string live in the Info.plist.

Menu bar only, no Dock icon. `MenuBarExtra` with `.menuBarExtraStyle(.window)`.
The mapping screen shows itself until every tier has a calendar behind it,
since an unmapped tier reads exactly like a free day.

### The icon

Drawn in code by `tools/make_icon.swift`, not stored as artwork, so there is
nothing binary in the repo to keep in sync and it regenerates at any size. A
rounded square with a vertical gradient and a six-blade aperture: a disc with
a hexagonal opening, with each hexagon edge continued past its vertex to the
rim. That continuation is what gives an iris its spiral; blades drawn as
separate wedges read as a star instead, which was the first attempt.

`make_app.sh` regenerates it only when the script changes, since compiling it
takes longer than the rest of the build, writes `build/icon-preview.png` for a
look, and keeps `build/StudioManager.iconset` so the individual sizes can be
checked. Worth checking at 16 and 32: an icon that only works at 512 is easy
to ship by accident.

**The panel is a fixed size** (`RootView.panelWidth` / `panelHeight`, 340x480).
A MenuBarExtra window grows to fit its content but will not shrink back, so
sizing to content left it stuck at the height of the tallest range shown, with
a dead region under the footer. A constant size has nothing to shrink, and the
panel stops jumping as the range changes. Lists fill the space between header
and footer and scroll inside it, which also means a ScrollView now gets a
definite height and no longer collapses.

Range presets live in `DateRangePreset` in the Kit rather than in the UI, so
they're tested. Weeks start Monday, computed from the weekday number rather
than `Calendar.firstWeekday`, which follows the Mac's region and would start
the week on Sunday for some locales.

Bundle identifiers are `io.w-labs.studio-manager` (plus `.smcp` and
`.smctl`), from the w-labs.io domain. Copyright reads
"Copyright 2026 Wilman Laboratories Ltd".

The shared UserDefaults suite is `io.w-labs.studio-manager.shared`,
deliberately not the bundle identifier: `UserDefaults(suiteName:)` rejects a
suite named after the app's own bundle id.

`TierMappingStore.shared` migrates from the pre-rename suite
(`com.davidwilman.studio-manager.shared`) on a first load that finds nothing,
and writes through so it happens once. Only `shared` wires the legacy suite:
a plain `init` leaves it nil, so tests never read what is really on the
machine. The migration never overwrites an existing mapping.

MCP tool descriptions keep David's name on purpose: an agent answering an
enquiry about him naming him is accurate. Worth revisiting if the server ever
goes beyond this machine.

## MCP server (`mac/Sources/smcp`)

Local stdio MCP server exposing availability to an MCP client such as Claude
Desktop. Read-only. No network, no port, no auth: it is launched by the client
and speaks JSON-RPC over stdin/stdout.

**It ships inside the app**, as a helper at
`Studio Manager.app/Contents/MacOS/smcp`. One artifact to install, one path to
point a client at. `./make_app.sh` builds both and prints the config snippet;
`./make_app.sh install` copies to `/Applications`, which is where the MCP path
should point, since a path into the repo's build directory is one
`git clean` or repo move away from breaking.

The helper keeps its own bundle identifier and its own embedded Info.plist, so
it prompts for calendar access as "smcp" with its own usage string rather than
inheriting the app's. Signed ad-hoc before the bundle is sealed around it.

`make_mcp.sh` now just defers to `make_app.sh`. Each build clears any old
loose `build/smcp`: leaving one means a config still pointing at it keeps
working while quietly going stale, and a loud failure is better.

Tools: `get_availability(start, days, include_weekends)` and
`find_free_days(count, start, include_weekends)`. Both read-only. Named so a
future `hold_day` sits beside them rather than replacing one.

### The privacy boundary

**`PublicDay` is the only thing that leaves the machine.** It carries date,
weekday, client-safe status and a coarse available flag, and holds no
reference to the events behind a day, so there is no field through which a job
name or a personal plan could leak. The restriction is structural, not a
convention: to leak a title you would have to add a property to that type
first. `PublicAvailabilityTests` builds a deliberately sensitive diary and
asserts none of its titles survive the projection, including a check that
`PublicDay` has not grown a field.

Option status *is* disclosed, matching the email wording: a caller sees
"Available (2nd optioned)" and "Unavailable (1st optioned)". That was a
deliberate choice, not an oversight. A confirmed job and a personal block both
read as a plain "Unavailable".

Horizon capped at `PublicAvailability.maximumHorizonDays` (90). Requests for
past dates are clamped to today, since a stale "Available" reads as a current
one. The server refuses rather than answering if a tier is unmapped or a
mapped calendar has gone missing, because an empty tier looks exactly like a
free day.

Worth remembering: availability leaks shape even without any titles. Five
consecutive unavailable weekdays reads as "away", not "busy".

### Testing it

`SMCP_FAKE_DIARY=1` makes the server answer from a synthetic diary of
deliberately sensitive titles instead of EventKit, so the whole path can be
exercised without touching a real calendar. It announces itself on stderr; an
answer from it must never be mistaken for a real one.

`./test_mcp.py` drives the real binary over stdio and checks the handshake,
both tools, the error paths and, above all, that none of those titles appear
anywhere in what the server writes. It was verified by injecting a real leak
(projecting `gridLabel` instead of `clientLabel`) and confirming it fails:
a privacy test that has never failed proves nothing.

The same habit removed a check from `layoutcheck`. It asserted the panel was
always 340x480, but `RootView`'s fixed frame clamps whatever `fittingSize`
reports, so it came back 340x480 even with a child demanding 900. It could not
fail, so it went. Panel sizing needs eyes on the real menu bar.

`layoutcheck --png <dir>` renders the panels to PNGs instead of measuring
them, which is the only way to see crowding, clipping or an overlap. The size
checks cannot, and this project has shipped all three.

Note `swift build --show-bin-path` only prints a path, it does not build. The
harness builds explicitly first, having initially been caught testing a stale
binary and passing against code that leaked.

`./make_app.sh` runs the harness against the helper it has just bundled and
refuses to ship if anything fails. Pass a path to `test_mcp.py` to check a
specific binary; with no argument it builds a fresh debug one.

Still worth watching for: the installed copy in `/Applications` goes stale
whenever the sources change, and nothing looks wrong when it does. Rerun
`./make_app.sh install` after any change to `smcp` or the Kit, and restart
Claude Desktop.
