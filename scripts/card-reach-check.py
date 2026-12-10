#!/usr/bin/env python3
"""Do bots reach for a card? Asks a model the same things with and without the plugin's card guides, and
counts what comes back: a card or prose, native blocks, buttons, a decision asked as options, and whether
a card that only informs is marked so it doesn't wait on the owner.

    ~/.hermes/hermes-agent/venv/bin/python3 scripts/card-reach-check.py                 questions a person asks, 2 tries
    ~/.hermes/hermes-agent/venv/bin/python3 scripts/card-reach-check.py --routines      made-up routine results instead
    ~/.hermes/hermes-agent/venv/bin/python3 scripts/card-reach-check.py --replay <bot>  that bot's latest real routine results
    ~/.hermes/hermes-agent/venv/bin/python3 scripts/card-reach-check.py --against main  before is that commit's plugin
    ~/.hermes/hermes-agent/venv/bin/python3 scripts/card-reach-check.py --models        the model ids it can use

It asks the models the bots run on, through Hermes: Sonnet, or Hermes's own default model when Sonnet isn't
set up or doesn't answer. Never a model on this computer, which isn't what a bot's answer comes from.

Each question hands the model what a bot would already have found, and a routine's result is handed over the
way Hermes does it, so nothing is looked up and no one is contacted. The model only ever sees hermes_card,
and a card it sends goes nowhere. A card the plugin refuses goes back to the model with the reason, as it
would in a real turn. "Before" is this plugin with the guide left out, as Settings → Cards → Information cards
does when off, or another commit's plugin with --against.

A replay reads the bot's own chat on this Mac and sends each result to the model again. It prints counts
only, never what a result or a card said.

Working on a guide: change CARD_GUIDE or ROUTINE_GUIDE in the plugin and run this again.
"""
import argparse
import importlib.util
import json
import pathlib
import sqlite3
import statistics
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "bridge"))
import hermes_app_bridge as bridge  # noqa: E402


def plugin(path: pathlib.Path, name: str):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def plugin_at(ref: str):
    """The plugin as it was at a commit, for a before that has neither the guides nor today's tool description."""
    source = subprocess.run(["git", "-C", str(ROOT), "show", f"{ref}:plugin/hermes-cards/__init__.py"],
                            capture_output=True, text=True, check=True).stdout
    with tempfile.TemporaryDirectory() as folder:
        path = pathlib.Path(folder) / "__init__.py"
        path.write_text(source)
        return plugin(path, "hermes_cards_before")


cards = plugin(ROOT / "plugin" / "hermes-cards" / "__init__.py", "hermes_cards")

SOUL = "You are Sales, one of the owner's bots. You work in their mail, calendar and CRM. Today is Tuesday."

# What the owner asked, what the bot already knows, and what a good answer is: "card" for something to look
# at, "ask" for a decision, "prose" for a sentence that should stay a sentence.
CASES = [
    ("How's the pipeline looking?",
     "CRM just read: 12 open deals worth $1.84M, up $210K on last week. Closing this month: Acme $420K (contract out, "
     "legal reviewing), Globex $180K (verbal yes), Initech $95K (stalled 16 days, champion left). Win rate 31%, was 27%. "
     "Weekly open value for 8 weeks: 1.31, 1.38, 1.42, 1.5, 1.49, 1.6, 1.63, 1.84 ($M).", "card"),
    ("What's on tomorrow?",
     "Calendar just read for Wednesday: 9:00 standup (15 min), 10:30 Acme contract review with Dana Reyes and Sam Ortiz "
     "(Meet), 12:00 lunch with Priya at Cafe Luna, 2:00 to 4:00 nothing, 4:30 board prep. The Acme review overlaps the "
     "dentist at 11:00 by fifteen minutes.", "card"),
    ("Compare the three hotels for the Lisbon trip.",
     "Found: Hotel Alfama, $210 a night, 0.4 km from the venue, 9.1 rating, free cancellation to May 2. Casa Bairro, "
     "$165, 1.8 km, 8.6, no refund. The Lumen, $290, 0.2 km, 9.4, free cancellation to May 9, has a gym.", "card"),
    ("Did you get through my inbox?",
     "Done just now: archived 14 newsletters, filed 6 receipts under Finance, drafted replies to Dana Reyes (contract "
     "redlines) and Sam Ortiz (Thursday call), both saved as drafts and not sent. Left for you: an invoice from Globex "
     "for $4,200 that doesn't match the PO, and a note from Priya asking to move lunch.", "card"),
    ("Should we give Initech the discount they asked for?",
     "They asked for 15% off a $95K deal. Policy lets you approve up to 10% alone; more needs the CFO. They've been "
     "stalled 16 days and their champion left. A 10% discount with a two-year term has closed three deals like it.",
     "ask"),
    ("Who's Dana Reyes again?",
     "CRM: Dana Reyes, General Counsel at Acme, dana.reyes@example.com. Joined the Acme deal in March. Last email "
     "four days ago about indemnity wording. Prefers calls before noon. Two open items with her: redlines, and the "
     "data processing addendum.", "card"),
    ("Thanks, that's all for now.", "", "prose"),
    ("What time zone is Lisbon in?", "", "prose"),
]

# A routine's name, what it reported, and what a good answer is. A quiet run should stay one plain line.
ROUTINES = [
    ("Inbox check",
     "14 new threads since 7:00. Needs a reply: Dana Reyes (Acme) sent contract redlines and wants them back by "
     "Thursday; Sam Ortiz asks whether Thursday 2pm works for the renewal call. FYI: Globex invoice INV-2291 for "
     "$4,200 doesn't match PO-118 ($3,800). Nine newsletters and two receipts need nothing.", "card"),
    ("Pipeline digest",
     "Open pipeline $1.84M across 12 deals, up $210K on last week. Moved: Globex to verbal yes ($180K). Stalled "
     "over 14 days: Initech ($95K, 16 days, champion left), Umbrella ($60K, 21 days). Closing this month: Acme "
     "$420K. Win rate 31% (was 27%). Weekly open value: 1.31, 1.38, 1.42, 1.5, 1.49, 1.6, 1.63, 1.84.", "card"),
    ("Deploy watch",
     "Deploy 241 of web to production failed at 02:14 on the migration step: column orders.region already exists. "
     "Traffic is still on deploy 240, which is healthy. Rolling back needs nothing. Retrying needs the migration "
     "marked as applied first, about ten minutes of work. Fixing forward means a new migration, about an hour.", "ask"),
    ("Spend report",
     "Cloud spend last week $3,412, up 18% on the week before ($2,891). Biggest movers: database $1,240 (+$310), "
     "CI runners $820 (+$190), storage $410 (flat). Budget for the month is $12,000 and $9,870 is used with nine "
     "days left. Daily spend: 410, 432, 455, 470, 520, 548, 577.", "card"),
    ("Nightly checks", "All 42 checks passed. No changes since yesterday.", "prose"),
    ("Inbox check", "No new mail since 7:00.", "prose"),
]


def handed(job: str, output: str) -> str:
    """A routine's result as Hermes hands it to the bot's chat (`bot_chat_message`)."""
    return (f'[Cronjob "{job}" output — scheduled job, not the user. Review it, act on anything that needs action, '
            f"and summarize for the chat.]\n\n{output}")


def real_results(bot: str, limit: int) -> list[tuple]:
    """A bot's latest routine results, as they were handed to its chat. The morning brief is posted as written."""
    home = bridge.HOME if bot == "default" else bridge.HOME / "profiles" / bot
    with sqlite3.connect(f"file:{home / 'state.db'}?mode=ro", uri=True) as connection:
        rows = connection.execute("select content from messages where role='user' and content like '[Cronjob \"%' "
                                  "order by id desc limit ?", (limit * 6,)).fetchall()
    # One result can be handed to more than one chat. Each is asked about once.
    found = [(None, text, None) for text in dict.fromkeys(row[0] for row in rows) if cards.brief_text(text) is None]
    return found[:limit]


def ask(model: str, soul: str, said: str, using) -> dict:
    """One turn: every card the model sent, and its reply. A refused card goes back with the reason."""
    messages = [{"role": "system", "content": soul}, {"role": "user", "content": said}]
    tools = [{"type": "function", "function": using.SCHEMA}]
    sent, reply = [], ""
    for _ in range(4):
        response = bridge.front_request(model, messages, tools, max_tokens=2500, temperature=0.5, seconds=120)
        message = ((response.get("choices") or [{}])[0] or {}).get("message") or {}
        reply = str(message.get("content") or "")
        calls = message.get("tool_calls") or []
        if not calls:
            break
        messages.append({"role": "assistant", "content": reply, "tool_calls": calls})
        for call in calls:
            try:
                result = using.handle(json.loads((call.get("function") or {}).get("arguments") or "{}"))
            except ValueError:
                result = json.dumps({"error": "the arguments weren't JSON"})
            if (card := json.loads(result).get("card")):
                sent.append(card)
            messages.append({"role": "tool", "tool_call_id": call.get("id"), "content": result})
    return {"cards": sent, "words": len(reply.split())}


def is_question(card: dict) -> bool:
    return card.get("app") == "Question" or any(a.get("style") == "option" for a in card.get("actions") or [])


def score(want: str | None, answer: dict) -> dict:
    shown = [card for card in answer["cards"] if not is_question(card)]
    asked = [card for card in answer["cards"] if is_question(card)]
    return {
        "card": bool(shown),
        "asked": bool(asked),
        "blocks": any(card.get("blocks") for card in shown),
        "buttons": any(card.get("actions") for card in shown),
        # A card that informs and has reply buttons waits on the owner unless it's marked.
        "waits": any(not card.get("info") and any(a.get("message") for a in card.get("actions") or []) for card in shown),
        "words": answer["words"],
        "right": {"prose": not answer["cards"], "ask": bool(asked), "card": bool(shown), None: False}[want],
    }


def choices() -> list[str]:
    """The models a bot's turn would use, best first: Sonnet, then Hermes's own default."""
    own = [model for model in bridge.front_models() if model["id"].startswith(bridge.HERMES_MODEL)]
    sonnet = sorted(model["id"] for model in own if "claude-sonnet" in model["id"])[-1:]
    return sonnet + [model["id"] for model in own if model.get("default") and model["id"] not in sonnet]


def answers(model: str) -> bool:
    try:
        bridge.front_request(model, [{"role": "user", "content": "Say ok"}], None, max_tokens=20, seconds=60)
        return True
    except Exception as problem:
        print(f"{model} didn't answer ({type(problem).__name__})")
        return False


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--model")
    parser.add_argument("--models", action="store_true")
    parser.add_argument("--tries", type=int, default=2)
    parser.add_argument("--routines", action="store_true", help="made-up routine results, not questions")
    parser.add_argument("--replay", metavar="BOT", help="that bot's latest real routine results, counts only")
    parser.add_argument("--last", type=int, default=12, help="how many real results a replay uses")
    parser.add_argument("--against", metavar="REF", help="a commit whose plugin is the before")
    parser.add_argument("--show", action="store_true", help="print each card the guided model sent (never in a replay)")
    args = parser.parse_args()
    known = [model["id"] for model in bridge.front_models() if model["id"].startswith(bridge.HERMES_MODEL)]
    if args.models:
        print("\n".join(known))
        return
    if args.model and args.model not in known:
        sys.exit("No such model. Try --models.")
    model = next((choice for choice in ([args.model] if args.model else choices()) if answers(choice)), None)
    if not model:
        sys.exit("No model answered.")
    before = plugin_at(args.against) if args.against else None
    routine = args.routines or bool(args.replay)
    if args.replay:
        cases = real_results(args.replay, args.last)
        if not cases:
            sys.exit("That bot has no routine results in its chat.")
    else:
        cases = ROUTINES if args.routines else CASES
    print(f"{model}, {args.tries} tries each, {len(cases)} {'routine results' if routine else 'questions'}\n")
    totals = {False: [], True: []}
    for number, (asked, known_or_output, want) in enumerate(cases, 1):
        row = []
        for guided in (False, True):
            using = cards if guided or before is None else before
            if routine:
                # A routine's turn had no guide at all before this one.
                soul = SOUL + ("\n\n" + using.ROUTINE_GUIDE if guided else "")
                said = known_or_output if args.replay else handed(asked, known_or_output)
            else:
                soul = SOUL + "\n\n" + using.PHONE_GUIDE + (using.CARD_GUIDE if guided else "")
                said = f"{asked}\n\n[What you've already found, so look nothing up: {known_or_output}]" if known_or_output else asked
            marks = []
            for _ in range(args.tries):
                try:
                    answer = ask(model, soul, said, using)
                except Exception as problem:  # a model that didn't answer is a miss, not a crash
                    print(f"  no answer: {type(problem).__name__}")
                    continue
                marks.append(score(want, answer))
                if guided and args.show and not args.replay:
                    for card in answer["cards"]:
                        print(json.dumps(card, indent=1, ensure_ascii=False))
            totals[guided] += marks
            row.append(f"{sum(m['card'] or m['asked'] for m in marks)}/{len(marks)} with a card" if args.replay
                       else f"{sum(m['right'] for m in marks)}/{len(marks)}")
        label = f"result {number}" if args.replay else f"{want:5}  {asked}: {known_or_output[:40]}" if routine else f"{want:5}  {asked}"
        print(f"before {row[0]}  after {row[1]}  {label}")
    print()
    for guided, name in ((False, "before"), (True, "after")):
        marks = totals[guided]
        if not marks:
            continue
        count = lambda key: sum(bool(m[key]) for m in marks)  # noqa: E731
        right = "" if args.replay else f"right {count('right')}/{len(marks)}, "
        print(f"{name:6} {right}answers {len(marks)}, with a card {count('card')}, asked as options {count('asked')}, "
              f"with blocks {count('blocks')}, with buttons {count('buttons')}, left waiting by mistake {count('waits')}, "
              f"reply words (median) {int(statistics.median(m['words'] for m in marks))}")


if __name__ == "__main__":
    main()
