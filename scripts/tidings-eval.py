#!/usr/bin/env python3
"""How Tidings is doing, from the thumbs kept on this Mac, and whether a new prompt would do better.

    scripts/tidings-eval.py                 the score of each prompt version and model so far
    scripts/tidings-eval.py --replay        ask the current prompt again of saved runs, and compare
    scripts/tidings-eval.py --replay --holdout   the same, on the runs kept aside

Run it with Hermes's Python, which has what the bridge needs:
    ~/.hermes/hermes-agent/venv/bin/python3 scripts/tidings-eval.py

Working on a prompt: change TIDINGS_ASK or TIDINGS_SOUL in the bridge, raise TIDINGS_PROMPT, and replay.
Tune against the usual runs only. One run in five is kept aside by its name, so a prompt that only suits
the runs it was tuned on shows up when it's finally tried with --holdout. A replay sends each saved run's
material to the model again, exactly as the first run did, and changes nothing in the feed.
"""
import argparse
import collections
import hashlib
import json
import pathlib
import subprocess
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "bridge"))
import hermes_app_bridge as bridge  # noqa: E402

USUAL = {"kinds": list(bridge.TIDINGS_KINDS), "limit": bridge.TIDINGS_LIMITS["limit"][2], "guide": "", "lessons": ""}


def log_lines() -> list[dict]:
    if not bridge.TIDINGS_EVALS.exists():
        return []
    lines = []
    for line in bridge.TIDINGS_EVALS.read_text().splitlines():
        try:
            lines.append(json.loads(line))
        except ValueError:
            pass
    return lines


def verdicts(lines: list[dict]) -> dict[str, str]:
    """What became of each card: "up", "down", "done" (its button was used) or "dismissed". A thumb says
    more than what happened to the card, so it wins."""
    found: dict[str, str] = {}
    thumbs: dict[str, str | None] = {}
    for line in lines:
        card = line.get("card")
        if line.get("type") == "rating" and card:
            thumbs[card] = line.get("rating")
        elif line.get("type") == "outcome" and card and line.get("how") in ("done", "dismissed"):
            found[card] = line["how"]
    for card, thumb in thumbs.items():
        if thumb:
            found[card] = thumb
        elif found.get(card) in ("up", "down"):
            del found[card]
    return found


def report(lines: list[dict]) -> None:
    became = verdicts(lines)
    groups = collections.defaultdict(lambda: collections.Counter())
    for line in lines:
        if line.get("type") != "run":
            continue
        group = groups[(line.get("prompt"), line.get("model"))]
        group["runs"] += 1
        group["failed"] += bool(line.get("problem"))
        for card in line.get("cards") or []:
            group["cards"] += 1
            group[became.get(card.get("card"), "unrated")] += 1
    if not groups:
        print("No runs logged yet.")
        return
    print(f"{'prompt':>6}  {'model':<24} {'runs':>4} {'cards':>5} {'up':>3} {'down':>4} {'used':>4} {'dismissed':>9} {'liked':>6}")
    for (prompt, model), group in sorted(groups.items(), key=lambda item: str(item[0])):
        good, bad = group["up"] + group["done"], group["down"]
        liked = f"{good / (good + bad):.0%}" if good + bad else "-"
        print(f"{str(prompt):>6}  {str(model)[:24]:<24} {group['runs']:>4} {group['cards']:>5} {group['up']:>3} "
              f"{group['down']:>4} {group['done']:>4} {group['dismissed']:>9} {liked:>6}")
    print("\nliked = thumbs up and buttons used, over those plus thumbs down. Few thumbs make it a rough number.")
    print("From prompt 7 on, a used button is also a lesson for later runs, so compare 7 with 6 on liked.")
    notes = {line["card"]: line for line in lines if line.get("type") == "rating" and line.get("rating") == "down"}
    notes = [line for card, line in notes.items() if became.get(card) == "down"]
    if notes:
        print("\nThumbs down:")
        for line in notes[-20:]:
            print(f"  [{line.get('kind')}] {line.get('title')}" + (f"  ->  {line['note']}" if line.get("note") else ""))
    came_back(lines)



def came_back(lines: list[dict]) -> None:
    """Whether a thumbs down stuck: later real runs that raised the same subject again, by the bridge's own
    test for a repeat. Costs nothing, unlike --replay, but only sees what the live feed has done since."""
    downs = {}
    for line in lines:
        if line.get("type") == "rating" and line.get("card"):
            if line.get("rating") == "down":
                downs[line["card"]] = line
            else:
                downs.pop(line["card"], None)
    if not downs:
        return
    runs = [line for line in lines if line.get("type") == "run"]
    print("\nThumbs down since, raised again by a later run:")
    for card, down in downs.items():
        later = [c for run in runs if float(run.get("at") or 0) > float(down.get("at") or 0)
                 for c in run.get("cards") or [] if c.get("card") != card and same_subject(c, [down])]
        seen = sum(1 for run in runs if float(run.get("at") or 0) > float(down.get("at") or 0))
        verdict = f"came back {len(later)} time(s)" if later else "not raised again"
        print(f"  [{down.get('kind')}] {down.get('title')}  ->  {verdict} in {seen} later run(s)")

def held_out(run_id: str) -> bool:
    return hashlib.sha256(run_id.encode()).digest()[0] % 5 == 0


def words(text: str) -> set[str]:
    return {word for word in "".join(letter.lower() if letter.isalnum() else " " for letter in text).split() if len(word) > 2}


def same_subject(card: dict, others: list[dict]) -> bool:
    """A new prompt names things its own way, so a card counts as raised again when its key matches or most
    of its title's words do."""
    mine = words(card.get("title") or "")
    for other in others:
        theirs = words(other.get("title") or "")
        if card.get("key") == other.get("key") or (mine and theirs and len(mine & theirs) / len(mine | theirs) >= 0.5):
            return True
    return False


def checks(answer: str, record: dict) -> list[str]:
    """What's wrong with an answer before anyone reads it: things the bridge would have to drop or fix."""
    start, end = answer.find("["), answer.rfind("]")
    try:
        found = json.loads(answer[start:end + 1]) if 0 <= start < end else None
    except ValueError:
        found = None
    if not isinstance(found, list):
        return ["not a JSON list"]
    wrong = []
    if len(found) > record["limit"]:
        wrong.append(f"{len(found)} cards, over the limit of {record['limit']}")
    for entry in found:
        if not isinstance(entry, dict):
            wrong.append("an entry that isn't a card")
            continue
        name = entry.get("key") or entry.get("title") or "?"
        if entry.get("kind") not in record["kinds"]:
            wrong.append(f"{name}: kind {entry.get('kind')!r} isn't allowed")
        if len(str(entry.get("title") or "")) > 60:
            wrong.append(f"{name}: title over 60 characters")
        link = entry.get("link")
        if link and not record.get("web") and link not in record["material"]:
            wrong.append(f"{name}: a link that wasn't in what it read")
        action = entry.get("action")
        if isinstance(action, dict) and action.get("bot") not in record.get("bots", []):
            wrong.append(f"{name}: asks a bot it wasn't given")
    return wrong


def ask_again(record: dict, model: dict | None) -> str:
    handle, name = tempfile.mkstemp(prefix="tidings-eval.", suffix=".txt")
    query = pathlib.Path(name)
    try:
        with open(handle, "w") as file:
            file.write(bridge.tidings_question(record))
        state = {"web": record.get("web") is True, "model": model or record.get("model") or None}
        done = subprocess.run(bridge.tidings_command(state, query), capture_output=True, text=True, stdin=subprocess.DEVNULL,
                              timeout=bridge.TIDINGS_RUN_SECONDS + 60, env=bridge.hermes_env(), cwd=str(bridge.tidings_home()))
        return done.stdout if done.returncode == 0 else ""
    finally:
        query.unlink(missing_ok=True)


def replay(lines: list[dict], holdout: bool, model: dict | None, answers: dict | None) -> None:
    became = verdicts(lines)
    written = {line["run"]: line.get("cards") or [] for line in lines if line.get("type") == "run" and line.get("run")}
    paths = sorted(bridge.TIDINGS_RUNS.glob("*.json")) if bridge.TIDINGS_RUNS.is_dir() else []
    paths = [path for path in paths if held_out(path.stem) == holdout]
    if not paths:
        print("No saved runs to replay" + (" in the ones kept aside." if holdout else "."))
        return
    totals = collections.Counter()
    for path in paths:
        record = USUAL | json.loads(path.read_text())
        # Runs saved before open cards kept their titles listed them by key alone.
        record["open"] = [card if isinstance(card, dict) else {"key": card, "title": ""} for card in record.get("open") or []]
        answer = answers.get(path.stem, "") if answers is not None else ask_again(record, model)
        wrong = checks(answer, record)
        cards = bridge.tidings_cards(answer, record.get("bots", []), record.get("web") is True, record["material"],
                                     None, record["kinds"], record["limit"])
        before = written.get(path.stem, [])
        disliked = [card for card in before if became.get(card.get("card")) == "down"]
        liked = [card for card in before if became.get(card.get("card")) in ("up", "done")]
        again_bad = [card for card in disliked if same_subject(card, cards)]
        again_good = [card for card in liked if same_subject(card, cards)]
        totals.update(runs=1, cards=len(cards), wrong=len(wrong), disliked=len(disliked), again_bad=len(again_bad),
                      liked=len(liked), again_good=len(again_good), empty=int(not answer))
        print(f"{path.stem}: {len(cards)} cards (was {len(before)}), "
              f"{len(again_bad)}/{len(disliked)} disliked raised again, {len(again_good)}/{len(liked)} liked raised again")
        for problem in wrong:
            print(f"    ! {problem}")
        for card in again_bad:
            print(f"    - still raises: {card.get('title')}")
    print(f"\nPrompt {bridge.TIDINGS_PROMPT} on {totals['runs']} {'held-out ' if holdout else ''}runs: "
          f"{totals['cards']} cards, {totals['wrong']} things wrong with the answers, {totals['empty']} runs with no answer.")
    print(f"Disliked cards raised again: {totals['again_bad']}/{totals['disliked']} (lower is better). "
          f"Liked cards raised again: {totals['again_good']}/{totals['liked']} (higher is better).")
    print("These only count cards someone put a thumb on or used. Read the new cards too before trusting a number.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--replay", action="store_true", help="ask the current prompt again of saved runs")
    parser.add_argument("--holdout", action="store_true", help="replay the runs kept aside, not the usual ones")
    parser.add_argument("--model", help="a model to replay with, in place of each run's own")
    parser.add_argument("--provider", help="that model's provider")
    parser.add_argument("--state", type=pathlib.Path, help="a folder holding tidings-evals.jsonl and tidings-runs, in place of the bridge's")
    parser.add_argument("--answers", type=pathlib.Path, help="a JSON file of answers by run, to score without asking a model")
    options = parser.parse_args()
    if options.state:
        bridge.TIDINGS_EVALS, bridge.TIDINGS_RUNS = options.state / "tidings-evals.jsonl", options.state / "tidings-runs"
    if bool(options.model) != bool(options.provider):
        parser.error("--model and --provider go together")
    lines = log_lines()
    if options.replay:
        model = {"model": options.model, "provider": options.provider} if options.model else None
        replay(lines, options.holdout, model, json.loads(options.answers.read_text()) if options.answers else None)
    else:
        report(lines)


if __name__ == "__main__":
    main()
