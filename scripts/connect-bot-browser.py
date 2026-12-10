#!/usr/bin/env python3
"""Points bots at the bot browser, or puts them back.

Each bot's `browser.cdp_url` is set to the bot browser's DevTools port with `hermes config set`, and what it
was before is kept in ~/.hermes/app-bridge/bot-browser-previous.json, so --undo restores exactly that. A bot
picks the change up when its gateway restarts.

    python3 scripts/connect-bot-browser.py --list                 # what each bot uses now
    python3 scripts/connect-bot-browser.py agitator devops ...    # connect these
    python3 scripts/connect-bot-browser.py --undo agitator ...    # put these back

Bots that have a browser of their own, signed in to things (a cdp_url already, or the owner's real profile),
are refused unless named with --force, since connecting them leaves those sign-ins behind.
"""

import argparse
import json
import pathlib
import subprocess
import sys

BOT_BROWSER = "http://127.0.0.1:9230"
PROFILES = pathlib.Path.home() / ".hermes" / "profiles"
PREVIOUS = pathlib.Path.home() / ".hermes" / "app-bridge" / "bot-browser-previous.json"


def hermes(profile: str, *args: str) -> str:
    done = subprocess.run(["hermes", "-p", profile, "config", *args], capture_output=True, text=True, timeout=60)
    # Hermes prints a line about secrets it loaded before the answer.
    return done.stdout.strip().splitlines()[-1].strip() if done.returncode == 0 and done.stdout.strip() else ""


def current(profile: str) -> dict:
    return {"cdp_url": hermes(profile, "get", "browser.cdp_url"),
            "use_real_profile": hermes(profile, "get", "browser.use_real_profile") == "true"}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("profiles", nargs="*")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--undo", action="store_true")
    parser.add_argument("--force", action="store_true", help="connect a bot that has its own browser")
    args = parser.parse_args()
    known = sorted(p.name for p in PROFILES.iterdir() if (p / "config.yaml").exists())
    if args.list or not args.profiles:
        for profile in known:
            now = current(profile)
            where = ("bot browser" if now["cdp_url"] == BOT_BROWSER else f"its own browser at {now['cdp_url']}"
                     if now["cdp_url"] else "your real Chrome profile" if now["use_real_profile"] else "a browser Hermes starts")
            print(f"{profile:22} {where}")
        return 0
    unknown = [p for p in args.profiles if p not in known]
    if unknown:
        sys.exit(f"No such bot: {', '.join(unknown)}")
    previous = json.loads(PREVIOUS.read_text()) if PREVIOUS.exists() else {}
    for profile in args.profiles:
        if args.undo:
            if profile not in previous:
                print(f"{profile}: nothing to undo")
                continue
            before = previous.pop(profile)["cdp_url"]
            hermes(profile, "set", "browser.cdp_url", before) if before else hermes(profile, "unset", "browser.cdp_url")
            print(f"{profile}: back to {before or 'a browser Hermes starts'}")
            continue
        now = current(profile)
        if now["cdp_url"] == BOT_BROWSER:
            print(f"{profile}: already on the bot browser")
            continue
        if (now["cdp_url"] or now["use_real_profile"]) and not args.force:
            print(f"{profile}: has its own browser ({now['cdp_url'] or 'real profile'}); left alone, use --force")
            continue
        previous[profile] = now
        hermes(profile, "set", "browser.cdp_url", BOT_BROWSER)
        print(f"{profile}: on the bot browser")
    PREVIOUS.parent.mkdir(parents=True, exist_ok=True)
    PREVIOUS.write_text(json.dumps(previous, indent=2))
    print("Restart each bot's gateway for it to take effect (draining: hermes -p <bot> gateway restart </dev/null).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
