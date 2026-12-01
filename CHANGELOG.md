# Changelog

The version lives in `mac/Sources/StudioManagerKit/AppVersion.swift`. Numbers
are MAJOR.MINOR.PATCH: bump PATCH for a fix, MINOR for something new or a change
in behaviour, MAJOR for a change that breaks a saved mapping or an MCP client.
The build number is the commit count, so it moves on its own.

## 0.8.0, 1 December 2026

### Added
- Open at login, a checkbox at the bottom of settings. It reads and changes
  the app's entry in System Settings → Login Items, so a change made there
  shows here too.
- A quit button on the calendar access screens. Before access was granted
  there was no way to quit.

### Changed
- Answering the calendar access dialog reopens the panel, which the dialog had
  closed, on the days or on the no-access screen.
- Light rules separate the calendars, MCP assistants and Open at login in
  settings.

## 0.7.0, 1 December 2026

### Added
- A Free days button copies only the days a client could book, 2nd options
  included.
- The footer confirms each copy, or says there was nothing to copy.

### Changed
- The copy buttons sit under a "Copy to clipboard" label and read Free days,
  All days (was Copy for email) and With notes (was Copy with notes).

### Fixed
- `layoutcheck --png` showed an empty diary in every render since 0.5.0.

## 0.6.1, 1 December 2026

### Fixed
- An event marked Free on the confirmed or option calendars no longer reads as
  available. An all-day 1st option marked Free went to a client as Available.
  Show As now counts only on the personal calendar. A reminder on a bookings
  calendar now blocks its day, so keep those on personal.

## 0.6.0, 11 November 2026

### Added
- Clicking a one-off event in the panel opens it in Calendar.app, selected, on
  the day clicked. A repeating event is a link only within two weeks of its
  first occurrence, and opens there: Calendar.app can only reach the series,
  and beyond that the jump could be years.
- Clicking a date opens Calendar.app's day view on it.
- Both need permission to control Calendar, asked the first time. Refused,
  Calendar.app still opens, as it was left.

## 0.5.0, 7 November 2026

### Added
- Holds can be called options or pencils, picked in settings. The words change
  everywhere a hold is named: settings, the panel, the email and the MCP
  server. Pencils read "Unavailable (heavy pencil)" and "Available (light
  pencil)".
- The weaker hold is optional. It is offered once the stronger hold has a
  calendar, and off it isn't required. With one kind of hold, a held day reads
  "Unavailable (optioned)" or "Unavailable (pencilled)", with no rank to invite
  a request for a 2nd.

### Changed
- The 2nd option caption no longer says "Pencilled", which would have steered
  someone with only pencils into the weaker tier and sent their held days out
  as available.
- The MCP server words each answer from the current settings, so a change to
  holds shows without restarting the client. The tool descriptions are still
  read at launch.

## 0.4.1, 6 November 2026

### Fixed
- The built app no longer carries the build machine's file paths, home folder
  included. They were in the debug symbols, which are now stripped, and
  `make_app.sh` refuses to finish if a `/Users/` path is left anywhere in it.

### Removed
- Carrying over a calendar mapping from the settings used before the rename to
  W-Labs identifiers. The app no longer contains the old name. Anyone moving
  straight from 0.3.0 or earlier picks their calendars again.

## 0.4.0, 6 November 2026

### Added
- A setting for the name the MCP server gives assistants. Blank means "the
  user", so a copy given to someone else names nobody.
- A version number with one source of truth, shown in settings and reported by
  the MCP server. `smcp --version` prints it.
- A remove button on a mapped calendar that no longer exists.

### Changed
- The MCP server stops at 90 days from today. A later start is refused, and a
  request running past it stops there.
- The MCP server refuses wrong-typed or misspelt arguments and impossible dates
  instead of answering something else.
- A calendar is only re-matched by name in the same account, and only if it
  isn't already mapped. The notice stays until confirmed.
- Settings has W-Labs where Quit was, with the version centred. With a tier empty
  it offers Back instead of Done.
- The app always opens on the main panel. With a tier empty it shows a message
  and a Choose calendars button instead of days, rather than opening on settings.

### Fixed
- A calendar removed while the app runs now triggers the warning.
- Copying is off while a mapped calendar is missing.
- The panel no longer answers from yesterday after being left running.

### Removed
- `smctl`, `make_mcp.sh` and the Python CLI. All are in git history.

## 0.3.0 and earlier

Not separately released. See git history.
