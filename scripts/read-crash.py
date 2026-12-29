#!/usr/bin/env python3
"""Turns a crash file from a report (crash-123.json, as Apple's MetricKit writes it) into functions and lines.

    scripts/read-crash.py crash-123.json

It needs the symbols of the build that crashed, which the release scripts keep in
~/Library/Application Support/Hermit Symbols. Frames in Apple's own code stay as they are.
"""
import json
import os
import pathlib
import re
import subprocess
import sys

SYMBOLS = pathlib.Path(os.getenv("HERMIT_SYMBOLS") or pathlib.Path.home() / "Library/Application Support/Hermit Symbols")
BASE = 0x100000000


def frames(stack: dict) -> list[dict]:
    """The stack from where it stopped outwards. Each frame holds the one that called it."""
    found, level = [], stack.get("callStackRootFrames") or []
    while level and len(found) < 200:
        found.append(level[0])
        level = level[0].get("subFrames") or []
    return found


def symbols(folder: pathlib.Path = SYMBOLS) -> dict[str, tuple[str, str]]:
    known = {}
    for binary in folder.glob("*/*.dSYM/Contents/Resources/DWARF/*"):
        out = subprocess.run(["dwarfdump", "--uuid", str(binary)], capture_output=True, text=True).stdout
        for uuid, arch in re.findall(r"UUID: ([0-9A-F-]+) \((\w+)\)", out):
            known[uuid] = (str(binary), arch)
    return known


def named(frame: dict, known: dict) -> str:
    offset = frame.get("offsetIntoBinaryTextSegment") or 0
    plain = f"{frame.get('binaryName', '?')} + {offset}"
    binary = known.get(str(frame.get("binaryUUID") or "").upper())
    if not binary:
        return plain
    out = subprocess.run(["atos", "-o", binary[0], "-arch", binary[1], "-l", hex(BASE), hex(BASE + offset)],
                         capture_output=True, text=True).stdout.strip()
    return out if out and not out.startswith("0x") else plain


def read(report: dict, known: dict) -> str:
    lines = []
    for kind in ("crashDiagnostics", "hangDiagnostics", "cpuExceptionDiagnostics", "diskWriteExceptionDiagnostics"):
        for one in report.get(kind) or []:
            about = one.get("diagnosticMetaData") or {}
            lines.append(f"{kind.removesuffix('Diagnostics')}: build {about.get('appBuildVersion', '?')}, "
                         f"{about.get('deviceType', '?')}, {about.get('osVersion', '?')}")
            for key in ("exceptionType", "exceptionCode", "signal", "terminationReason", "hangDuration"):
                if about.get(key) not in (None, ""):
                    lines.append(f"  {key}: {about[key]}")
            stacks = (one.get("callStackTree") or {}).get("callStacks") or []
            stack = next((item for item in stacks if item.get("threadAttributed")), stacks[0] if stacks else {})
            lines += [f"  {number:3} {named(frame, known)}" for number, frame in enumerate(frames(stack))]
    return "\n".join(lines) or "Nothing in that file to read."


def test() -> None:
    stack = {"threadAttributed": True, "callStackRootFrames": [
        {"binaryName": "UIKitCore", "offsetIntoBinaryTextSegment": 5, "subFrames": [{"binaryName": "Hermit", "offsetIntoBinaryTextSegment": 9}]}]}
    text = read({"crashDiagnostics": [{"diagnosticMetaData": {"appBuildVersion": "57", "signal": 11},
                                       "callStackTree": {"callStacks": [{"callStackRootFrames": []}, stack]}}]}, {})
    assert "crash: build 57" in text and "signal: 11" in text, text
    assert text.index("UIKitCore + 5") < text.index("Hermit + 9"), text
    assert read({}, {}) == "Nothing in that file to read."
    print("Crash files read as expected.")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        test()
    elif len(sys.argv) == 2:
        print(read(json.loads(pathlib.Path(sys.argv[1]).read_text()), symbols()))
    else:
        sys.exit(__doc__)
