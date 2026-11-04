# Studio Manager

macOS menu bar app that answers "when am I free?" about David's photography
studio calendar. Reads the calendars subscribed in Calendar.app through
EventKit, works out availability in Swift, and surfaces it three ways: the
menu bar panel, a copy-for-email block, and a local MCP server.

Everything lives in `mac/`. Build and install with `./make_app.sh install`.

## Ground rules

- **Never access David's calendars directly.** Test with synthetic events
  built in code: `FakeCalendarSource`, `FakeEventSource`, `SMCP_FAKE_DIARY=1`.
  Don't run the `smctl` commands that read real calendars (`calendars`, `map`,
  `unmap`, `show`, `availability`, `audit`). Write and build them, let David
  run them.
- **Dates, weekdays and statuses are computed in code, never by a model.**
  This was the fix for the original bug, where a model paired dates with the
  wrong weekdays. It is also why the MCP server hands a caller the weekday
  alongside each date rather than letting it work one out.
- David prefers terse, direct replies. No em dashes.
- **A test that has never failed proves nothing.** Break the thing on purpose
  and watch the test catch it. Three checks in this project passed against
  known-broken code before being fixed or deleted: the MCP privacy harness
  (testing a stale binary), the panel size assertion (clamped by the frame it
  was measuring), and the layout collapse check (not reproducible offscreen).

## History

Started as a Python CLI, `studio_manager.py`: fetched webcal feeds, computed
availability, then asked a local LLM through LM Studio to phrase the answer.
Retired in November 2026 once the app replaced every part of it. The code is
in git history.

What carried over, and why it is the way it is:

- **The availability rules**, ported to Swift with the Python's
  synthetic-event tests as the specification.
- **No model computes anything.** The original bug was a model pairing dates
  with the wrong weekdays. The fix moved all of it into code and handed the
  model a finished grid; the app drops the model from the default path
  altogether.
- **The copy-for-email block was never the model's job**, which is why it kept
  working on the days the model didn't.

What the move to EventKit deleted outright: feed fetching, `.env` credentials,
iCal parsing, recurrence expansion and timezone conversion, since the OS does
all of it. The GUI deleted the natural-language query-windowing layer, and
both of that layer's bugs went with it.

**`.env` is now unused.** It still holds live webcal URLs, which are bearer
credentials: anyone holding one can read that whole calendar. Worth deleting,
but David does that himself.

## macOS app (`mac/`)

Swift package. This is the whole project now. Reads calendars through
**EventKit** (whatever is subscribed in Calendar.app) rather than fetching
webcal URLs.

- `StudioManagerKit` — library. Tiers, calendar refs, tier mapping, EventKit
  source, and the availability rules (`AvailabilityEngine`, `DayAvailability`,
  `EmailBlock`).
- `smctl` — terminal harness for setup, not the shipping app.
- `swift test` runs the suite. `swift run smctl demo` exercises the mapping
  against fake calendars and needs no calendar permission.

Tier mapping is stored in UserDefaults suite `com.davidwilman.studio-manager`,
keyed by identifier with the calendar title kept as a fallback: a subscription
removed and re-added in Calendar.app comes back with a new identifier, and
without the fallback the tier silently empties and a booked day reads as free.
Ambiguous titles are reported rather than guessed.

Known tradeoff: EventKit reads whatever Calendar.app last synced.
There is no public API to force-refresh a subscribed calendar and no exposed
last-refreshed timestamp, so the original CLI's "abort rather than
answer with gaps" guarantee can't be reproduced exactly. Decision was to accept it and rely on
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

`DayAvailability.kind` is the structured answer the UI colours by.
`gridLabel` and `clientLabel` keep the exact wording of the original output;
`clientLabel` discloses options on purpose but never a job name or a personal
plan.

### The copy-for-email block

`EmailBlock` builds it from calendar data, never from a model. Two halves: the
client list, then "Notes (your reference only)" with what is actually on each
day.

Weeks are separated by a blank line in both halves, grouped Monday-start via
`DateRangePreset.startOfWeek` rather than `Calendar.firstWeekday`, which would
put a Sunday at the top of its own group under some region settings.

Each client line carries a traffic light from `DayAvailability.clientMarker`:
green available, yellow 2nd optioned, orange 1st optioned, red unavailable. A
confirmed job and a personal block share red deliberately, since both read
"Unavailable" and the colour must not hint which it was. The notes half is
unmarked: it is for David, not for a client scanning for free days.

`clientOnly` splits the halves on the notes heading rather than on a blank
line, so the week breaks cannot bleed notes into the client half.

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
