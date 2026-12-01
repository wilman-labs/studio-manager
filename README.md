# Studio Manager

A macOS menu bar app that answers "when am I free?" for a photographer or any
freelancer who works from booked jobs and holds.

<p align="center">
  <img src="docs/images/menubar.png" width="760" alt="The Studio Manager panel open under its menu bar icon, listing two weeks of days with coloured dots: confirmed, 1st option, 2nd option, personal and available.">
</p>

It reads the calendars you already have in Calendar.app, works out each day's
availability, and gives it to you three ways:

- **The menu bar panel.** Each working day with a coloured dot and what's on it.
  Click a date to open that day in Calendar.app, or an event to open it there.
- **Copy to clipboard.** A ready-to-paste list of dates for a client: just the
  free days, or every day saying Available or Unavailable. A third button adds
  what's on each day, for your own reference.
- **A local MCP server.** An assistant such as Claude can ask which days are
  free without ever seeing the diary.

Everything runs on your Mac. No feed URLs, accounts or credentials are stored,
nothing is sent anywhere, and there is no network code.

All names and dates in these pictures are invented.

## Install

Studio Manager is built from source on the Mac that runs it. There's no
download yet: a downloaded app would need Apple's Developer ID signing to open
without warnings. Building it yourself takes about ten minutes the first time
and needs no Apple account.

You need **macOS 14.5 (Sonoma) or later**. Check under Apple menu → About This
Mac.

<details>
<summary><h3>1. Get Apple's developer tools</h3></summary>

Building needs Swift and git. Both come in one free install from Apple, the
Command Line Tools. You don't need the full Xcode app, and you don't need an
Apple account.

Open Terminal (press ⌘ Space, type `Terminal`, press Return) and run:

```
swift --version
```

- **It prints `Swift version 6` or later.** You have both. Go to step 2.
- **Neither is installed.** A dialog offers to install the command line
  developer tools, or Terminal says `command not found`. Run:

  ```
  xcode-select --install
  ```

  Click **Install**, agree to the licence, and wait for it to finish. It's a
  large download, so allow a while on a slow connection. Then check both:

  ```
  swift --version
  git --version
  ```

  Each should print a version. If the dialog says the software isn't
  available, update macOS first in System Settings → General → Software
  Update, then try again.
- **It prints an older version.** Update the tools in System Settings →
  General → Software Update, or update Xcode from the App Store. If you have
  Xcode installed and it still reports an old version, point Terminal at it:
  `sudo xcode-select -s /Applications/Xcode.app` (asks for your Mac password).

</details>

### 2. Download and build

In Terminal:

```
git clone https://github.com/wilman-labs/studio-manager.git
cd studio-manager/mac
./make_app.sh install
```

This builds the app, checks that the bundled MCP server can't reveal anything
it shouldn't, and copies `Studio Manager.app` to your Applications folder. The
first build takes a few minutes.

### 3. Open it

```
open "/Applications/Studio Manager.app"
```

An aperture icon appears in the menu bar. There's no Dock icon. Click it, and:

1. Allow access to your calendars when asked.
2. Click **Choose calendars** and pick a calendar for each tier (see
   [Setup](#setup)). Click **Done**.
3. The first time you click a date, macOS asks whether Studio Manager may
   control Calendar. Allow it, or dates won't open in Calendar.app.

To have it open whenever you log in, tick **Open at login** at the bottom of
settings (the gear).

### Updating

Quit Studio Manager (the power button in the panel), then:

```
cd studio-manager
git pull
cd mac && ./make_app.sh install
```

macOS may ask for calendar access again after an update. That's expected: the
app is signed on your Mac rather than by a registered developer, so macOS can
treat a new build as a new app.

### Removing it

Quit it and drag `Studio Manager.app` from Applications to the Bin. To forget
the calendar choices as well:

```
defaults delete io.w-labs.studio-manager.shared
```

## Setup

Studio Manager reads the calendars Calendar.app shows. If yours live in Google,
iCloud or Exchange, add the account in System Settings → Internet Accounts, or
subscribe to a feed in Calendar.app with File → New Calendar Subscription.

<img src="docs/images/settings.png" width="340" align="right" alt="The settings screen, with one calendar chosen for each of Confirmed, 1st option, 2nd option and Personal, then the MCP assistants name and Open at login.">

Then give each tier a calendar:

| Tier | What goes in it |
|---|---|
| Confirmed | Booked jobs |
| 1st option | Strong holds |
| 2nd option | Weaker holds (optional, off until ticked) |
| Personal | Your own life: trips, appointments, reminders |

A tier can take more than one calendar.

Holds can be called options or pencils, with the switch at the top. The words
change everywhere a hold is named.

**MCP assistants** is the name the MCP server uses for you. Left blank, it says
"the user".

The choice is remembered by calendar, title and account, so a subscription
removed and re-added is found again. A match made by name is flagged until you
confirm it.

<br clear="right">

## How a day is decided

Working days are Monday to Friday. Weekends appear when you tick Include
weekends. Highest priority first:

| Situation | Panel | Client sees |
|---|---|---|
| Confirmed job | 🔴 red | Unavailable |
| 1st option | 🟠 orange | Unavailable (1st optioned) |
| Personal block | 🟣 purple | Unavailable |
| 2nd option | 🟡 yellow | Available (2nd optioned) |
| Short personal event, or nothing | 🟢 green | Available |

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

If a chosen calendar goes missing, the panel warns and copying is switched off,
so a diary with a hole in it is never sent out as free.

## Copy to clipboard

Three buttons under **Copy to clipboard**, each confirmed in the footer once
copied. With nothing to copy, the clipboard is left as it was. While a chosen
calendar is missing, all three are off.

<p align="center">
  <img src="docs/images/buttons.png" width="340" alt="The panel footer in four states: ready; just copied, with a green tick and 'Copied: free days'; nothing free, with 'No free days to copy'; and with a calendar missing, the three buttons greyed out.">
</p>

For the fortnight pictured above:

**Free days** copies only the days a client could book. A 2nd-optioned day is
included, labelled as such:

```
🟡 Wed 10 Mar: Available (2nd optioned)
🟢 Thu 11 Mar: Available
🟢 Fri 12 Mar: Available

🟢 Mon 15 Mar: Available
```

**All days** copies every day (⌘C does the same). **With notes** adds a second
half saying what's on each day. That half is for you, not a client:

```
🔴 Mon 8 Mar: Unavailable
🟠 Tue 9 Mar: Unavailable (1st optioned)
🟡 Wed 10 Mar: Available (2nd optioned)
🟢 Thu 11 Mar: Available
🟢 Fri 12 Mar: Available

🟢 Mon 15 Mar: Available
🔴 Tue 16 Mar: Unavailable
🔴 Wed 17 Mar: Unavailable
🔴 Thu 18 Mar: Unavailable
🟠 Fri 19 Mar: Unavailable (1st optioned)

Notes (your reference only):
Mon 8 Mar: Confirmed: Fabrikam editorial
Tue 9 Mar: 1st option: Contoso lookbook
Wed 10 Mar: 2nd option: Northwind campaign
Thu 11 Mar: Personal: Dentist

Mon 15 Mar: Personal: Weekly call
Tue 16 Mar: Personal: Lisbon trip
Wed 17 Mar: Personal: Lisbon trip
Thu 18 Mar: 2nd option: Northwind campaign; Confirmed: Tailwind product shoot
Fri 19 Mar: 1st option: Adventure Works hold
```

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

Restart the client. The first question may trigger the calendar permission
prompt for the server.

Tools:

- `get_availability(start, days, include_weekends)`
- `find_free_days(count, start, include_weekends)`

Asked on Mon 8 Mar for the next three free days in the fortnight pictured
above, it answers:

```
2027-03-10 (Wednesday): Available (2nd optioned)
2027-03-11 (Thursday): Available
2027-03-12 (Friday): Available
```

That is all it can say. Each day carries its date, weekday, client-safe status
and an available flag. Event titles, clients and personal plans have no route
out: the type the server returns has no field for them, and a test fails if one
is added. It answers up to 90 days ahead. Bad arguments are refused rather than
guessed at.

After updating the app, restart the client so it launches the new server.

## Development

Everything lives in `mac/`:

```
swift test                              # unit tests, synthetic events only
./test_mcp.py                           # the MCP server over real stdio
SMCP_FAKE_DIARY=1 .build/debug/smcp     # run the server on a synthetic diary
.build/debug/layoutcheck --png <dir>    # render every panel state to PNG
.build/debug/layoutcheck --readme ../docs/images   # redraw these pictures
```

Tests never touch a real calendar. [CLAUDE.md](CLAUDE.md) has the design notes,
the reasoning behind each rule, and what was tried and dropped.

## Limitations

- EventKit sees whatever Calendar.app last synced. There's no way to force a
  subscribed calendar to refresh, and a feed that has died isn't detected.
- Opening a repeating event in Calendar.app only works within two weeks of its
  first occurrence. Calendar.app's scripting can reach a series only at its
  start.
- The build is signed on your own Mac, so it can't be copied to another Mac:
  Gatekeeper rejects it there. Build it on each Mac instead.

## License

MIT. See [LICENSE](LICENSE).
