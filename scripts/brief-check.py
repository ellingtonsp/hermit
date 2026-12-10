"""Test harness for the morning brief, from routine output to the notification and its Call button.

    brief-check.py                       offline: a sample brief through this tree's plugin and bridge
    brief-check.py --from chief-of-staff offline, with that bot's latest real brief
    brief-check.py --sim [udid]          also shows the notification on a simulator running Hermit
    brief-check.py --live chief-of-staff runs the real routine: posts in its chat and notifies you

Offline runs the plugin's hooks on the turn Hermes makes from a routine's output, then the bridge's
notification with sending stubbed out, and checks what would reach the phone: the brief itself, not a
comment on it, with the hermit.brief category that offers Call. Nothing is sent and no state is written.

Live runs the routine named "Morning brief" on that bot, waits for its output, and checks that the chat's
reply is the brief word for word and that the bridge sent a notification. Run it with Hermes's Python:
~/.hermes/hermes-agent/venv/bin/python3 scripts/brief-check.py
"""
import argparse
import importlib.util
import json
import os
import pathlib
import re
import sqlite3
import subprocess
import sys
import tempfile
import time
import urllib.request
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
HERMES = pathlib.Path.home() / ".hermes"
BRIEF = "Morning brief"
# What Hermes hands the bot when a routine delivers to its chat.
WRAPPER = ('[Cronjob "{name}" output — scheduled job, not the user. Review it, act on anything that needs action, '
           'and summarize for the chat.]\n\n{output}')
SAMPLE = ("Nothing on the calendar until the 2 PM call with Dana. One thing waits on you: the unsent reply to "
          "Sam about the lease. Overnight, your build finished and the backup ran. Nothing in the watch guide "
          "came up.")
OUT = ROOT / "build" / "tests" / "brief-push.json"


def local_setting(name):
    """A setting from the environment, or from local.env at the top of the repo (kept out of git)."""
    if value := os.getenv(name):
        return value
    path = pathlib.Path(__file__).resolve().parent.parent / "local.env"
    for line in path.read_text().splitlines() if path.exists() else []:
        key, _, value = line.partition("=")
        if key.strip() == name:
            return value.strip().strip('"')
    return None


def load_plugin():
    spec = importlib.util.spec_from_file_location("hermes_cards", ROOT / "plugin/hermes-cards/__init__.py")
    cards = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(cards)
    return cards


def load_bridge():
    sys.path.insert(0, str(ROOT / "bridge"))
    import hermes_app_bridge
    return hermes_app_bridge


def home(profile: str) -> pathlib.Path:
    return HERMES if profile == "default" else HERMES / "profiles" / profile


def job_id(profile: str) -> str | None:
    jobs = json.loads((home(profile) / "cron/jobs.json").read_text())
    jobs = jobs.get("jobs", jobs) if isinstance(jobs, dict) else jobs
    return next((job["id"] for job in jobs if job.get("name") == BRIEF), None)


def response(path: pathlib.Path) -> str:
    """The routine's answer, from Hermes's saved run."""
    return path.read_text().split("## Response", 1)[-1].strip()


def latest_output(profile: str) -> pathlib.Path | None:
    found = job_id(profile)
    runs = sorted((home(profile) / "cron/output" / found).glob("*.md")) if found else []
    return runs[-1] if runs else None


def offline(output: str, profile: str) -> dict:
    """The plugin's two hooks on the routine's turn, then the bridge's push with sending replaced."""
    cards, bridge = load_plugin(), load_bridge()
    turn = WRAPPER.format(name=BRIEF, output=output)
    verdict = cards.on_pre_llm_call(user_message=turn, session_id="brief-check")
    problems = []
    if not (isinstance(verdict, dict) and verdict.get("action") == "block"):
        problems.append("the plugin let the bot review the brief instead of posting it")
        reply = "(the bot's review)"
    else:
        reply = verdict["message"]
    events = []
    with mock.patch.object(cards, "_emit", lambda **event: events.append(event)):
        cards.on_post_llm_call(session_id="brief-check", user_message=turn, assistant_response=reply)
    event = events[0] if events else {}
    if event.get("routine") != BRIEF:
        problems.append(f"the turn wasn't tagged as the brief (routine: {event.get('routine')!r})")

    sent = []
    def fake_curl(command, **_kwargs):
        sent.append(json.loads(command[command.index("-d") + 1]))
        return subprocess.CompletedProcess(command, 0, "\n200", "")
    with tempfile.TemporaryDirectory() as scratch:
        config = pathlib.Path(scratch) / "apns.json"
        config.write_text(json.dumps({"topic": "com.ellington.hermit"}))
        with mock.patch.object(bridge.time, "sleep", lambda seconds: None), \
             mock.patch.object(bridge, "homes", lambda: {profile: home(profile)}), \
             mock.patch.object(bridge, "session_counts", lambda *args: (0, [])), \
             mock.patch.object(bridge, "closed_cards", lambda *args: set()), \
             mock.patch.object(bridge, "use_relay", lambda: False), \
             mock.patch.object(bridge, "APNS_CONFIG", config), \
             mock.patch.object(bridge, "apns_token", lambda config: "token"), \
             mock.patch.object(bridge, "badge_count", lambda: 1), \
             mock.patch.object(bridge, "small_avatar", lambda home: None), \
             mock.patch.object(bridge, "load_devices", lambda: [{"token": "brief-check", "topic": "com.ellington.hermit"}]), \
             mock.patch.object(bridge, "settle_devices", lambda *args: None), \
             mock.patch.object(bridge.subprocess, "run", fake_curl):
            bridge.reply_push(profile, "brief-check", event.get("reply", ""), event.get("routine"))
    if not sent:
        problems.append("the bridge sent nothing")
        return {"problems": problems}
    payload = sent[0]
    alert = payload["aps"]["alert"]
    if payload["aps"].get("category") != "hermit.brief":
        problems.append(f"category is {payload['aps'].get('category')!r}, so there's no Call button")
    if bridge.plain_text(output)[:60] not in alert["body"]:
        problems.append("the notification doesn't carry the brief")
    return {"problems": problems, "payload": payload}


def show(payload: dict) -> None:
    alert, aps = payload["aps"]["alert"], payload["aps"]
    print(f"  {alert['title']} · {alert.get('subtitle', '')}   [{aps.get('category')}]")
    for line in re.findall(r".{1,96}(?:\s|$)", alert["body"])[:8]:
        print("  " + line.rstrip())


def simulator(payload: dict, udid: str) -> None:
    """The real notification on a simulator, so its look and its Call action can be checked by hand."""
    slim = {key: value for key, value in payload.items() if key != "avatar"}
    slim["Simulator Target Bundle"] = "com.ellington.hermit"
    path = OUT.with_name("brief-sim.json")
    path.write_text(json.dumps(slim))
    subprocess.run(["xcrun", "simctl", "push", udid, "com.ellington.hermit", str(path)], check=True)
    print(f"Sent to simulator {udid}. Long-press it for Call.")


def api_key(profile: str) -> str:
    for line in (home(profile) / ".env").read_text().splitlines():
        if line.startswith("API_SERVER_KEY="):
            return line.split("=", 1)[1].strip()
    raise SystemExit(f"No API key for {profile}.")


def live(profile: str) -> list[str]:
    # The bridge installs the plugin as "hermit"; older setups copied it in as "hermes-cards".
    folders = [home(profile) / "plugins/hermit", home(profile) / "plugins/hermes-cards", HERMES / "plugins/hermes-cards"]
    manifest = next((folder / "plugin.yaml" for folder in folders if (folder / "plugin.yaml").exists()), None)
    version = re.search(r'version:\s*"([^"]+)"', manifest.read_text()).group(1) if manifest else "0"
    if tuple(map(int, version.split("."))) < (0, 48, 0):
        return [f"{profile} runs plugin {version}, which posts the bot's review instead of the brief. "
                "Install the bridge update first."]
    print(f"{profile} runs plugin {version}.")
    found = job_id(profile)
    if not found:
        return [f"{profile} has no routine named {BRIEF}. Turn it on in Settings → Morning brief."]
    log = HERMES / "logs/app-bridge.log"
    mark = log.stat().st_size
    before = latest_output(profile)
    start = time.time()
    base = local_setting("HERMES_BASE")
    if not base:
        return ["Set HERMES_BASE in local.env to your Hermes address, such as https://my-mac.example.ts.net:8444."]
    request = urllib.request.Request(f"{base}/p/{profile}/api/jobs/{found}/run", method="POST",
                                     headers={"Authorization": f"Bearer {api_key(profile)}"})
    urllib.request.urlopen(request, timeout=30).read()
    print("Running. A brief usually takes a minute or two.")
    while (run := latest_output(profile)) == before:
        if time.time() - start > 600:
            return ["no output after ten minutes"]
        time.sleep(5)
    output = response(run)
    problems = []
    if output.strip() == "[SILENT]":
        return ["the routine answered [SILENT], so nothing was delivered"]
    reply, pushes = None, []
    while time.time() - start < 900:
        with sqlite3.connect(f"file:{home(profile) / 'state.db'}?mode=ro", uri=True) as db:
            rows = db.execute("select content from messages where role = 'assistant' and timestamp > ? "
                              "and session_id not like 'local-%' and content != '' order by timestamp",
                              (start,)).fetchall()
        reply = next((content for (content,) in rows if content.strip() == output), rows[-1][0] if rows else None)
        with log.open() as lines:
            lines.seek(mark)
            pushes = [line.strip() for line in lines if f"push {profile}:" in line]
        if reply is not None and pushes:
            break
        time.sleep(5)
    if reply is None:
        problems.append("nothing reached the chat")
    elif reply.strip() != output:
        problems.append("the chat got a reply about the brief, not the brief:\n  " + reply.strip()[:300])
    if not pushes:
        problems.append("the bridge sent no notification")
    else:
        print("Bridge: " + "; ".join(pushes))
    print(f"Brief ({len(output.split())} words): {output[:200]}…")
    return problems


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--from", dest="source", metavar="PROFILE", help="use that bot's latest real brief")
    parser.add_argument("--sim", nargs="?", const="booted", metavar="UDID", help="show it on a simulator")
    parser.add_argument("--live", metavar="PROFILE", help="run the real routine (notifies you)")
    args = parser.parse_args()
    if args.live:
        problems = live(args.live)
    else:
        output, profile = SAMPLE, "chief-of-staff"
        if args.source:
            profile = args.source
            if not (run := latest_output(profile)):
                raise SystemExit(f"{profile} has no saved {BRIEF} run.")
            output = response(run)
            print(f"Using {run.name}.")
        result = offline(output, profile)
        problems = result["problems"]
        if payload := result.get("payload"):
            OUT.parent.mkdir(parents=True, exist_ok=True)
            OUT.write_text(json.dumps(payload))
            show(payload)
            if args.sim:
                simulator(payload, args.sim)
    for problem in problems:
        print("FAIL: " + problem)
    print("OK" if not problems else "")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
