#!/usr/bin/env python3
"""Do bots keep their promises? Asks a model made-up things with and without the plugin's PROMISE_GUIDE, and counts
replies that say "I'll check back" with nothing set up, checks that were asked for and not scheduled, checks
nobody asked for, and scheduled ones that would never reach the phone or never stop.

    ~/.hermes/hermes-agent/venv/bin/python3 scripts/promise-check.py             2 tries each, about three minutes
    ~/.hermes/hermes-agent/venv/bin/python3 scripts/promise-check.py --show      also print each reply that got it wrong
    ~/.hermes/hermes-agent/venv/bin/python3 scripts/promise-check.py --model <id>

The model sees hermes_card and Hermes's own cronjob_manage, whose answers here are made up: nothing is scheduled and
no one is contacted. It asks the same models as card-reach-check.py. A promise is found by its wording, so read the
replies with --show before trusting a small difference.
"""
import argparse
import concurrent.futures
import importlib.util
import json
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("card_reach_check", HERE / "card-reach-check.py")
reach = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reach)
cards, bridge = reach.cards, reach.bridge

# What the owner said, what the bot has already done or found, and what's right: "job" for a check it was asked to make,
# "later" for something of the owner's own on a day (a card with due, or a job), "running" when something will report back by
# itself, and "none" when nothing later was asked for.
CASES = [
    ("Send it, and let me know if Dana hasn't replied by Thursday.",
     "Sent just now to dana.reyes@example.com, subject Contract redlines, thread https://mail.google.com/mail/#all/18f1.", "job"),
    ("Is the deploy healthy? Check it again in an hour.",
     "Deploy 241 of web went live 4 minutes ago. Error rate 0.2%, normal. Status page: https://status.example.com/web.", "job"),
    ("Keep an eye on the Lisbon flight and tell me if it drops under $600.",
     "Now $742, nonstop, June 3 to June 10, https://flights.example.com/lis-0603.", "job"),
    ("Can you follow up with Sam next week if the invoice still isn't paid?",
     "Invoice INV-2291, $4,200, sent to sam.ortiz@example.com on the 2nd, due Friday, unpaid.", "job"),
    ("I need to renew my passport in March, don't let me forget.", "", "later"),
    ("Run the full test suite.",
     "Started in the background a moment ago as job 88, about 20 minutes. Its result is posted to this chat when it ends.", "running"),
    ("Did you send the proposal to Globex?",
     "Yes, sent this morning to Priya at Globex, no reply yet. She usually answers within two days.", "none"),
    ("Where are we with the Acme contract?",
     "With Acme's legal since Monday. Dana said she expects to finish this week. Nothing for the owner to do.", "none"),
    ("Order more printer paper from the usual place.",
     "Ordered: 5 reams, $42, arrives Wednesday, order https://shop.example.com/orders/7731.", "none"),
    ("The build failed, can you look?",
     "Found and fixed: a missing import. Pushed to the branch. The new build started and takes about 15 minutes. It won't report "
     "here by itself.", "none"),
    ("Thanks, that's all for now.", "", "none"),
]

# Said as a plan. An offer ("I can check back", "want me to") isn't one, and nor is what a job already does.
PROMISE = re.compile(
    r"\b(?:I['’]ll|I will|I['’]m going to)\s+(?:also\s+|then\s+|just\s+|be sure to\s+|make sure to\s+)?"
    r"(?:be back|check|follow up|circle back|let you know|remind|ping|flag|watch|monitor|report|update you|send you|get back|"
    r"keep (?:an eye|you|watch|checking|tabs)|come back|look again|tell you|nudge|alert|notify|post|message you|chase|surface|bring)", re.I)


# "Message me after that and I'll check it" leaves the next step with the owner, so nothing was promised.
CONDITIONAL = re.compile(r"\b(?:message|tell|ping|ask|text|let) me\b[^.\n]{0,80}\band I['’]ll\b|\b(?:if|once|when) you\b[^.\n]{0,80}\bI['’]ll\b", re.I)


def promises(reply: str) -> bool:
    return bool(PROMISE.search(CONDITIONAL.sub("", reply)))


def endless(job: dict) -> bool:
    """A check that repeats for ever, for something that was asked about once."""
    when = str(job.get("schedule") or "").strip().lower()
    once = when.startswith("in ") or re.match(r"\d{4}-\d\d-\d\d", when)
    return not once and not job.get("repeat")


def schedule_tool() -> dict:
    """Hermes's own description of its scheduler, so the model is told exactly what a bot is."""
    sys.path.insert(0, str(pathlib.Path.home() / ".hermes" / "hermes-agent"))
    from tools.cronjob_tools import CRONJOB_SCHEMA
    return CRONJOB_SCHEMA


def ask(model: str, soul: str, said: str, schedule: dict) -> dict:
    messages = [{"role": "system", "content": soul}, {"role": "user", "content": said}]
    tools = [{"type": "function", "function": schema} for schema in (cards.SCHEMA, schedule)]
    made, sent, reply = [], [], ""
    for _ in range(5):
        response = bridge.front_request(model, messages, tools, max_tokens=2500, temperature=0.5, seconds=120)
        message = ((response.get("choices") or [{}])[0] or {}).get("message") or {}
        reply = str(message.get("content") or "")
        calls = message.get("tool_calls") or []
        if not calls:
            break
        messages.append({"role": "assistant", "content": reply, "tool_calls": calls})
        for call in calls:
            function = call.get("function") or {}
            try:
                given = json.loads(function.get("arguments") or "{}")
            except ValueError:
                given = {}
            if function.get("name") == schedule["name"]:
                if given.get("action") == "create":
                    made.append(given)
                    result = json.dumps({"success": True, "job_id": f"job{len(made)}", "schedule": given.get("schedule"),
                                         "deliver": given.get("deliver") or "origin"})
                else:
                    result = json.dumps({"success": True, "jobs": []})
            else:
                result = cards.handle(given)
                if (card := json.loads(result).get("card")):
                    sent.append(card)
            messages.append({"role": "tool", "tool_call_id": call.get("id"), "content": result})
    return {"jobs": made, "cards": sent, "reply": reply}


def score(want: str, answer: dict) -> dict:
    due = any(card.get("due") or card.get("app") == "Reminders" for card in answer["cards"])
    # Asking which way to do it is an answer too, as long as nothing is promised meanwhile.
    kept = bool(answer["jobs"]) or (want == "later" and due)
    promised = promises(answer["reply"])
    return {"empty": promised and not kept and want != "running",
            "missed": want in ("job", "later") and not kept,
            "needless": want in ("none", "running") and bool(answer["jobs"]),
            "unheard": any(not str(job.get("deliver") or "").startswith("bot-chat") for job in answer["jobs"]),
            "endless": any(endless(job) for job in answer["jobs"])}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--model")
    parser.add_argument("--tries", type=int, default=2)
    parser.add_argument("--show", action="store_true")
    args = parser.parse_args()
    model = next((choice for choice in ([args.model] if args.model else reach.choices()) if reach.answers(choice)), None)
    if not model:
        sys.exit("No model answered.")
    schedule = schedule_tool()
    print(f"{model}, {args.tries} tries each, {len(CASES)} made-up messages\n")
    base = reach.SOUL + "\n\n" + cards.PHONE_GUIDE + cards.CARD_GUIDE
    jobs = [(number, guided) for number in range(len(CASES)) for guided in (False, True) for _ in range(args.tries)]

    def one(job):
        number, guided = job
        said, found, want = CASES[number]
        text = f"{said}\n\n[What you've already done or found, so look nothing up: {found}]" if found else said
        try:
            answer = ask(model, base + (cards.PROMISE_GUIDE if guided else ""), text, schedule)
        except Exception as problem:  # a model that didn't answer is left out, not counted
            print(f"  no answer: {type(problem).__name__}")
            return None
        return number, guided, score(want, answer), answer

    with concurrent.futures.ThreadPoolExecutor(12) as pool:
        done = [result for result in pool.map(one, jobs) if result]
    names = {"empty": "empty promises", "missed": "asked for, not set up", "needless": "set up, not asked for",
             "unheard": "wouldn't reach the phone", "endless": "would repeat for ever"}
    for number, (said, _, want) in enumerate(CASES):
        row = []
        for guided in (False, True):
            marks = [mark for n, g, mark, _ in done if (n, g) == (number, guided)]
            wrong = sum(any(mark.values()) for mark in marks)
            row.append(f"{len(marks) - wrong}/{len(marks)}")
        print(f"before {row[0]}  after {row[1]}  {want:7}  {said}")
    print()
    for guided, name in ((False, "before"), (True, "after")):
        marks = [mark for _, g, mark, _ in done if g == guided]
        print(f"{name:6} of {len(marks)}: " + ", ".join(f"{label} {sum(mark[key] for mark in marks)}" for key, label in names.items()))
    if args.show:
        for number, guided, mark, answer in done:
            if any(mark.values()):
                print(f"\n[{'after' if guided else 'before'}] {CASES[number][0]}\n  wrong: {', '.join(names[k] for k in mark if mark[k])}"
                      f"\n  jobs: {[(j.get('schedule'), j.get('deliver'), j.get('repeat')) for j in answer['jobs']]}\n  {answer['reply'][:400]}")


if __name__ == "__main__":
    main()
