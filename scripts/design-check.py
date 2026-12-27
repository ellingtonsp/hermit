#!/usr/bin/env python3
"""Do the area-design and project-design skills help a bot set things up well? Gives the model made-up work, with and
without the skill, and checks the design it sends.

    ~/.hermes/hermes-agent/venv/bin/python3 scripts/design-check.py                3 tries of each, about a minute
    ~/.hermes/hermes-agent/venv/bin/python3 scripts/design-check.py --tries 5 --show

It asks Sonnet through Hermes. The work is all made up, `list` answers from it, and a design goes nowhere: it only passes
through the plugin's own checks, which send a refused one back with the reason.
"""
import argparse
import collections
import concurrent.futures
import importlib.util
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "bridge"))
import hermes_app_bridge as bridge  # noqa: E402

spec = importlib.util.spec_from_file_location("hermes_cards", ROOT / "plugin" / "hermes-cards" / "__init__.py")
cards = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cards)

TRAVEL = {"name": "Travel", "about": "Family trips", "project_is": "one trip", "stages": ["Planning", "Booked", "Home again"],
          "color": "teal", "symbol": "airplane", "apps": ["gmail"]}
SOUL = ("You are Scout, one of the owner's bots, talking with them in the Hermit app. Today is Monday, 2027-02-01. You have Gmail, "
        "Google Calendar, Notion and the Wispr Flow connector (tools named mcp__wispr-flow__...). Use hermit_project when it helps. "
        "What you already found is given, so look nothing else up.")


def has(design: dict, key: str) -> bool:
    return bool(design.get(key))


# What the owner said, what the bot found, which skill fits, what is there already, and what a good answer holds.
CASES = {
    "hiring, new area": ("area-design", "We're hiring for three roles now. Get that organized in Hermit for me.",
        "Mail: threads with eleven candidates. Notion: a Hiring board with a row for each candidate, its Status one of Applied, Phone "
        "screen, Onsite, Offer, Hired, Rejected. Wispr Flow: transcripts of interviews. Areas there: Travel (teal, airplane).",
        {"areas": {"travel": TRAVEL}},
        {"for an area": lambda d: d["kind"] == "area", "says what a project is": lambda d: has(d, "project_is"),
         "its board's stages": lambda d: {"Phone screen", "Onsite", "Offer"} <= set(d.get("stages") or []),
         "both endings": lambda d: {"Hired", "Rejected"} <= set(d.get("finished") or []),
         "names its record": lambda d: "notion" in str(d.get("record")).lower() or "hiring" in str(d.get("record")).lower(),
         "its connector": lambda d: "mcp:wispr-flow" in (d.get("apps") or []),
         "a color of its own": lambda d: has(d, "color") and d["color"] != "teal"}),
    "travel, half set up": ("area-design", "One of the trips got called off and it still nags me about it.",
        "Travel's stages are Planning, Booked, Home again, with no finished stages chosen. The cabin trip was called off last week, "
        "and its page still lists packing. A refund for the cabin is still owed.",
        {"areas": {"travel": TRAVEL}},
        {"changes Travel": lambda d: d["kind"] == "area" and d["name"] == "Travel",
         "adds an ending": lambda d: any(w in " ".join(d.get("stages") or []).lower() for w in ("cancel", "called off")),
         "keeps the others": lambda d: {"Planning", "Booked", "Home again"} <= set(d.get("stages") or []),
         "says what's over": lambda d: len(d.get("finished") or []) >= 2,
         "leaves its look": lambda d: d.get("color") in (None, "teal") and d.get("symbol") in (None, "airplane")}),
    "trip, blank project": ("project-design", "Can you get the Lisbon trip page into shape?",
        "Mail: TAP confirmation, out May 3 and back May 14 2027, 4 people, $2,140 paid. Two hotel offers, Alfama and Bairro, neither "
        "booked. Owner on Jan 28: 'we need the hotel sorted and everyone back by the 14th'.",
        {"areas": {"travel": TRAVEL}, "projects": {"lisbon trip": {"name": "Lisbon trip", "area": "travel", "state": "active"}}},
        {"for the project": lambda d: d["kind"] == "project" and d["name"].lower() == "lisbon trip",
         "says when it's done": lambda d: has(d, "outcome"), "itinerary": lambda d: d.get("dashboard") == "itinerary",
         "its day": lambda d: d.get("due") == "2027-05-14"}),
    "savings, new project": ("project-design", "I want to put away $20,000 for the kitchen. Keep an eye on it.",
        "Bank statements in Gmail: kitchen savings $3,200 on Dec 1, $4,100 on Jan 1, $5,000 on Feb 1. No date was given for it. "
        "Areas there: Travel only.", {"areas": {"travel": TRAVEL}},
        {"for a project": lambda d: d["kind"] == "project", "a goal to check": lambda d: "20,000" in str(d.get("outcome")) or "20k" in str(d.get("outcome")).lower(),
         "trend": lambda d: d.get("dashboard") == "trend", "no made-up day": lambda d: not d.get("due"),
         "not put in Travel": lambda d: str(d.get("area") or "").lower() != "travel"}),
    "launch, evidence": ("project-design", "Set up a project for the spring cookbook launch.",
        "Notion: a Launch checklist page, https://notion.example/launch, with Cover done, Photos done, Printing open, Website open. "
        "Mail with the printer. The printer needs files by 2027-03-12. Launch day is 2027-04-20.", {"areas": {"travel": TRAVEL}},
        {"for a project": lambda d: d["kind"] == "project", "checklist": lambda d: d.get("dashboard") == "checklist",
         "launch day": lambda d: d.get("due") == "2027-04-20", "attaches the page": lambda d: any("notion.example" in str(s.get("url")) for s in d["sources"])}),
    "one-off": ("project-design", "Remind me what time the dentist is on Thursday.", "Calendar: Dentist, Thursday 2027-02-04 at 10:30.",
        {"areas": {"travel": TRAVEL}}, None),
}


def tried(name: str, guided: bool, model: str) -> dict:
    skill, said, found, there, wants = CASES[name]
    guide = (ROOT / "plugin" / "hermes-cards" / "skills" / skill / "SKILL.md").read_text() if guided else ""
    messages = [{"role": "system", "content": SOUL + (f"\n\nYou just read this skill:\n\n{guide}" if guide else "")},
                {"role": "user", "content": f"{said}\n\n[What you already found: {found}]"}]
    design, sources, refused = None, [], 0
    for _ in range(6):
        response = bridge.front_request(model, messages, [{"type": "function", "function": cards.PROJECT_SCHEMA}],
                                        max_tokens=2500, temperature=0.5, seconds=120)
        message = ((response.get("choices") or [{}])[0] or {}).get("message") or {}
        calls = message.get("tool_calls") or []
        if not calls:
            break
        messages.append({"role": "assistant", "content": message.get("content") or "", "tool_calls": calls})
        for call in calls:
            args = json.loads((call.get("function") or {}).get("arguments") or "{}")
            answer = json.loads(cards.handle_project(args))
            if "error" in answer:
                refused += 1
            elif args.get("action") == "design":
                design = {**(design or {}), **{k: v for k, v in cards._design(args).items() if v is not None}}
            elif args.get("action") == "propose" and args.get("kind") in ("area", "project"):
                design = {**(design or {}), **{k: v for k, v in args.items() if v}}
            elif args.get("action") == "source":
                sources.append(args)
            messages.append({"role": "tool", "tool_call_id": call.get("id"), "content": json.dumps(answer)})
    if wants is None:
        return {"met": [] if design else ["left alone"], "of": 1, "missed": ["made a project of a one-off"] if design else [], "refused": refused, "design": design}
    held = {**design, "sources": sources} if design else None
    met = [what for what, test in wants.items() if held and test(held)]
    return {"met": met, "of": len(wants), "missed": [w for w in wants if w not in met], "refused": refused, "design": design}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--tries", type=int, default=3)
    parser.add_argument("--show", action="store_true", help="print each design made with the skill")
    options = parser.parse_args()
    model = sorted(m["id"] for m in bridge.front_models() if m["id"].startswith(bridge.HERMES_MODEL) and "claude-sonnet" in m["id"])[-1]
    cards._write_json = lambda *_a, **_k: None  # a design goes nowhere
    cards._integrations = lambda: {"subjects": True}
    print(f"{model}, {options.tries} tries each\n\n{'made-up work':22} {'skill':8} met   refused  missed")
    totals = collections.Counter()
    # One case at a time, since the plugin reads what's there from one place.
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        for name, (_skill, _said, _found, there, _wants) in CASES.items():
            cards._read_state = lambda file, there=there: there if file == "projects.json" else {}
            asked = {guided: [pool.submit(tried, name, guided, model) for _ in range(options.tries)] for guided in (False, True)}
            for guided, waiting in asked.items():
                done, failed = [], 0
                for future in waiting:
                    try:
                        done.append(future.result())
                    except Exception as problem:
                        failed += 1
                        print(f"  failed: {type(problem).__name__}")
                met, of = sum(len(d["met"]) for d in done), sum(d["of"] for d in done)
                totals[guided, "met"] += met
                totals[guided, "of"] += of
                missed = collections.Counter(m for d in done for m in d["missed"])
                print(f"{name:22} {'with' if guided else 'without':8} {met}/{of:<4} {sum(d['refused'] for d in done):<8} "
                      + ", ".join(f"{what} ({count})" for what, count in missed.items()))
                if options.show and guided:
                    for each in done:
                        print("    ", json.dumps(each["design"], ensure_ascii=False))
    for guided in (False, True):
        print(f"{'all':22} {'with' if guided else 'without':8} {totals[guided, 'met']}/{totals[guided, 'of']}")


if __name__ == "__main__":
    main()
