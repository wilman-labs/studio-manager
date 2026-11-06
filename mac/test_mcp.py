#!/usr/bin/env python3
"""End-to-end check of the MCP server over real stdio.

Runs the actual binary with SMCP_FAKE_DIARY=1 so the whole path is exercised
(JSON-RPC in, PublicDay out) without reading a real calendar. The diary it
uses is full of titles that must never escape, so the headline assertion is
that none of them appear anywhere in what the server writes.
"""
import json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))

if len(sys.argv) > 1:
    # Test a specific binary, so make_app.sh can check the one it just
    # bundled rather than a debug build that happens to be nearby.
    BIN = os.path.abspath(sys.argv[1])
    if not os.path.exists(BIN):
        sys.exit(f"no binary at {BIN}")
else:
    # Build first, explicitly. `--show-bin-path` only prints a path, it does
    # not build, so asking for the path alone silently tests whatever binary
    # was left lying around from last time.
    build = subprocess.run(["swift", "build", "--product", "smcp"],
                           cwd=HERE, capture_output=True, text=True)
    if build.returncode != 0:
        print(build.stderr or build.stdout)
        sys.exit("build failed")
    BIN = subprocess.run(["swift", "build", "--product", "smcp", "--show-bin-path"],
                         cwd=HERE, capture_output=True, text=True).stdout.strip() + "/smcp"

print(f"testing {BIN}\n")

SECRETS = ["Fabrikam", "Contoso", "Northwind", "catalogue", "Alex", "Jude",
           "Reunion", "Robin", "editorial", "bday"]

REQUESTS = [
    {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}},
    {"jsonrpc": "2.0", "method": "notifications/initialized"},
    {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
    {"jsonrpc": "2.0", "id": 3, "method": "tools/call",
     "params": {"name": "get_availability", "arguments": {"days": 7, "include_weekends": True}}},
    {"jsonrpc": "2.0", "id": 4, "method": "tools/call",
     "params": {"name": "find_free_days", "arguments": {"count": 3}}},
    {"jsonrpc": "2.0", "id": 5, "method": "tools/call",
     "params": {"name": "get_availability", "arguments": {"start": "not-a-date"}}},
    {"jsonrpc": "2.0", "id": 6, "method": "tools/call",
     "params": {"name": "get_availability", "arguments": {"days": 9999}}},
    {"jsonrpc": "2.0", "id": 7, "method": "tools/call",
     "params": {"name": "wipe_diary", "arguments": {}}},
    {"jsonrpc": "2.0", "id": 8, "method": "get_secrets"},
    {"jsonrpc": "2.0", "id": 9, "method": "tools/call",
     "params": {"name": "get_availability", "arguments": {"start": "2099-01-05", "days": 5}}},
    {"jsonrpc": "2.0", "id": 10, "method": "tools/call",
     "params": {"name": "find_free_days", "arguments": {"start": "2099-01-05"}}},
    {"jsonrpc": "2.0", "id": 11, "method": "tools/call",
     "params": {"name": "get_availability", "arguments": {"start": "2027-02-31"}}},
    {"jsonrpc": "2.0", "id": 12, "method": "tools/call",
     "params": {"name": "get_availability", "arguments": {"start": 20301231}}},
    {"jsonrpc": "2.0", "id": 13, "method": "tools/call",
     "params": {"name": "get_availability", "arguments": {"days": 2.5}}},
    {"jsonrpc": "2.0", "id": 14, "method": "tools/call",
     "params": {"name": "get_availability", "arguments": {"strat": "2026-12-01"}}},
]

env = dict(os.environ, SMCP_FAKE_DIARY="1")
proc = subprocess.run([BIN], input="\n".join(json.dumps(r) for r in REQUESTS) + "\n",
                      capture_output=True, text=True, env=env, timeout=60)
raw = proc.stdout

passed, failed = [], []
def check(name, ok, detail=""):
    (passed if ok else failed).append((name, detail))
    print(f"{'ok  ' if ok else 'FAIL'}  {name}" + (f"\n        {detail}" if detail and not ok else ""))

# Every line on stdout must be a JSON-RPC message; a stray print breaks the session.
lines = [l for l in raw.splitlines() if l.strip()]
try:
    msgs = [json.loads(l) for l in lines]
    check("stdout is pure JSON-RPC", True)
except Exception as e:
    check("stdout is pure JSON-RPC", False, str(e)); msgs = []

by_id = {m.get("id"): m for m in msgs}
check("notification drew no reply", len(msgs) == 14, f"got {len(msgs)} replies for 14 ids")

init = by_id.get(1, {}).get("result", {})
check("initialize handshake", init.get("protocolVersion") == "2025-06-18"
      and init.get("serverInfo", {}).get("name") == "studio-manager")

source = open(os.path.join(HERE, "Sources/StudioManagerKit/AppVersion.swift")).read()
expected = re.search(r'static let current = "(.+?)"', source).group(1)
check("reports the version in the source", init.get("serverInfo", {}).get("version") == expected,
      f"server says {init.get('serverInfo', {}).get('version')}, source says {expected}")
printed = subprocess.run([BIN, "--version"], capture_output=True, text=True).stdout.strip()
check("--version prints it", printed == expected, f"printed {printed!r}, source says {expected}")

tools = {t["name"] for t in by_id.get(2, {}).get("result", {}).get("tools", [])}

# The synthetic run reads no settings, so the wording falls back to the generic
# owner. A copy given away must not name the original one.
wording = [init.get("instructions", "")] + [t.get("description", "")
           for t in by_id.get(2, {}).get("result", {}).get("tools", [])]
check("wording names nobody by default",
      all("the user" in w and "David" not in w for w in wording), str(wording)[:160])
check("both tools advertised", tools == {"get_availability", "find_free_days"}, str(tools))

avail = by_id.get(3, {}).get("result", {})
rows = avail.get("structuredContent", {}).get("days", [])
check("get_availability returned rows", len(rows) == 7, f"{len(rows)} rows")
check("rows carry exactly the four public fields",
      all(set(r) == {"date", "weekday", "status", "available"} for r in rows))
check("statuses are client-safe wording",
      set(r["status"] for r in rows) <= {"Available", "Unavailable",
                                         "Available (2nd optioned)", "Unavailable (1st optioned)"},
      str(sorted(set(r["status"] for r in rows))))

free = by_id.get(4, {}).get("result", {}).get("structuredContent", {}).get("days", [])
check("find_free_days returns only free days", free and all(r["available"] for r in free))
check("find_free_days honours count", len(free) <= 3, f"{len(free)} rows")

bad = by_id.get(5, {}).get("result", {})
check("bad date refused, not guessed",
      bad.get("isError") is True and "yyyy-MM-dd" in json.dumps(bad))

capped = by_id.get(6, {}).get("result", {}).get("structuredContent", {}).get("days", [])
check("horizon capped at 90 days", 0 < len(capped) <= 90, f"{len(capped)} rows")

for rid, tool in [(9, "get_availability"), (10, "find_free_days")]:
    far = by_id.get(rid, {}).get("result", {})
    check(f"{tool} refuses a start beyond the horizon",
          far.get("isError") is True and "structuredContent" not in far, json.dumps(far)[:120])

for rid, what in [(11, "an impossible date"), (12, "a numeric start"),
                  (13, "a fractional day count"), (14, "a misspelt argument")]:
    refused = by_id.get(rid, {}).get("result", {})
    check(f"refuses {what}",
          refused.get("isError") is True and "structuredContent" not in refused, json.dumps(refused)[:120])

check("unknown tool rejected", "error" in by_id.get(7, {}) or by_id[7]["result"].get("isError"))
check("unknown method rejected", "error" in by_id.get(8, {}))

# The one that matters.
leaked = [s for s in SECRETS if s.lower() in raw.lower()]
check("no diary title anywhere in stdout", not leaked, f"leaked: {leaked}")

print(f"\n{len(passed)} passed, {len(failed)} failed")
if "SMCP_FAKE_DIARY" not in proc.stderr:
    print("WARNING: fake-diary mode was not announced on stderr")
sys.exit(1 if failed else 0)
