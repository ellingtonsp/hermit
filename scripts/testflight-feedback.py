#!/usr/bin/env python3
"""Copies what testers sent through TestFlight itself (Share Beta Feedback, and crashes they chose to share) into the
same list the app's own Send Feedback goes to. Each is copied once.

    scripts/testflight-feedback.py             copy anything new
    scripts/testflight-feedback.py --look      say what's there and copy nothing
    scripts/testflight-feedback.py --install   run it every six hours from now on (--remove stops that)

Maintainers only: it reads ~/.appstoreconnect/hermit.env, as the release scripts do. Run it with Hermes's Python.
"""
import base64
import hashlib
import json
import os
import pathlib
import plistlib
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

BUNDLE = "com.ellington.hermit"
RELAY = os.getenv("HERMIT_FEEDBACK_URL", "https://hermit-relay.vercel.app/api/feedback")
SEEN = pathlib.Path.home() / "Library/Application Support/Hermit Symbols/testflight-seen.json"
LABEL = "com.ellington.hermit.testflight-feedback"
AGENT = pathlib.Path.home() / f"Library/LaunchAgents/{LABEL}.plist"
PAUSE = 16  # the relay takes four a minute
MAX_BYTES = 2_900_000


def settings() -> dict:
    found = {}
    for line in (pathlib.Path.home() / ".appstoreconnect/hermit.env").read_text().splitlines():
        name, sign, value = line.strip().removeprefix("export ").partition("=")
        if sign and not name.startswith("#"):
            found[name] = os.path.expandvars(os.path.expanduser(value.strip("\"'")))
    return found


def apple(path: str) -> dict:
    import jwt
    keys, now = settings(), int(time.time())
    token = jwt.encode({"iss": keys["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                       pathlib.Path(keys["ASC_KEY_PATH"]).read_text(), algorithm="ES256", headers={"kid": keys["ASC_KEY_ID"]})
    request = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, headers={"Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def report(item: dict, build: str, files: list[tuple[str, bytes]]) -> dict:
    """One submission as the relay takes it. The id comes from Apple's, so copying it again changes nothing."""
    told = item["attributes"]
    crash = item["type"] == "betaFeedbackCrashSubmissions"
    text = (told.get("comment") or "").strip()
    room, kept = MAX_BYTES, []
    for name, data in files[:7]:
        if len(data) <= room:
            room -= len(data)
            kept.append({"name": name, "data": base64.b64encode(data).decode()})
    sent = {"id": str(uuid.UUID(bytes=hashlib.sha256(item["id"].encode()).digest()[:16], version=4)),
            "kind": "crash" if crash else "problem", "text": (text or ("" if crash else "A screenshot, with no words."))[:8000],
            "build": build, "device": told.get("deviceModel") or "",
            "system": " ".join(filter(None, (told.get("appPlatform"), told.get("osVersion")))),
            "source": "TestFlight feedback", "files": kept}
    if told.get("email"):
        sent["reply"] = told["email"]
    return sent


def files_of(item: dict) -> list[tuple[str, bytes]]:
    if item["type"] == "betaFeedbackCrashSubmissions":
        log = apple(f"/v1/betaFeedbackCrashSubmissions/{item['id']}/crashLog")["data"]["attributes"].get("logText") or ""
        return [("crash.txt", log.encode())] if log else []
    found = []
    for number, shot in enumerate((item["attributes"].get("screenshots") or [])[:5], 1):
        with urllib.request.urlopen(shot["url"], timeout=60) as response:
            data = response.read(MAX_BYTES + 1)
        found.append((f"screenshot-{number}.{'png' if data[:4] == bytes([0x89]) + b'PNG' else 'jpg'}", data))
    return found


def deliver(sent: dict) -> None:
    request = urllib.request.Request(RELAY, data=json.dumps(sent).encode(), headers={"Content-Type": "application/json"})
    urllib.request.urlopen(request, timeout=90).close()


def main(look: bool) -> int:
    app = apple(f"/v1/apps?filter[bundleId]={BUNDLE}")["data"][0]["id"]
    seen = set(json.loads(SEEN.read_text())) if SEEN.exists() else set()
    waiting = []
    for kind in ("betaFeedbackCrashSubmissions", "betaFeedbackScreenshotSubmissions"):
        answer = apple(f"/v1/apps/{app}/{kind}?limit=50&sort=-createdDate&include=build")
        builds = {one["id"]: one["attributes"].get("version") or "" for one in answer.get("included") or []}
        for item in answer["data"]:
            linked = ((item.get("relationships") or {}).get("build") or {}).get("data") or {}
            if item["id"] not in seen:
                waiting.append((item, builds.get(linked.get("id"), "")))
    print(f"{len(waiting)} new from TestFlight", flush=True)
    failed = 0
    for number, (item, build) in enumerate([] if look else waiting):
        if number:
            time.sleep(PAUSE)
        try:
            deliver(report(item, build, files_of(item)))
        except (OSError, KeyError, ValueError) as error:  # tried again next time
            failed += 1
            print(f"not copied: {type(error).__name__} {getattr(error, 'code', '')}", flush=True)
            continue
        seen.add(item["id"])
        SEEN.parent.mkdir(parents=True, exist_ok=True)
        SEEN.write_text(json.dumps(sorted(seen)))
    return 1 if failed else 0


def install() -> None:
    log = str(pathlib.Path.home() / "Library/Logs/hermit-testflight-feedback.log")
    AGENT.parent.mkdir(parents=True, exist_ok=True)
    AGENT.write_bytes(plistlib.dumps({
        "Label": LABEL, "ProgramArguments": [sys.executable, str(pathlib.Path(__file__).resolve())],
        "StartInterval": 6 * 3600, "RunAtLoad": True, "StandardOutPath": log, "StandardErrorPath": log}))
    subprocess.run(["launchctl", "bootout", f"gui/{os.getuid()}/{LABEL}"], capture_output=True)
    subprocess.run(["launchctl", "bootstrap", f"gui/{os.getuid()}", str(AGENT)], check=True)
    print(f"It runs every six hours. Log: {log}")


if __name__ == "__main__":
    if "--install" in sys.argv:
        install()
    elif "--remove" in sys.argv:
        subprocess.run(["launchctl", "bootout", f"gui/{os.getuid()}/{LABEL}"], capture_output=True)
        AGENT.unlink(missing_ok=True)
        print("It no longer runs by itself.")
    else:
        sys.exit(main(look="--look" in sys.argv))
