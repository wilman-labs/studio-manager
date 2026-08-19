import requests
from icalendar import Calendar
from datetime import datetime, timedelta, date
from openai import OpenAI
import os
from dotenv import load_dotenv

ENV_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), '.env')

ENV_TEMPLATE = """\
# Studio Manager environment config
# Paste your live iCal (webcal://) feed URLs below for each calendar, then rerun.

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
MODEL_NAME = "model-identifier"

if API_KEY is None:
    print("\n❌ ERROR: API Key not found!")
    print("Make sure you have a file named '.env' in this folder containing: LM_STUDIO_KEY=your_token_here")
    exit(1)

# ==============================================================================
# CORE ENGINE
# ==============================================================================

client = OpenAI(base_url=LM_STUDIO_URL, api_key=API_KEY)

# Highest to lowest priority. PERSONAL is deliberately excluded here — it never
# blocks availability on its own, it just gets attached as a note.
PRIORITY_ORDER = ["CONFIRMED", "1ST_OPTION", "2ND_OPTION"]
STATUS_LABELS = {
    "CONFIRMED": "Unavailable (Confirmed)",
    "1ST_OPTION": "Unavailable (1st optioned)",
    "2ND_OPTION": "Available (2nd optioned)",
}

def fetch_events_by_day():
    """
    Returns (events_by_day, failed_calendars).
    events_by_day: {date: [(priority, summary), ...]}
    failed_calendars: list of priority names that could not be fetched or parsed
    """
    events_by_day = {}
    failed_calendars = []
    now_naive = datetime.now().replace(tzinfo=None)
    future_limit = now_naive + timedelta(days=LOOKAHEAD_DAYS)

    for priority, url in CALENDARS.items():
        if not url:
            continue

        clean_url = url.replace("webcal://", "https://")

        try:
            response = requests.get(clean_url, timeout=FETCH_TIMEOUT)
            response.raise_for_status()
            gcal = Calendar.from_ical(response.content)

            for component in gcal.walk():
                if component.name == "VEVENT":
                    summary = str(component.get('summary'))
                    dtstart = component.get('dtstart').dt

                    if isinstance(dtstart, datetime):
                        start_naive = dtstart.replace(tzinfo=None)
                    elif isinstance(dtstart, date):
                        start_naive = datetime.combine(dtstart, datetime.min.time())
                    else:
                        continue

                    if now_naive <= start_naive <= future_limit:
                        events_by_day.setdefault(start_naive.date(), []).append((priority, summary))

        except requests.exceptions.RequestException as e:
            print(f"⚠️  Couldn't reach {priority} calendar ({type(e).__name__}: {e})")
            failed_calendars.append(priority)
        except Exception as e:
            print(f"⚠️  Couldn't parse {priority} calendar ({type(e).__name__}: {e})")
            failed_calendars.append(priority)

    return events_by_day, failed_calendars


def build_calendar_grid(events_by_day):
    """
    Builds the full day-by-day availability grid in Python. Date, weekday,
    and status are all computed here — not by the LLM — so they can never
    drift out of sync with each other. The LLM only ever reads this table,
    it never calculates a weekday or a status itself.
    """
    today = datetime.now().date()

    lines = []
    for i in range(LOOKAHEAD_DAYS):
        d = today + timedelta(days=i)
        day_events = events_by_day.get(d, [])
        present = {p for p, _ in day_events}

        status = "Available"
        for p in PRIORITY_ORDER:
            if p in present:
                status = STATUS_LABELS[p]
                break

        if status == "Available":
            personal_notes = [s for p, s in day_events if p == "PERSONAL"]
            if personal_notes:
                status += f" (Note: {'; '.join(personal_notes)})"

        lines.append(f"{d.strftime('%Y-%m-%d')} ({d.strftime('%A')}): {status}")

    return "\n".join(lines)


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

        calendar_grid = build_calendar_grid(events_by_day)

        system_prompt = (
            "You are a Studio Manager assistant. Below is a pre-computed "
            "calendar grid: every date, its correct day of the week, and its "
            "availability status have already been worked out. Treat this "
            "table as authoritative and complete.\n\n"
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
            "4. Do not use hedging language like 'tentatively' or 'likely'. "
            "Use the exact status text from the grid.\n"
        )

        prompt = f"""
        Current Date: {datetime.now().strftime('%Y-%m-%d (%A)')}

        Calendar Grid:
        {calendar_grid}

        User Question: {user_query}
        """

        try:
            completion = client.chat.completions.create(
                model=MODEL_NAME,
                messages=[
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": prompt}
                ],
                temperature=0
            )
            print("\nStudio Manager Response:\n", completion.choices[0].message.content)
        except Exception as e:
            print(f"\n❌ Error connecting to LM Studio: {e}")


if __name__ == "__main__":
    run_studio_manager()