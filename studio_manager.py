import re
import time
import requests
from icalendar import Calendar
import recurring_ical_events
from datetime import datetime, timedelta, date
from openai import OpenAI
import os
from dotenv import load_dotenv

ENV_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), '.env')

ENV_TEMPLATE = """\
# Studio Manager environment config
# Paste your live iCal (webcal://) feed URLs below for each calendar, then rerun.
# To combine several calendars into one, separate the links with a comma:
#   CAL_PERSONAL=webcal://first-link,webcal://second-link

CAL_CONFIRMED=
CAL_1ST=
CAL_2ND=
CAL_PERSONAL=

# LM Studio local server API key (LM Studio > Developer > Local Server)
LM_STUDIO_KEY=
"""


def ensure_env_file():
    """If .env is missing, write a placeholder template next to the script
    and stop, rather than failing later with a vague 'missing URL' error."""
    if not os.path.exists(ENV_PATH):
        with open(ENV_PATH, 'w') as f:
            f.write(ENV_TEMPLATE)
        print(f"\n📝 No .env file found — created one at:\n   {ENV_PATH}")
        print("Fill in your calendar URLs and LM Studio key, then run this again.\n")
        exit(1)


ensure_env_file()

# Load the variables from the .env file
load_dotenv()

# ==============================================================================
# USER CONFIGURATION
# ==============================================================================

CALENDARS = {
    "CONFIRMED": os.getenv("CAL_CONFIRMED"),
    "1ST_OPTION": os.getenv("CAL_1ST"),
    "2ND_OPTION": os.getenv("CAL_2ND"),
    "PERSONAL": os.getenv("CAL_PERSONAL")
}

for priority, url in CALENDARS.items():
    if url is None:
        print(f"❌ ERROR: Missing {priority} URL in .env file!")
        exit(1)

WORKING_DAYS = "Monday to Friday"
WORKING_HOURS = "09:00 to 18:00"
LOOKAHEAD_DAYS = 90
FETCH_TIMEOUT = 10  # seconds, per calendar

LM_STUDIO_URL = "http://localhost:1234/v1"
API_KEY = os.getenv("LM_STUDIO_KEY")
MODEL_NAME = "qwen/qwen3.8-27b"

if API_KEY is None:
    print("\n❌ ERROR: API Key not found!")
    print("Make sure you have a file named '.env' in this folder containing: LM_STUDIO_KEY=your_token_here")
    exit(1)

# ==============================================================================
# CORE ENGINE
# ==============================================================================

client = OpenAI(base_url=LM_STUDIO_URL, api_key=API_KEY)


def resolve_model_name():
    """
    MODEL_NAME is left as the placeholder "model-identifier" by default.
    Rather than send that straight to LM Studio and get a 400 back, ask LM
    Studio what's actually loaded and pick sensibly:
      - a real MODEL_NAME was set above -> use it as-is
      - exactly one model loaded        -> use it, no need to ask
      - several models loaded           -> list them, ask the user to pick
      - none loaded                     -> tell the user to download/load one
    """
    if MODEL_NAME != "model-identifier":
        return MODEL_NAME

    try:
        model_ids = [m.id for m in client.models.list().data]
    except Exception as e:
        print(f"\n❌ Can't reach LM Studio at {LM_STUDIO_URL} ({e}).")
        print("Make sure LM Studio is running with the local server started "
              "(Developer tab > Start Server), then run this again.\n")
        exit(1)

    if not model_ids:
        print("\n❌ LM Studio is running but no model is downloaded yet.")
        print("Open LM Studio > Discover, download a model that fits your hardware, "
              "load it (Developer tab or My Models), then run this again.\n")
        exit(1)

    if len(model_ids) == 1:
        print(f"ℹ️  Using the only model loaded in LM Studio: {model_ids[0]}")
        return model_ids[0]

    print("\n❌ Multiple models are loaded in LM Studio, so I don't know which to use:")
    for mid in model_ids:
        print(f"   - {mid}")
    print("\nSet MODEL_NAME near the top of this script to one of the above, then run again.\n")
    exit(1)


MODEL_NAME = resolve_model_name()

# Personal events normally just add a note. A personal event blocks the day
# (Unavailable) when it's all-day, or when it takes up at least this many
# hours of the working day (09:00-18:00) on that date. E.g. a wedding running
# Fri 17:00 to Tue 18:00 blocks Mon and Tue, but Fri stays Available with a note.
WORK_START = datetime.strptime("09:00", "%H:%M").time()
WORK_END = datetime.strptime("18:00", "%H:%M").time()
PERSONAL_BLOCK_HOURS = 4

# Highest to lowest priority. Plain PERSONAL isn't here: it only adds a note.
PRIORITY_ORDER = ["CONFIRMED", "1ST_OPTION", "PERSONAL_BLOCK", "2ND_OPTION"]
STATUS_LABELS = {
    "CONFIRMED": "Unavailable (Confirmed)",
    "1ST_OPTION": "Unavailable (1st optioned)",
    "PERSONAL_BLOCK": "Unavailable (Personal)",
    "2ND_OPTION": "Available (2nd optioned)",
}


def _to_local_date(value):
    """date or datetime -> local calendar date. Timezone-aware datetimes are
    converted to the machine's local zone first, so an event stored in UTC
    lands on the right UK day."""
    if isinstance(value, datetime):
        if value.tzinfo is not None:
            value = value.astimezone()
        return value.date(), value.time()
    return value, None


def _event_day_span(event):
    """
    Returns (first_day, last_day) inclusive for an event, or None.
    iCal DTEND is exclusive: an all-day event ending on the 30th covers up to
    the 29th, and a timed event ending at exactly 00:00 doesn't touch that day.
    """
    dtstart = event.get('dtstart')
    if dtstart is None:
        return None
    first_day, _ = _to_local_date(dtstart.dt)

    dtend = event.get('dtend')
    if dtend is None:
        duration = event.get('duration')
        if duration is None:
            return first_day, first_day
        end_value = dtstart.dt + duration.dt
    else:
        end_value = dtend.dt

    last_day, end_time = _to_local_date(end_value)
    if end_time is None or end_time == datetime.min.time():
        last_day -= timedelta(days=1)  # exclusive end
    return first_day, max(first_day, last_day)


def _personal_blocks_day(event, day):
    """True if a personal event should make `day` Unavailable: it's an all-day
    event, or it overlaps the working day by PERSONAL_BLOCK_HOURS or more."""
    start = event.get('dtstart').dt
    if not isinstance(start, datetime):
        return True  # all-day event

    end_prop = event.get('dtend')
    if end_prop is not None:
        end = end_prop.dt
    elif event.get('duration') is not None:
        end = start + event.get('duration').dt
    else:
        return False  # timed event with no length: treat as a note

    if start.tzinfo is not None:
        start = start.astimezone().replace(tzinfo=None)
    if end.tzinfo is not None:
        end = end.astimezone().replace(tzinfo=None)

    work_start = datetime.combine(day, WORK_START)
    work_end = datetime.combine(day, WORK_END)
    overlap = min(end, work_end) - max(start, work_start)
    return overlap >= timedelta(hours=PERSONAL_BLOCK_HOURS)


def fetch_events_by_day():
    """
    Returns (events_by_day, failed_calendars).
    events_by_day: {date: [(priority, summary), ...]}
    failed_calendars: list of priority names that could not be fetched or parsed
    """
    events_by_day = {}
    failed_calendars = []
    today = datetime.now().date()
    end_date = today + timedelta(days=LOOKAHEAD_DAYS)

    for priority, url_list in CALENDARS.items():
        # Each .env entry can hold several links separated by commas, e.g. two
        # personal calendars both feeding PERSONAL.
        urls = [u.strip() for u in (url_list or "").split(",") if u.strip()]
        for n, url in enumerate(urls, start=1):
            label = priority if len(urls) == 1 else f"{priority} #{n}"
            _fetch_one_calendar(url, priority, label, today, end_date,
                                events_by_day, failed_calendars)

    return events_by_day, failed_calendars


def _fetch_one_calendar(url, priority, label, today, end_date, events_by_day, failed_calendars):
    """Downloads one iCal link and adds its events to events_by_day."""
    clean_url = url.replace("webcal://", "https://")

    try:
        response = requests.get(clean_url, timeout=FETCH_TIMEOUT)
        response.raise_for_status()
        gcal = Calendar.from_ical(response.content)

        # Expands recurring events (RRULE, RDATE, EXDATE, and any
        # one-off overridden instances) into their actual occurrences
        # within the lookahead window. Without this step, a weekly
        # recurring event only shows up on its very first occurrence —
        # every later instance is invisible to icalendar's plain walk().
        occurrences = recurring_ical_events.of(gcal).between(today, end_date)

        for occurrence in occurrences:
            summary = str(occurrence.get('summary'))
            span = _event_day_span(occurrence)
            if span is None:
                continue
            first_day, last_day = span

            # Multi-day events (a wedding weekend, a 3-day shoot) land on
            # every day they cover, not just the day they start. Clamped
            # to the lookahead window so an event that began before today
            # but is still running also shows up.
            d = max(first_day, today)
            while d <= min(last_day, end_date):
                day_priority = priority
                if priority == "PERSONAL" and _personal_blocks_day(occurrence, d):
                    day_priority = "PERSONAL_BLOCK"
                events_by_day.setdefault(d, []).append((day_priority, summary))
                d += timedelta(days=1)

    except requests.exceptions.RequestException as e:
        print(f"⚠️  Couldn't reach {label} calendar ({type(e).__name__}: {e})")
        failed_calendars.append(label)
    except Exception as e:
        print(f"⚠️  Couldn't parse {label} calendar ({type(e).__name__}: {e})")
        failed_calendars.append(label)


# ------------------------------------------------------------------------------
# QUERY WINDOWING
#
# Sending all 90 days on every query is the main token cost. Most queries only
# care about a specific week or two, so we pull explicit date mentions out of
# the query text here (in Python — deterministic, no LLM guessing involved)
# and only send the grid rows near those dates. If nothing date-like is found,
# we fall back to the full range, compressed.
# ------------------------------------------------------------------------------

MONTH_NAMES = {
    "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3,
    "apr": 4, "april": 4, "may": 5, "jun": 6, "june": 6, "jul": 7, "july": 7,
    "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
    "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
}

# "8th", "8th sep", "24th Aug" — day first, month optional
DAY_FIRST_RE = re.compile(r'\b(\d{1,2})(st|nd|rd|th)?(?:\s+([A-Za-z]+))?\b')
# "sep 8th", "August 24" — month first
MONTH_FIRST_RE = re.compile(r'\b([A-Za-z]+)\s+(\d{1,2})(?:st|nd|rd|th)?\b')

# Padding each side of a detected date. 6 days guarantees the full calendar
# week containing that date is covered no matter which weekday it falls on
# (including the weekend either side), so a Saturday booking can't get cut.
WINDOW_PADDING_DAYS = 6

# Phrases that mean "don't narrow it, show me everything". Matched on word
# boundaries: a plain substring test reads the "all" inside call, shall,
# small, actually and finally, which silently widened ordinary questions
# like "can you call me about the 8th?" to the entire lookahead.
FULL_RANGE_RE = re.compile(r'\b(all|everything|full|whole|entire)\b', re.IGNORECASE)


def _asks_for_full_range(query):
    return bool(FULL_RANGE_RE.search(query))


# Month words that are also ordinary English words. Only counted as a bare
# month request when capitalised, so "free in May?" narrows to May but
# "may I check the 8th?" doesn't drag the whole month in.
AMBIGUOUS_MONTH_WORDS = {"may", "march"}


def _week_bounds(some_date):
    """Monday-Sunday of the week containing some_date."""
    monday = some_date - timedelta(days=some_date.weekday())
    return monday, monday + timedelta(days=6)


def _add_months(some_date, n):
    """First of the month, n months after some_date's month."""
    month_index = some_date.month - 1 + n
    year = some_date.year + month_index // 12
    month = month_index % 12 + 1
    return date(year, month, 1)


def _month_bounds(some_date):
    """1st to last day of the month containing some_date."""
    first = _add_months(some_date, 0)
    next_first = _add_months(some_date, 1)
    return first, next_first - timedelta(days=1)


# Longer/more specific phrases first — matched independently (none of these
# are substrings of each other, so order only matters for readability).
RELATIVE_PHRASES = [
    ("next two weeks", lambda t: (_week_bounds(t + timedelta(weeks=1))[0], _week_bounds(t + timedelta(weeks=2))[1])),
    ("next 2 weeks", lambda t: (_week_bounds(t + timedelta(weeks=1))[0], _week_bounds(t + timedelta(weeks=2))[1])),
    ("next two months", lambda t: (_month_bounds(_add_months(t, 1))[0], _month_bounds(_add_months(t, 2))[1])),
    ("next 2 months", lambda t: (_month_bounds(_add_months(t, 1))[0], _month_bounds(_add_months(t, 2))[1])),
    ("this week", lambda t: _week_bounds(t)),
    ("next week", lambda t: _week_bounds(t + timedelta(weeks=1))),
    ("this month", lambda t: _month_bounds(t)),
    ("next month", lambda t: _month_bounds(_add_months(t, 1))),
]


def _relative_phrase_windows(query, today):
    """Returns (start, end) windows for any recognised relative phrase like
    'this week' or 'next two months', clamped into the lookahead range."""
    lowered = query.lower()
    windows = []
    for phrase, resolver in RELATIVE_PHRASES:
        if phrase in lowered:
            start, end = resolver(today)
            start = max(today, start)
            end = min(today + timedelta(days=LOOKAHEAD_DAYS - 1), end)
            if start <= end:
                windows.append((start, end))
    return windows


def _find_date_mentions(query):
    """
    Returns [(day, month_or_None), ...] for anything that looks confidently
    like a date: an ordinal ('8th') or a number paired with a real month
    name. Bare numbers ('2 weeks', '90 days') are deliberately ignored so a
    stray digit can't produce a wrong, silently-narrowed window.
    """
    mentions = []

    for m in DAY_FIRST_RE.finditer(query):
        day, suffix, word = int(m.group(1)), m.group(2), m.group(3)
        if not (1 <= day <= 31):
            continue
        month = MONTH_NAMES.get(word.lower()) if word else None
        if suffix or month:
            mentions.append((day, month))

    for m in MONTH_FIRST_RE.finditer(query):
        word, day = m.group(1), int(m.group(2))
        month = MONTH_NAMES.get(word.lower())
        if month and 1 <= day <= 31:
            mentions.append((day, month))

    return mentions


def _month_word_spans_used_by_day_mentions(query):
    """Character spans of month words already consumed by an explicit
    day+month match (e.g. the 'September' in '8th September'), so a bare
    month-name scan below doesn't also treat it as a whole-month request."""
    spans = []
    for m in DAY_FIRST_RE.finditer(query):
        if m.group(3) and m.group(3).lower() in MONTH_NAMES:
            spans.append(m.span(3))
    for m in MONTH_FIRST_RE.finditer(query):
        if m.group(1).lower() in MONTH_NAMES:
            spans.append(m.span(1))
    return spans


def _bare_month_windows(query, today):
    """
    Handles a month named on its own with no day number — 'what's happening
    in September' — which _find_date_mentions deliberately doesn't catch.
    Without this, a query like that falls through to the full 90-day
    fallback grid and leaves the LLM to do its own date filtering across the
    whole lookahead, which for a reasoning model can turn into a very long
    (and expensive) chain of thought.
    """
    used_spans = _month_word_spans_used_by_day_mentions(query)
    windows = []
    for m in re.finditer(r'\b([A-Za-z]+)\b', query):
        word = m.group(1)
        month = MONTH_NAMES.get(word.lower())
        if not month:
            continue
        if word.lower() in AMBIGUOUS_MONTH_WORDS and not word[:1].isupper():
            continue  # "may I", "march over there" — the verb, not the month
        if any(a <= m.start() < b for a, b in used_spans):
            continue  # already part of an explicit day+month mention

        candidate = date(today.year, month, 1)
        _, candidate_end = _month_bounds(candidate)
        if candidate_end < today:
            candidate = date(today.year + 1, month, 1)

        start, end = _month_bounds(candidate)
        start = max(today, start)
        end = min(today + timedelta(days=LOOKAHEAD_DAYS - 1), end)
        if start <= end:
            windows.append((start, end))
    return windows


def _resolve_anchor(day, month, today):
    """Turns a (day, month) mention into an actual upcoming date."""
    if month:
        try:
            candidate = date(today.year, month, day)
        except ValueError:
            return None
        if candidate < today - timedelta(days=1):
            try:
                candidate = date(today.year + 1, month, day)
            except ValueError:
                return None
        return candidate

    # No month given — nearest occurrence of this day-of-month from today,
    # checking this month then the next couple of months.
    y, m = today.year, today.month
    for _ in range(3):
        try:
            candidate = date(y, m, day)
            if candidate >= today - timedelta(days=1):
                return candidate
        except ValueError:
            pass
        m += 1
        if m > 12:
            m = 1
            y += 1
    return None


def extract_date_windows(query, today):
    """
    Returns a merged list of (start_date, end_date) windows covering the
    dates mentioned in the query, or None if the query doesn't name specific
    dates (or explicitly asks for everything) — signalling the caller to
    fall back to the full lookahead.
    """
    if _asks_for_full_range(query):
        return None

    windows = _relative_phrase_windows(query, today)
    windows += _bare_month_windows(query, today)

    for day, month in _find_date_mentions(query):
        anchor = _resolve_anchor(day, month, today)
        if anchor is None:
            continue
        start = max(today, anchor - timedelta(days=WINDOW_PADDING_DAYS))
        end = min(today + timedelta(days=LOOKAHEAD_DAYS - 1), anchor + timedelta(days=WINDOW_PADDING_DAYS))
        # A date that has already passed rolls to next year, which can land
        # outside the lookahead and invert the clamp. Drop it rather than
        # emit start > end, which selects no rows and hands the model an
        # empty grid under a note claiming the relevant dates are included.
        if start <= end:
            windows.append((start, end))

    if not windows:
        return None

    windows.sort()
    merged = [windows[0]]
    for start, end in windows[1:]:
        last_start, last_end = merged[-1]
        if start <= last_end + timedelta(days=1):
            merged[-1] = (last_start, max(last_end, end))
        else:
            merged.append((start, end))

    return merged


def _compress_grid_lines(entries):
    """Collapses runs of consecutive days sharing the same status into one
    line, e.g. '2026-08-24 (Monday) to 2026-08-28 (Friday): Available'."""
    lines = []
    i, n = 0, len(entries)
    while i < n:
        start_d, start_wd, status = entries[i]
        j = i
        while j + 1 < n and entries[j + 1][2] == status:
            j += 1
        if j == i:
            lines.append(f"{start_d.strftime('%Y-%m-%d')} ({start_wd}): {status}")
        else:
            end_d, end_wd, _ = entries[j]
            lines.append(
                f"{start_d.strftime('%Y-%m-%d')} ({start_wd}) to "
                f"{end_d.strftime('%Y-%m-%d')} ({end_wd}): {status}"
            )
        i = j + 1
    return lines


EVENT_KIND = {
    "CONFIRMED": "Confirmed",
    "1ST_OPTION": "1st option",
    "2ND_OPTION": "2nd option",
    "PERSONAL_BLOCK": "Personal",
    "PERSONAL": "Personal",
}


def compute_day_statuses(events_by_day, include_weekends=False):
    """
    One entry per day in the lookahead:
      (date, grid_status, client_status, note)
    grid_status   full label for the LLM, e.g. 'Unavailable (Personal: Wedding)'
    client_status just 'Available' / 'Unavailable', safe to send to a client
    note          what's actually on that day, for your reference only
    """
    today = datetime.now().date()
    days = []
    for i in range(LOOKAHEAD_DAYS):
        d = today + timedelta(days=i)
        if not include_weekends and d.weekday() >= 5:  # Sat=5, Sun=6
            continue

        day_events = events_by_day.get(d, [])
        present = {p for p, _ in day_events}

        status = "Available"
        for p in PRIORITY_ORDER:
            if p in present:
                status = STATUS_LABELS[p]
                if p == "PERSONAL_BLOCK":
                    names = [s for q, s in day_events if q == "PERSONAL_BLOCK"]
                    status = f"Unavailable (Personal: {'; '.join(names)})"
                break

        if status == "Available":
            personal_notes = [s for p, s in day_events if p == "PERSONAL"]
            if personal_notes:
                status += f" (Note: {'; '.join(personal_notes)})"

        # Options are shown to clients; job names and personal plans aren't.
        # Follows the same priority as the grid, so a confirmed job still
        # reads plain Unavailable even if the day also carries an option.
        if status in (STATUS_LABELS["1ST_OPTION"], STATUS_LABELS["2ND_OPTION"]):
            client_status = status
        elif status.startswith("Unavailable"):
            client_status = "Unavailable"
        else:
            client_status = "Available"
        note = "; ".join(f"{EVENT_KIND[p]}: {s}" for p, s in day_events)
        days.append((d, status, client_status, note))
    return days


def email_windows(query, today):
    """
    Date ranges for the copy/paste email block. Same as the LLM windows,
    except a named date ('w/c 8th sep') becomes just that Mon-Sun week rather
    than the padded two-week window the LLM gets.
    """
    if _asks_for_full_range(query):
        return None
    windows = _relative_phrase_windows(query, today) + _bare_month_windows(query, today)
    for day, month in _find_date_mentions(query):
        anchor = _resolve_anchor(day, month, today)
        if anchor is None:
            continue
        start, end = _week_bounds(anchor)
        start = max(today, start)
        end = min(today + timedelta(days=LOOKAHEAD_DAYS - 1), end)
        if start <= end:
            windows.append((start, end))
    return sorted(set(windows)) or None


def build_email_block(events_by_day, windows, include_weekends=False):
    """Plain-text availability list for pasting into an email (no notes),
    followed by a notes section for your own reference."""
    days = [entry for entry in compute_day_statuses(events_by_day, include_weekends)
            if any(w[0] <= entry[0] <= w[1] for w in windows)]
    if not days:
        return None

    # e.g. "Mon 28 Sep: Available". Built by hand so there's no leading zero
    # on the day and it behaves the same on every OS.
    def fmt(d):
        return f"{d.strftime('%a')} {d.day} {d.strftime('%b')}"

    email_lines = [f"{fmt(d)}: {client}" for d, _, client, _ in days]
    note_lines = [f"{fmt(d)}: {note}" for d, _, _, note in days if note]

    block = "\n".join(email_lines)
    if note_lines:
        block += "\n\nNotes (your reference only):\n" + "\n".join(note_lines)
    return block


def build_calendar_grid(events_by_day, windows=None, include_weekends=False):
    """
    Builds the availability grid in Python — date, weekday, and status are
    all computed here, never by the LLM, so they can never drift out of
    sync with each other.

    Saturdays and Sundays are skipped by default (WORKING_DAYS is "Monday
    to Friday"), unless include_weekends is set.

    If `windows` is given, only those date ranges are emitted, one line per
    day — this is the main token saver for a targeted query. Otherwise the
    full lookahead is emitted with consecutive identical-status days
    collapsed into a single range line.
    """
    all_days = [(d, d.strftime('%A'), status)
                for d, status, _, _ in compute_day_statuses(events_by_day, include_weekends)]

    if windows:
        selected = [entry for entry in all_days if any(w[0] <= entry[0] <= w[1] for w in windows)]
        return "\n".join(f"{d.strftime('%Y-%m-%d')} ({wd}): {status}" for d, wd, status in selected)

    return "\n".join(_compress_grid_lines(all_days))


def wants_weekends(query):
    """True if the query itself brings up weekends, so the default
    Mon-Fri-only filter should be lifted for this one query."""
    lowered = query.lower()
    return any(kw in lowered for kw in ("weekend", "saturday", "sunday"))




def run_studio_manager():
    print("\n" + "=" * 50)
    print("📸 PHOTOGRAPHER STUDIO MANAGER ACTIVE")
    print(f"Window: {LOOKAHEAD_DAYS} days | Hours: {WORKING_HOURS}, {WORKING_DAYS}")
    print("Type 'exit' to close the program.")
    print("=" * 50 + "\n")

    while True:
        user_query = input("\nQuery Schedule > ")
        if user_query.lower() == 'exit':
            break

        print("Syncing with live calendars...")
        events_by_day, failed_calendars = fetch_events_by_day()

        if failed_calendars:
            print(f"\n❌ Can't give a reliable answer — couldn't reach: {', '.join(failed_calendars)}.")
            print("A hidden booking on that calendar could contradict whatever I'd say, so I'm not going to guess.")
            print("Check your connection and try again.\n")
            continue

        today = datetime.now().date()
        windows = extract_date_windows(user_query, today)
        include_weekends = wants_weekends(user_query)
        calendar_grid = build_calendar_grid(events_by_day, windows, include_weekends)

        if windows:
            grid_note = "Only the dates relevant to your question are included below."
        else:
            grid_note = (
                "The full lookahead is included below. Unbroken runs of the same "
                "status are merged into a single 'X to Y' range line."
            )
        if include_weekends:
            grid_note += " Weekends are included below since you asked about them."
        else:
            grid_note += " Weekends are excluded (WORKING_DAYS is Monday to Friday) unless you ask for them."

        system_prompt = (
            "You are a Studio Manager assistant. Below is a pre-computed "
            "calendar grid: every date, its correct day of the week, and its "
            "availability status have already been worked out. Treat this "
            "table as authoritative.\n\n"
            "RULES:\n"
            "1. Never calculate or guess a day of the week. Only use the "
            "weekday shown in parentheses next to each date in the grid.\n"
            "2. Never recompute or reword a status. Copy the status text "
            "exactly as it appears in the grid.\n"
            "3. If asked for a week (e.g. 'w/c 24th Aug'), locate that date "
            "in the grid, identify the Monday it falls under, and list the "
            "days from that Monday onward (Mon-Fri unless asked otherwise) "
            "using the grid's own dates and weekdays — not the date the "
            "user typed.\n"
            "4. A line reading 'DATE (Day) to DATE (Day): STATUS' means every "
            "day in that inclusive range has that exact status.\n"
            "5. If a date the user asks about isn't covered by the grid at "
            "all, say so rather than guessing — don't invent a status.\n"
            "6. Do not use hedging language like 'tentatively' or 'likely'. "
            "Use the exact status text from the grid.\n"
        )

        prompt = f"""
        Current Date: {today.strftime('%Y-%m-%d (%A)')}

        {grid_note}

        Calendar Grid:
        {calendar_grid}

        User Question: {user_query}
        """

        try:
            request_started = time.perf_counter()
            completion = client.chat.completions.create(
                model=MODEL_NAME,
                messages=[
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": prompt}
                ],
                temperature=0,
                max_tokens=2000  # circuit breaker — stops a bad query from
                                 # spinning indefinitely on a reasoning model
            )
            elapsed = time.perf_counter() - request_started
            choice = completion.choices[0]
            print("\nStudio Manager Response:\n", choice.message.content)
            print(f"\n⏱  {elapsed:.2f}s ({MODEL_NAME})")
            if choice.finish_reason == "length":
                print("⚠️  Cut off at the token limit — likely went down a long reasoning tangent. "
                      "Try narrowing the question (a specific week or month) if this keeps happening.")
        except Exception as e:
            if "model_not_found" in str(e) or "Invalid model identifier" in str(e):
                print(f"\n❌ LM Studio no longer has '{MODEL_NAME}' loaded (it may have been "
                      "unloaded or swapped since this script started).")
                print("Load it again in LM Studio, or restart this script to pick up whatever's "
                      "currently loaded.\n")
            else:
                print(f"\n❌ Error connecting to LM Studio: {e}")

        # Built straight from the calendar data in Python, not by the LLM, so
        # it's always accurate and prints even if the model call fails.
        e_windows = email_windows(user_query, today)
        if e_windows:
            block = build_email_block(events_by_day, e_windows, include_weekends)
            if block:
                print("\n---------- Copy for email ----------\n")
                print(block)
                print("\n------------------------------------")


if __name__ == "__main__":
    run_studio_manager()
