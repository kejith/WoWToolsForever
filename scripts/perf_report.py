# /// script
# requires-python = ">=3.11"
# dependencies = ["lupa>=2.0"]
# ///
"""Prints the performance log of the addon (`/wtf perf on`, play, then /reload or log out).

    uv run scripts/perf_report.py              # the newest session: every label, the slowest frames
    uv run scripts/perf_report.py --session 2  # the one before it
    uv run scripts/perf_report.py --slow 40    # more slow frames
    uv run scripts/perf_report.py --json       # all sessions, machine-readable
    uv run scripts/perf_report.py --file path/to/WoWToolsForever.lua

The file is found through WOW_FOREVER_DIR (default: the WSL path of the Windows install); the newest one wins.
It may come from a bug report, so it runs in a Lua state without Python access and system libraries.
"""

import argparse
import glob
import json
import os
import sys
import time

DEFAULT_DIR = "/mnt/c/Program Files (x86)/World of Warcraft/_forever_"


def find_file():
    base = os.environ.get("WOW_FOREVER_DIR") or DEFAULT_DIR
    found = glob.glob(os.path.join(glob.escape(base), "WTF", "Account", "*", "SavedVariables", "WoWToolsForever.lua"))
    if not found:
        sys.exit(f"no WoWToolsForever.lua below {base}")
    return max(found, key=os.path.getmtime)


def to_py(value):
    if not hasattr(value, "items"):
        return value
    keys = list(value.keys())
    if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
        return [to_py(value[k]) for k in sorted(keys)]
    return {k: to_py(v) for k, v in value.items()}


def load(path):
    """The saved sessions, newest first."""
    from lupa.lua51 import LuaRuntime

    lua = LuaRuntime(register_eval=False, register_builtins=False)
    lua.execute("python, os, io, debug, require, package, dofile, loadfile, loadstring, load = nil")
    with open(path, encoding="utf-8", errors="replace") as f:
        lua.execute(f.read())
    account = lua.globals().WoWToolsForever_Account
    perf = to_py(account["perf"]) if account and account["perf"] else {}
    return perf.get("sessions") or []


def show(s, slow_count):
    frames, native = s["frames"], s.get("native") or {}
    print(f"{time.strftime('%Y-%m-%d %H:%M', time.localtime(s['started']))}, {s['secs'] / 60:.0f} min, "
          f"addon {s.get('addon')}, build {s.get('build')}")
    for key, ms in (("over1", 1), ("over5", 5), ("over10", 10)):
        print(f"  frames over {ms:>2} ms: {frames[key]:>5} measured, {native.get(key, '?'):>5} counted by the game")
    print(f"\n{'label (includes the labels inside it)':<44}{'calls':>7}{'total ms':>10}{'avg':>8}{'max':>8}{'>5':>5}{'>10':>5}")
    for label, st in sorted((s["labels"] or {}).items(), key=lambda kv: -kv[1]["sum"]):
        print(f"{label:<44}{st['n']:>7}{st['sum']:>10.1f}{st['sum'] / st['n']:>8.2f}{st['max']:>8.1f}{st['over5']:>5}{st['over10']:>5}")
    slow = sorted(s["slow"] or [], key=lambda f: -f["ms"])
    if slow:
        print(f"\nslowest frames ({min(slow_count, len(slow))} of {len(slow)} kept)")
    for f in slow[:slow_count]:
        print(f"  {f['t'] / 60:>6.1f} min {f['ms']:>6.1f} ms  {f['what']}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--file")
    ap.add_argument("--session", type=int, default=1, help="1 is the newest")
    ap.add_argument("--slow", type=int, default=15, help="how many slow frames to print")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    sessions = load(args.file or find_file())
    if args.json:
        print(json.dumps(sessions, indent=1, ensure_ascii=False))
    elif not 1 <= args.session <= len(sessions):
        sys.exit(f"{len(sessions)} session(s) saved: type /wtf perf on, play, then /reload or log out")
    else:
        show(sessions[args.session - 1], args.slow)


if __name__ == "__main__":
    main()
