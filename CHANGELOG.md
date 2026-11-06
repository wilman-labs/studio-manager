# Changelog

The version lives in `mac/Sources/StudioManagerKit/AppVersion.swift`. Numbers
are MAJOR.MINOR.PATCH: bump PATCH for a fix, MINOR for something new or a change
in behaviour, MAJOR for a change that breaks a saved mapping or an MCP client.
The build number is the commit count, so it moves on its own.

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
