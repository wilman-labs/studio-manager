# Studio Manager

A macOS menu bar app that answers "when am I free?" for a photographer or any
freelancer who works from booked jobs and holds.

It reads the calendars you already subscribe to in Calendar.app, works out each
day's availability, and gives it to you three ways:

- **The menu bar panel.** Each working day with a coloured dot and what's on it.
  Click a date to open that day in Calendar.app, or an event to open it there.
- **Copy for email.** A ready-to-paste list of dates for a client, saying only
  Available or Unavailable, plus an optional notes half for your own reference.
- **A local MCP server.** An assistant such as Claude can ask which days are
  free without ever seeing the diary.

Everything runs on your Mac. No feed URLs, accounts or credentials are stored,
nothing is sent anywhere, and there is no network code.

## Requirements

- macOS 14 or later
- Xcode command line tools with Swift 6

## Install

```
git clone https://github.com/wilman-labs/studio-manager.git
cd studio-manager/mac
./make_app.sh install
```

This builds the app, runs the MCP server's checks against the exact binary it
bundles, and copies `Studio Manager.app` to `/Applications`. Run it without
`install` to build into `mac/build/` only.

The build is signed ad-hoc, not with a Developer ID, so build it on the Mac
that will run it. Gatekeeper rejects a copy moved to another Mac. A rebuild can
also ask for calendar access again.

## Setup

On first launch the app asks for calendar access, then for a calendar in each
tier:

| Tier | What goes in it |
|---|---|
| Confirmed | Booked jobs |
| 1st option | Strong holds |
| 2nd option | Weaker holds (optional, off until ticked) |
| Personal | Your own life: trips, appointments, reminders |

Holds can be called options or pencils. The words change everywhere a hold is
named. Settings also takes a name for MCP assistants to use; left blank, the
server says "the user".

The mapping is remembered by calendar identifier, title and account, so a
subscription removed and re-added in Calendar.app is found again. A match made
by name is flagged until you confirm it.

## How a day is decided

Working days are Monday to Friday. Weekends appear only when asked for. Highest
priority first:

| Situation | Panel | Client sees |
|---|---|---|
| Confirmed job | red | Unavailable |
| 1st option | orange | Unavailable (1st optioned) |
| Personal block | purple | Unavailable |
| 2nd option | yellow | Available (2nd optioned) |
| Short personal event, or nothing | green | Available |

- A timed personal event blocks a day when it takes up 4 or more hours of
  09:00 to 18:00 on that day.
- An all-day personal event blocks only when it spans 2 or more days. A
  single-day one, such as a birthday or a reminder, is a note. Give a real
  single-day commitment a time.
- Show As (Busy/Free) counts only on the personal calendar. On the confirmed
  and option calendars every event holds its day, because feeds often mark
  all-day events Free without anyone choosing it.
- A confirmed job and a personal block both read Unavailable to a client, so
  the wording never hints which it was.

If a mapped calendar goes missing, the panel warns and copying is switched off,
so a diary with a hole in it is never sent out as free.

## MCP server

The app bundles a read-only MCP server that talks over stdio. It has no port
and no network access. Add it to your client's config, merging with what's
there. For Claude Desktop, that's
`~/Library/Application Support/Claude/claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "studio-manager": {
      "command": "/Applications/Studio Manager.app/Contents/MacOS/smcp"
    }
  }
}
```

Tools:

- `get_availability(start, days, include_weekends)`
- `find_free_days(count, start, include_weekends)`

Each answer is a list of days, each with its date, weekday, client-safe status
and an available flag. That is all the server can say. Event titles, clients
and personal plans have no route out: the type the server returns has no field
for them, and a test fails if one is added. It answers up to 90 days ahead.
Bad arguments are refused rather than guessed at.

After rebuilding, restart the client so it launches the new server.

## Development

Everything lives in `mac/`:

```
swift test            # unit tests, synthetic events only
./test_mcp.py         # the MCP server over real stdio
SMCP_FAKE_DIARY=1 .build/debug/smcp   # run the server on a synthetic diary
.build/debug/layoutcheck --png <dir>  # render panels to PNG
```

Tests never touch a real calendar. `CLAUDE.md` has the design notes, the
reasoning behind each rule, and what was tried and dropped.

## Limitations

- EventKit sees whatever Calendar.app last synced. There's no way to force a
  subscribed calendar to refresh, and a feed that has died isn't detected.
- Opening a repeating event in Calendar.app only works within two weeks of its
  first occurrence. Calendar.app's scripting can reach a series only at its
  start.

## License

MIT. See [LICENSE](LICENSE).
