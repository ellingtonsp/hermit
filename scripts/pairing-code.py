#!/usr/bin/env python3
"""Prints a pairing code for every Hermes profile that has an API_SERVER_KEY.

The output contains secrets. Paste it into the app, then clear your clipboard.
Usage: scripts/pairing-code.py https://your-mac.ts.net:8444
"""
import base64
import json
import pathlib
import sys


def key_in(env_file):
    if env_file.exists():
        for line in env_file.read_text().splitlines():
            if line.startswith("API_SERVER_KEY="):
                return line.split("=", 1)[1].strip().strip("'\"")
    return None


home = pathlib.Path.home() / ".hermes"
bots = []
if (key := key_in(home / ".env")):
    bots.append({"profile": "default", "key": key})
for profile in sorted((home / "profiles").iterdir()):
    if (key := key_in(profile / ".env")):
        bots.append({"profile": profile.name, "key": key})
print(base64.b64encode(json.dumps({"url": sys.argv[1], "bots": bots}).encode()).decode())
