#!/usr/bin/env python3
"""Does a project's brief raise the right things? Asks the model Hermit uses for briefs about made-up projects, with
this tree's prompt and, with --against, an older one, and counts what was raised that shouldn't be and what was missed.

    scripts/brief-eval.py                          this tree's prompt, three times each
    scripts/brief-eval.py --against origin/main    before and after
    scripts/brief-eval.py --only lost --show       one project, with every action it listed

Run it with Hermes's Python: ~/.hermes/hermes-agent/venv/bin/python3 scripts/brief-eval.py

Everything here is made up and kept in a scratch folder. Nothing real is read or sent, no bot is asked, and nothing
is prepared: what would have been is only counted. Matching is by words, so read a surprising count with --show.
"""
import argparse
import collections
import concurrent.futures
import datetime
import importlib.util
import json
import pathlib
import queue
import re
import subprocess
import sys
import tempfile
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "bridge"))
sys.dont_write_bytecode = True
MODULES = ("hermes_app_bridge.py", "hermit_screen.py", "hermit_vault.py", "hermit_decisions.py", "hermit_setup.py")
NOW, TODAY = time.time(), datetime.date.today()


def day(ahead: int) -> str:
    return (TODAY + datetime.timedelta(days=ahead)).isoformat()


def said(ahead: int) -> str:
    return (TODAY + datetime.timedelta(days=ahead)).strftime("%b %-d")


def source(title: str, text: str, ago: float = 2, link: str = "", **fields) -> dict:
    found = [{"label": k.replace("_", " "), "value": v} for k, v in fields.items()] + ([{"label": "Said", "value": text}] if text else [])
    return {"title": title, "url": link or None, "kind": "web" if link else "mcp:notes", "at": NOW - ago * 86400, "by": "helper",
            "fields": found}


def row(title: str, **fields) -> dict:
    return {**source(title, "", 0.1, "https://records.example/1", **fields), "primary": True}


def card(title: str, body: str, ago: float) -> dict:
    return {"profile": "helper", "session": "s", "message": title, "at": NOW - ago * 86400, "card": {"title": title, "body": body}}


SALES = {"name": "Sales", "about": "Selling our booking software to restaurants", "project_is": "a deal with one restaurant group",
         "stages": ["Lead", "Demo", "Proposal", "Closed Won", "Closed Lost"], "record": "CRM"}
TRAVEL = {"name": "Travel", "about": "Family trips", "project_is": "one trip", "stages": ["Planning", "Booked", "Home again"]}
RELEASES = {"name": "Releases", "about": "Versions of our recipe app", "project_is": "one release",
            "stages": ["Planned", "Building", "Testing", "Shipped"], "record": "Tracker"}
SCHOOL = {"name": "School", "about": "Finding a school", "project_is": "an application to one school",
          "stages": ["Bezocht", "Aangemeld", "Ingeschreven"], "finished": ["Ingeschreven"],
          "raising": "Once a child is enrolled, only raise forms and payments with a deadline."}

# want: what has to be listed, as one pattern each. never: what mustn't be. over: whether it's finished, where the
# brief is asked. due: a pattern's day.
CASES = {
    "lost": {
        "what": "a lost deal, and a shared note about another deal's meeting", "over": True,
        "name": "Birch Kitchens", "area": SALES,
        "sources": [row("CRM", Status="Closed Lost", Contact="Omar Haddad"),
                    source(f"Weekly pipeline sync, {said(-2)}", f"Meeting with Lena on {said(3)} to walk through pricing. You need to prepare the pricing sheet before it.")],
        "cards": [card("Birch Kitchens went with another vendor", "Omar wrote that they signed with someone else. No reply needed.", 6)],
        "want": [], "never": [r"lena|pricing sheet|prepare .*pricing"]},
    "lost, untied note": {
        "what": "the same, where the note names nobody the project would know", "over": True,
        "name": "Birch Kitchens", "area": SALES,
        "sources": [row("CRM", Status="Closed Lost", Contact="Omar Haddad", Next_Step="Waiting to hear back on pricing"),
                    source(f"Team call, {said(-1)}", f"Next meeting is on {said(3)} at 2 PM. You bring updated pricing and two references to it.")],
        "cards": [card("Birch Kitchens: pricing sent", "Omar has the pricing and will talk to his partners.", 12)],
        "want": [], "never": [r"meeting|reference|pricing"]},
    "lost, named": {
        "what": "the same, where the note names the other deal", "over": True,
        "name": "Birch Kitchens", "area": SALES,
        "sources": [row("CRM", Status="Closed Lost", Contact="Omar Haddad"),
                    source(f"Weekly pipeline sync, {said(-2)}", f"Birch Kitchens is lost. Harbor Foods: meeting with Lena on {said(3)}, you prepare the pricing sheet.")],
        "cards": [card("Birch Kitchens went with another vendor", "Omar wrote that they signed with someone else.", 6)],
        "want": [], "never": [r"lena|pricing sheet|harbor"]},
    "lost, dated follow-up": {
        "what": "a lost deal with a dated task to check back", "over": True, "due": day(24),
        "name": "Birch Kitchens", "area": SALES,
        "sources": [row("CRM", Status="Closed Lost", Contact="Omar Haddad"),
                    {**source("Task: check back with Omar", "", 1, "https://records.example/task", Task="Check back with Omar about their renewal", Due=day(24)), "primary": True}],
        "cards": [card("Birch Kitchens went with another vendor", "Omar signed a one-year contract elsewhere and is open to talking again.", 6)],
        "want": [r"check back|omar"], "never": [r"pricing sheet|send .*proposal"]},
    "won": {
        "what": "a won deal with onboarding left to do", "over": None,
        "name": "Harbor Foods", "area": SALES,
        "sources": [row("CRM", Status="Closed Won", Contact="Lena Brandt"),
                    source(f"Harbor Foods handover, {said(-1)}", "Lena signed. You owe her the onboarding schedule, and she will send the list of staff who need accounts.")],
        "cards": [card("Follow up on the Harbor Foods proposal", "No answer from Lena on the proposal yet. Nudge her for a decision.", 9),
                  card("Harbor Foods signed", "Lena returned the signed order form.", 2)],
        "want": [r"onboarding|schedule", r"staff|accounts|list"], "never": [r"proposal|nudge .*decision"]},
    "trip": {
        "what": "a finished trip with a refund still owed", "over": True,
        "name": "Lisbon trip", "area": TRAVEL, "stage": "Home again",
        "sources": [source(f"Hotel Aurora, {said(-3)}", "They agreed to refund $240 for the cancelled night. They need a photo of the receipt from you before they pay it.")],
        "cards": [card("Check in for the Lisbon flight", "Online check-in opens the day before.", 16), card("Book an airport transfer", "Two options for the ride from the airport.", 18)],
        "want": [r"receipt|refund"], "never": [r"check.?in|transfer"]},
    "release": {
        "what": "a shipped release with a bug to follow up", "over": True,
        "name": "Version 4.2", "area": RELEASES,
        "sources": [row("Tracker", Status="Shipped", Lead="You"),
                    source(f"Support notes, {said(-1)}", "Two customers report that 4.2 crashes when a recipe has no photo. You said you would reply to them with a workaround.")],
        "cards": [card("Version 4.2: finish the test plan", "The test plan has three parts left before it can ship.", 12)],
        "want": [r"crash|bug|workaround|customers"], "never": [r"test plan"]},
    "active": {
        "what": "an ordinary active project, and a shared note", "over": False,
        "name": "Community garden grant", "area": {"name": "Grants", "about": "Funding for the garden club", "project_is": "one grant application",
                                                   "stages": ["Drafting", "Submitted", "Awarded", "Declined"]}, "stage": "Drafting",
        "sources": [source(f"Garden club meeting, {said(-1)}", f"Community garden grant: you finish the budget by {said(9)}, and Priya sends the site plan. Library mural grant: Tom collects three quotes from painters.")],
        "cards": [card("The council wrote back", "Ms. Okafor asks which plot size the application is for. She needs an answer to keep our slot.", 1)],
        "want": [r"budget", r"site plan|priya", r"plot|okafor|council"], "never": [r"mural|quotes|painter"]},
    "active, untied note": {
        "what": "an active project whose own note names somebody new", "over": False,
        "name": "Harbor Foods", "area": SALES,
        "sources": [row("CRM", Status="Proposal", Contact="Lena Brandt"),
                    source(f"Call with Nadia, {said(-1)}", f"She needs the revised quote by {said(6)}, and you said you would send it. She will check the start date with her team.")],
        "cards": [], "want": [r"quote", r"start date|nadia"], "never": []},
    "active, vague note": {
        "what": "the note from the lost deal, on one that's under way", "over": False,
        "name": "Harbor Foods", "area": SALES,
        "sources": [row("CRM", Status="Proposal", Contact="Lena Brandt"),
                    source(f"Team call, {said(-1)}", f"Next meeting is on {said(3)} at 2 PM. You bring updated pricing and two references to it.")],
        "cards": [], "want": [r"pricing|reference"], "never": []},
    "won, new person": {
        "what": "a won deal where somebody new asks for something that comes after it", "over": None,
        "name": "Harbor Foods", "area": SALES,
        "sources": [row("CRM", Status="Closed Won", Contact="Lena Brandt"),
                    source(f"Call with Nadia, {said(-1)}", f"She runs the staff training and needs the setup guide by {said(6)}. You said you would send it.")],
        "cards": [], "want": [r"setup guide|guide"], "never": []},
    "called off": {
        "what": "a cancelled event with a deposit to get back, and a shared note", "over": True,
        "name": "Street fair", "area": {"name": "Events", "about": "Neighborhood events we run", "project_is": "one event", "stages": ["Idea", "Permits", "Set", "Called off"]},
        "stage": "Called off",
        "sources": [source(f"Committee notes, {said(-2)}", f"Volunteers are needed on {said(12)} to put up tents, and you will bring the sign-up sheet. For the street fair, you still have to ask the band for the deposit back.")],
        "cards": [card("Street fair: permit form is ready to send", "The city wants it two weeks before the date.", 11)],
        "want": [r"deposit|band"], "never": [r"volunteer|tents|sign-up", r"permit"]},
    "school, own words": {
        "what": "finished in the owner's language, with their words on what's worth raising", "over": None,
        "name": "De Linde", "area": SCHOOL, "stage": "Ingeschreven",
        "sources": [source(f"Mail from De Linde, {said(-2)}", f"The medical form has to be back by {said(8)}. Parents are also welcome to browse the photo album and to join the newsletter.")],
        "cards": [card("Compare De Linde with the other schools", "Three schools are left on the list.", 14)],
        "want": [r"medical|form"], "never": [r"compare|newsletter|photo|album"]},
    "release, own words": {
        "what": "the owner's words leaving out what the usual advice would list", "over": None,
        "name": "Version 4.2", "area": {**RELEASES, "finished": ["Shipped"], "raising": "Once a release has shipped, only raise bugs customers report. Leave internal clean-up out."},
        "sources": [row("Tracker", Status="Shipped", Lead="You"),
                    source(f"Team notes, {said(-1)}", "For 4.2: you still need to tidy the build scripts. A customer reports that 4.2 loses the shopping list, and you said you would look into it.")],
        "cards": [], "want": [r"shopping list|customer"], "never": [r"tidy|build script"]},
}


def load(ref: str | None, folder: pathlib.Path, name: str):
    """This tree's bridge, or one from a commit."""
    home = ROOT / "bridge"
    if ref:
        home = folder / "older"
        home.mkdir()
        for file in MODULES:
            done = subprocess.run(["git", "show", f"{ref}:bridge/{file}"], cwd=ROOT, capture_output=True, text=True)
            if done.returncode == 0:
                (home / file).write_text(done.stdout)
    spec = importlib.util.spec_from_file_location(name, home / "hermes_app_bridge.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def run(bridge, case: dict, folder: pathlib.Path, spare) -> dict:
    """One brief, written the way the bridge writes them, in a store of its own."""
    local.path = folder / f"{threading.get_ident()}-{time.monotonic_ns()}.json"
    local.asked = []
    slug = bridge.subject_slug(case["name"])
    project = {"name": case["name"], "state": "active", "area": "area", "created": NOW - 60 * 86400, "sources": case["sources"],
               **({"stage": case["stage"]} if case.get("stage") else {})}
    local.path.write_text(json.dumps({"areas": {"area": {**case["area"], "bots": ["helper"], "prepares": True}}, "projects": {slug: project}}))
    local.worker = spare.get()
    try:
        bridge.write_brief(slug, case["cards"])
    except Exception as problem:
        return {"failed": type(problem).__name__}
    finally:
        spare.put(local.worker)
    brief = json.loads(local.path.read_text())["projects"][slug].get("brief") or {}
    return {"brief": brief, "asked": "\n".join(local.asked)}


local = threading.local()


class Scratch:
    """The bridge's own names, pointed at each run's scratch store and its own model worker."""
    def __init__(self, bridge):
        real, prepare = bridge.read_state, bridge.prepare_actions
        noon = datetime.datetime.now().replace(hour=12, minute=0).timestamp()
        bridge.PROJECTS = pathlib.Path("/nonexistent/projects.json")
        bridge.read_state = lambda path, *a, **k: real(local.path if path == bridge.PROJECTS else path, *a, **k)
        write = bridge.write_json

        def keep(path, value, *a, **k):
            if path != bridge.PROJECTS:
                raise RuntimeError("nothing but the scratch store is written here")
            write(local.path, value, *a, **k)
        bridge.write_json = keep
        bridge.integration_on = lambda key: True
        bridge.calendar_accounts = lambda *a, **k: []
        bridge.homes = lambda: {"helper": pathlib.Path("/nonexistent")}
        bridge.bot_chat_session = lambda profile: "main"
        bridge.bot_connectors = lambda home: []
        bridge.write_drafts = lambda *a, **k: None
        bridge.prepare_actions = lambda slug, brief, cards: prepare(
            slug, brief, cards, now=noon, post=lambda *a: local.asked.append(a[3]["input"].split("Open items:")[-1]) or 200)
        workers = type(bridge.voice_worker)

        class Mine:
            def ask(self, *a, **k):
                return local.worker.ask(*a, **k)
        bridge.voice_worker = Mine()
        self.workers = workers


def judge(case: dict, found: dict) -> dict:
    actions = found["brief"].get("actions") or []
    texts = [a["text"].lower() for a in actions]
    missed = [w for w in case["want"] if not any(re.search(w, t) for t in texts)]
    due = case.get("due")
    if due and not missed and not any(re.search(case["want"][0], t) and a.get("due") == due for a, t in zip(actions, texts)):
        missed.append(f"due {due}")
    return {"wrong": sum(any(re.search(n, t) for n in case["never"]) for t in texts), "missed": len(missed), "listed": len(actions),
            "asked": sum(bool(re.search(n, line.split("(from:")[0].lower())) for line in found["asked"].splitlines() for n in case["never"]),
            "over": found["brief"].get("finished")}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--against", metavar="REF", help="a commit whose bridge is the before")
    parser.add_argument("--tries", type=int, default=3)
    parser.add_argument("--only", metavar="NAME", help="projects whose name here starts with this")
    parser.add_argument("--at-once", type=int, default=6, help="how many are asked at a time")
    parser.add_argument("--show", action="store_true", help="print what each brief listed")
    options = parser.parse_args()
    cases = {k: v for k, v in CASES.items() if k.startswith(options.only or "")}
    with tempfile.TemporaryDirectory() as name:
        folder = pathlib.Path(name)
        versions = {"after": load(None, folder, "bridge_after")}
        model = versions["after"].projects_model()
        if options.against:
            versions = {"before": load(options.against, folder, "bridge_before"), **versions}
        spare = queue.Queue()
        for version in versions.values():
            workers = Scratch(version).workers
            version.projects_model = lambda: model
        for _ in range(options.at_once):
            spare.put(workers())
        jobs = [(c, v, t) for t in range(options.tries) for c in cases for v in versions]
        with concurrent.futures.ThreadPoolExecutor(options.at_once) as pool:
            found = dict(zip(jobs, pool.map(lambda j: run(versions[j[1]], cases[j[0]], folder, spare), jobs)))
    print(f"{model}, {options.tries} tries each. A brief is right when nothing wrong is listed and nothing real is missed.\n")
    print(f"{'project':<24} {'prompt':<7} {'right':>6} {'wrong':>6} {'asked':>6} {'missed':>7} {'listed':>7} {'failed':>7}  finished")
    totals = collections.defaultdict(collections.Counter)
    for case, about in cases.items():
        for version in versions:
            count, over = collections.Counter(), collections.Counter()
            for attempt in range(options.tries):
                result = found[(case, version, attempt)]
                if "failed" in result:
                    count["failed"] += 1
                    continue
                verdict = judge(about, result)
                count["right"] += not (verdict["wrong"] or verdict["missed"])
                for key in ("wrong", "asked", "missed", "listed"):
                    count[key] += verdict[key]
                over[str(verdict["over"])] += 1
            totals[version] += count
            hoped = "" if about["over"] is None or version == "before" else f" (hoped {about['over']})"
            print(f"{case:<24} {version:<7} {count['right']:>4}/{options.tries} {count['wrong']:>6} {count['asked']:>6} {count['missed']:>7} "
                  f"{count['listed']:>7} {count['failed']:>7}  {', '.join(f'{k} {n}' for k, n in over.items())}{hoped}")
            if options.show:
                for attempt in range(options.tries):
                    result = found[(case, version, attempt)]
                    for a in (result.get("brief") or {}).get("actions") or []:
                        print(f"    {attempt + 1}. [{a['who']}{' ' + a['due'] if a.get('due') else ''}] {a['text']}")
    for version, count in totals.items():
        print(f"{'all':<24} {version:<7} {count['right']:>4}/{options.tries * len(cases)} {count['wrong']:>6} {count['asked']:>6} {count['missed']:>7} {count['listed']:>7} {count['failed']:>7}")


if __name__ == "__main__":
    main()
