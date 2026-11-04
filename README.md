# studio-manager

macOS menu bar app that answers "when am I free?" about a photography studio
calendar. Reads the calendars you already subscribe to in Calendar.app through
EventKit, so no feed URLs or credentials are stored anywhere.

Runs entirely locally, for the data security of client and business
information.

Also ships a local MCP server, so an assistant can be told which days are free
without being given the diary. It can report a date, its weekday and whether
the day is free or optioned, and structurally nothing else: job names, clients
and personal commitments have no route out.

```
cd mac && ./make_app.sh install
```
