import importlib.util
import json
import re
import sqlite3
import tempfile
import pathlib
import unittest
from unittest import mock

spec = importlib.util.spec_from_file_location("hermes_cards", pathlib.Path(__file__).with_name("__init__.py"))
cards = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cards)


class BlockAndKindTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        root = pathlib.Path(self.folder.name)
        self.mine, self.shared = root / "bot" / "hermit" / "cards", root / "shared" / "hermit" / "cards"
        original = cards._kind_folders
        cards._kind_folders = lambda: [self.mine, self.shared]
        self.addCleanup(setattr, cards, "_kind_folders", original)

    def test_a_browser_entry_keeps_only_the_sites_origin(self):
        card = cards.build_card({"app": "Google", "title": "Enter the code", "browser": {
            "site": "https://Accounts.Google.com/signin/v2?x=1", "label": "Verification code", "secret": True,
            "enter": True, "field": "input[name=code]"}})
        self.assertEqual(card["browser"], {"site": "https://accounts.google.com", "label": "Verification code",
                                           "field": "input[name=code]", "secret": True, "enter": True})
        for site in ("http://accounts.google.com", "javascript:alert(1)", "", "accounts.google.com"):
            with self.assertRaises(ValueError):
                cards.build_card({"app": "Google", "title": "Code", "browser": {"site": site}})

    def test_a_stuck_page_gets_the_card_it_needs(self):
        site, why = "https://bank.example", "Signing in to your bank"
        ask = lambda needs: cards.build_card(cards.browser_help_card(site, needs, why))
        password = ask({"fields": [{"kind": "text", "label": "Email"}, {"kind": "password", "label": "Password"}]})
        self.assertEqual(password["browser"], {"site": site, "label": "Password", "secret": True, "enter": True})
        self.assertEqual(password["subtitle"], why)
        code = ask({"fields": [{"kind": "code", "label": "Enter the 6-digit code"}]})
        self.assertNotIn("secret", code["browser"])
        self.assertEqual(code["browser"]["label"], "Enter the 6-digit code")
        # A captcha comes before any field: only a person can do it.
        captcha = ask({"captcha": True, "fields": [{"kind": "password", "label": "Password"}]})
        self.assertEqual(captcha["browser"], {"site": site, "takeover": True})
        # Nothing to type: a look at the page.
        self.assertTrue(ask({"fields": []})["browser"]["takeover"])
        # The tab the page was read from goes on the card, so only it gets what's typed.
        tab = "A" * 32
        self.assertEqual(ask({"fields": [{"kind": "code"}], "tab": tab})["browser"]["tab"], tab)
        self.assertNotIn("tab", cards.build_card({"app": "B", "title": "t", "browser": {"site": site, "tab": "../x"}})["browser"])

    def test_a_username_step_asks_for_the_email_not_an_answer(self):
        """Google's first page shows only the email box: the card names it, rather than "An answer for"."""
        card = cards._browser_help_card("https://accounts.google.com",
                                        {"fields": [{"kind": "username", "label": "Email or phone"}]}, None)
        self.assertEqual(card["title"], "Your email or username for accounts.google.com")
        self.assertNotIn("secret", card["browser"])
        self.assertIn("'username'", cards.PAGE_NEEDS)

    def test_a_passkey_page_asks_for_another_way(self):
        """This browser has no passkey and can't reach a phone's: the person picks another way on the page."""
        card = cards._browser_help_card("https://accounts.google.com",
                                        {"fields": [], "title": "Use your fingerprint, face, or screen lock"}, None)
        self.assertEqual(card["title"], "Sign in to accounts.google.com another way")
        self.assertTrue(card["browser"]["takeover"])

    def test_browser_help_wants_a_web_address(self):
        for url in ("file:///etc/passwd", "javascript:alert(1)", ""):
            self.assertIn("error", json.loads(cards.handle_browser_help({"url": url})))

    def test_bots_are_told_never_to_ask_for_a_password_in_chat(self):
        """The rule rides on the tool's description, which every bot sees on every channel, and on the app's guide
        for a bot on the bot browser."""
        for text in (cards.BROWSER_HELP_SCHEMA["description"], cards.BROWSER_GUIDE):
            self.assertIn("never ask for", text)
            self.assertIn("hermit_browser_help" if text is cards.BROWSER_GUIDE else "browser_vault", text)
        self.assertNotIn("hermit_browser_help", cards.PHONE_GUIDE)

    def test_a_card_that_tells_is_marked_so_it_never_waits(self):
        offer = [{"label": "Draft reply", "message": "Draft a reply to the Acme deal"}]
        card = cards.build_card({"app": "Linear", "title": "Pipeline", "info": True, "actions": offer,
                                 "blocks": [{"type": "metrics", "items": [{"label": "Open", "value": "12"}]}]})
        self.assertIs(card["info"], True)
        self.assertNotIn("info", cards.build_card({"app": "Linear", "title": "Pipeline", "actions": offer}))
        # A question, a draft to send and a text to send wait on the owner whatever the bot calls them.
        choice = [{"label": "Thursday", "style": "option", "message": "Thursday"}]
        self.assertNotIn("info", cards.build_card({"app": "Question", "title": "Which day?", "info": True, "actions": choice}))
        draft = cards.build_card({"app": "Mail", "title": "Re: Lunch", "info": True, "body": "Thursday works.",
                                  "fields": [{"label": "To", "value": "sam@example.com"}]})
        self.assertEqual(draft["actions"][0]["label"], "Send")
        self.assertNotIn("info", draft)
        done = cards.build_card({"app": "Mail", "title": "Inbox cleared", "info": True,
                                 "actions": [{"label": "Draft reply", "message": "Draft a reply to Sam about Thursday"}]})
        self.assertIs(done["info"], True)
        text = cards.build_card({"app": "Messages", "title": "To Sam", "info": True, "message": {"to": ["+15550100"], "body": "On my way"}})
        self.assertNotIn("info", text)

    def test_bots_are_asked_for_information_cards_unless_switched_off(self):
        def context(settings):
            with tempfile.TemporaryDirectory() as folder:
                path = pathlib.Path(folder) / "integrations.json"
                if settings is not None:
                    path.write_text(json.dumps(settings))
                original, cards.INTEGRATIONS = cards.INTEGRATIONS, path
                try:
                    return cards.on_pre_llm_call(user_message="hi" + cards.APP_MARKER, session_id="s")["context"]
                finally:
                    cards.INTEGRATIONS = original
        self.assertIn(cards.CARD_GUIDE, context(None))
        self.assertIn(cards.CARD_GUIDE, context({"infoCards": True}))
        self.assertNotIn(cards.CARD_GUIDE, context({"infoCards": False}))
        self.assertIn("info: true", cards.CARD_GUIDE)
        # Keeping a promise isn't about cards, so that switch leaves it alone.
        self.assertIn(cards.PROMISE_GUIDE, context({"infoCards": False}))
        self.assertIn("'bot-chat'", cards.PROMISE_GUIDE)

    def test_a_card_id_is_kept_for_updating_in_place(self):
        self.assertEqual(cards.build_card({"app": "GitHub", "title": "Deploy", "id": "deploy-142"})["id"], "deploy-142")
        self.assertIn("id has to be", json.loads(cards.handle({"app": "GitHub", "title": "Deploy", "id": "Deploy 142!"}))["error"])

    def test_every_block_comes_through_clean(self):
        card = cards.build_card({"app": "Linear", "title": "Sprint", "blocks": [
            {"type": "text", "text": "Hello", "style": "headline"},
            {"type": "fields", "items": [{"label": "Owner", "value": "Sam"}, {"label": "", "value": ""}]},
            {"type": "chips", "items": [{"text": "Bug", "tint": "red"}, {"text": "P1", "tint": "neon"}]},
            {"type": "metrics", "items": [{"label": "Open", "value": "12", "trend": "down", "delta": "-3", "tint": "green"}]},
            {"type": "progress", "label": "Done", "value": 1.7},
            {"type": "list", "items": [{"title": "Ship it", "symbol": "checkmark.circle", "done": True, "extra": 1}]},
            {"type": "table", "columns": ["A", "B"], "rows": [["1", "2", "3"], "bad"]},
            {"type": "sparkline", "values": [1, "2", "x", 3]},
            {"type": "image", "url": "https://example.com/a.png", "alt": "A"},
            {"type": "divider"},
        ]})
        kinds = [b["type"] for b in card["blocks"]]
        self.assertEqual(kinds, ["text", "fields", "chips", "metrics", "progress", "list", "table", "sparkline", "image", "divider"])
        blocks = {b["type"]: b for b in card["blocks"]}
        self.assertEqual(len(blocks["fields"]["items"]), 1)
        self.assertNotIn("tint", blocks["chips"]["items"][1])
        self.assertEqual(blocks["metrics"]["items"][0]["tint"], "green")
        self.assertEqual(blocks["progress"]["value"], 1.0)
        self.assertNotIn("extra", blocks["list"]["items"][0])
        self.assertEqual(blocks["table"]["rows"], [["1", "2"]])
        self.assertEqual(blocks["sparkline"]["values"], [1.0, 2.0, 3.0])

    def test_a_bot_face_can_lead_a_list_item_or_fill_an_image(self):
        card = cards.build_card({"app": "Hermes", "title": "Fleet", "blocks": [
            {"type": "list", "items": [
                {"title": "Chief of Staff", "bot": "chief-of-staff", "tint": "green"},
                {"title": "Unknown", "symbol": "questionmark.circle", "bot": "nobody"},
                {"title": "Odd", "bot": "../etc/passwd", "symbol": "circle"},
                {"title": "Plain", "symbol": "calendar"}]},
            {"type": "image", "bot": "Sales-Lead", "alt": "Sales Lead"},
            {"type": "image", "url": "https://example.com/a.png", "bot": "sales-lead"}]})
        items = card["blocks"][0]["items"]
        self.assertEqual(items[0], {"title": "Chief of Staff", "bot": "chief-of-staff", "tint": "green"})
        # A name the Mac doesn't know still passes: the phone falls back to the symbol.
        self.assertEqual(items[1]["bot"], "nobody")
        self.assertEqual(items[2], {"title": "Odd", "symbol": "circle"})
        self.assertEqual(items[3], {"title": "Plain", "symbol": "calendar"})
        self.assertEqual(card["blocks"][1], {"type": "image", "bot": "sales-lead", "alt": "Sales Lead"})
        self.assertEqual(card["blocks"][2], {"type": "image", "url": "https://example.com/a.png"})
        self.assertIn("or bot", json.loads(cards.handle({"app": "X", "title": "T", "blocks": [{"type": "image"}]}))["error"])

    def test_a_kind_binds_a_bot_inside_a_repeat(self):
        cards.handle_kind({"name": "fleet", "description": "Every bot's state", "template": {
            "app": "Hermes", "title": "Fleet", "blocks": [
                {"type": "list", "items": [{"each": "bots", "item": {"title": "{{name}}", "trailing": "{{state}}", "bot": "{{profile}}"}}]},
                {"type": "image", "bot": "{{lead}}"}]},
            "sample": {"lead": "chief-of-staff", "bots": [{"name": "Chief of Staff", "state": "OK", "profile": "chief-of-staff"}]}})
        shown = json.loads(cards.handle({"kind": "fleet", "data": {"lead": "sales-lead", "bots": [
            {"name": "Chief of Staff", "state": "OK", "profile": "chief-of-staff"},
            {"name": "Sales Lead", "state": "Behind", "profile": "sales-lead"}]}}))["card"]
        self.assertEqual([i["bot"] for i in shown["blocks"][0]["items"]], ["chief-of-staff", "sales-lead"])
        self.assertEqual(shown["blocks"][1]["bot"], "sales-lead")

    def test_a_card_keeps_its_icon_color_and_cover(self):
        card = cards.build_card({"app": "Trips", "title": "Lisbon", "icon": {"symbol": "airplane", "extra": 1}, "tint": "Teal",
                                 "cover": {"style": "waves", "emoji": "\u2708\ufe0f"}})
        self.assertEqual(card["icon"], {"symbol": "airplane"})
        self.assertEqual(card["tint"], "teal")
        self.assertEqual(card["cover"], {"style": "waves", "emoji": "\u2708\ufe0f"})
        short = cards.build_card({"app": "X", "title": "T", "icon": "\U0001f680", "cover": "https://example.com/a.jpg", "tint": "mauve"})
        self.assertEqual((short["icon"], short["cover"]), ({"emoji": "\U0001f680"}, {"url": "https://example.com/a.jpg"}))
        self.assertNotIn("tint", short)
        self.assertEqual(cards.build_icon({"site": "https://Stripe.com/pay"}), {"site": "stripe.com"})
        for bad in ({"icon": {"site": "10.0.0.1"}}, {"icon": {"site": "x" * 45 + ".com"}}, {"icon": {"emoji": "hello"}},
                    {"cover": {"style": "lasers"}}, {"cover": {"url": "http://example.com/a.jpg"}}):
            self.assertIn("needs", json.loads(cards.handle({"app": "X", "title": "T", **bad}))["error"], bad)

    def test_drawn_blocks_travel_as_the_plain_block_an_older_app_can_show(self):
        blocks = {b["look"]: b for b in cards.build_card({"app": "X", "title": "T", "blocks": [
            {"type": "chart", "label": "Sales", "labels": ["Jan", "Feb"], "values": [3, "4"], "unit": "$", "target": 5},
            {"type": "bars", "items": [{"label": "Acme", "value": 12, "detail": "$12k"}, {"label": "Globex", "value": 3}]},
            {"type": "donut", "center": "$8k", "items": [{"label": "Rent", "value": 6}, {"label": "Food", "value": 2}]},
            {"type": "rings", "items": [{"label": "Steps", "value": 1.4, "detail": "14,000"}]},
            {"type": "timeline", "items": [{"time": "9:00", "title": "Standup", "done": True}, {"title": "Lunch", "now": True}]},
            {"type": "heatmap", "label": "Runs", "values": [0, 1, 0, 2, 0, 0, 3]},
            {"type": "callout", "label": "Heads up", "text": "The gate changed."}]})["blocks"]}
        self.assertEqual({look: b["type"] for look, b in blocks.items()}, {
            "chart": "sparkline", "bars": "list", "donut": "list", "rings": "list", "timeline": "list",
            "heatmap": "sparkline", "callout": "text"})
        self.assertEqual(blocks["chart"]["values"], [3.0, 4.0])
        self.assertEqual(blocks["chart"]["series"], [{"values": [3.0, 4.0]}])
        self.assertEqual([i["trailing"] for i in blocks["bars"]["items"]], ["$12k", "3"])
        self.assertEqual([i["trailing"] for i in blocks["donut"]["items"]], ["75%", "25%"])
        self.assertEqual(blocks["donut"]["text"], "$8k")
        self.assertEqual(blocks["rings"]["items"][0]["amount"], 1.0)
        self.assertEqual(blocks["timeline"]["items"][0]["trailing"], "9:00")
        self.assertTrue(blocks["timeline"]["items"][1]["now"])
        # A bot that copies a card back out of the chat gets the same card.
        for block in blocks.values():
            self.assertEqual(cards.build_block(block), block)

    def test_drawn_blocks_that_would_mislead_are_refused(self):
        for bad, words in (({"type": "chart", "values": [1]}, "at least two"),
                           ({"type": "chart", "values": [1, 2], "labels": ["a"]}, "one for each"),
                           ({"type": "chart", "series": [{"values": [1, 2]}, {"values": [1, 2, 3]}]}, "same number"),
                           ({"type": "chart", "style": "pie", "values": [1, 2]}, "bar, line or area"),
                           ({"type": "donut", "items": [{"label": "A", "value": -1}]}, "negative"),
                           ({"type": "bars", "items": [{"label": "A", "value": "$12k"}]}, "plain number"),
                           ({"type": "heatmap", "values": [1, 2]}, "seven")):
            self.assertIn(words, json.loads(cards.handle({"app": "X", "title": "T", "blocks": [bad]}))["error"])

    def test_a_design_keeps_its_look_and_that_it_only_tells(self):
        self.assertLessEqual({"icon", "tint", "cover", "info"}, set(cards.KIND_KEYS))

    def test_blocks_the_phone_cant_draw_are_refused_with_a_reason(self):
        for bad, words in (({"type": "video"}, "unknown block"), ({"type": "image", "url": "http://x"}, "https"),
                           ({"type": "progress"}, "value"), ({"type": "sparkline", "values": [1]}, "two numbers")):
            result = json.loads(cards.handle({"app": "X", "title": "T", "blocks": [bad]}))
            self.assertIn(words, result["error"])
        self.assertIn("at most", json.loads(cards.handle({"app": "X", "title": "T", "blocks": [{"type": "divider"}] * 25}))["error"])

    def test_input_blocks_are_checked_and_kinds_leave_input_bindings_for_the_tap(self):
        card = cards.build_card({"app": "X", "title": "T", "blocks": [
            {"type": "input", "id": "size", "kind": "choice", "label": "Size", "options": ["S", "M", "L"], "value": "M"},
            {"type": "input", "id": "qty", "kind": "number", "value": "2"}]})
        self.assertEqual(card["blocks"][0]["options"], ["S", "M", "L"])
        self.assertEqual(card["blocks"][1]["value"], 2.0)
        for bad, words in (({"type": "input"}, "needs an id"), ({"type": "input", "id": "x", "kind": "slider"}, "kind is one of"),
                           ({"type": "input", "id": "x", "kind": "choice", "options": ["only"]}, "two options")):
            self.assertIn(words, json.loads(cards.handle({"app": "X", "title": "T", "blocks": [bad]}))["error"])
        filled = cards.fill({"message": "Order {{input.qty}} of {{name}}", "with": {"q": "{{input.qty}}"}}, {"name": "socks"})
        self.assertEqual(filled, {"message": "Order {{input.qty}} of socks", "with": {"q": "{{input.qty}}"}})

    def test_filling_keeps_types_and_repeats_rows(self):
        template = {"title": "{{deal.name}} for {{deal.value}}", "blocks": [
            {"type": "sparkline", "values": "{{history}}"},
            {"type": "list", "items": [{"each": "steps", "item": {"title": "{{title}}", "done": "{{done}}"}}]},
        ]}
        filled = cards.fill(template, {"deal": {"name": "Acme", "value": 4200}, "history": [1, 2, 3],
                                       "steps": [{"title": "Call", "done": True}, {"title": "Send", "done": False}]})
        self.assertEqual(filled["title"], "Acme for 4200")
        self.assertEqual(filled["blocks"][0]["values"], [1, 2, 3])
        self.assertEqual(filled["blocks"][1]["items"], [{"title": "Call", "done": True}, {"title": "Send", "done": False}])
        self.assertEqual(cards.fill("{{missing}} here", {}), " here")

    def test_a_saved_kind_previews_then_fills_real_cards(self):
        saved = json.loads(cards.handle_kind({"name": "deal-update", "description": "A deal at a glance", "template": {
            "app": "Salesforce", "title": "{{name}}", "status": "{{stage}}",
            "blocks": [{"type": "metrics", "items": [{"label": "Value", "value": "{{value}}"}]}]},
            "sample": {"name": "Acme renewal", "stage": "Proposal", "value": "$42k"}}))
        self.assertEqual(saved["card"]["title"], "Acme renewal")
        self.assertTrue((self.mine / "deal-update.json").exists())
        shown = json.loads(cards.handle({"kind": "deal-update", "data": {"name": "Globex", "stage": "Won", "value": "$9k"}}))
        self.assertEqual((shown["card"]["title"], shown["card"]["status"]), ("Globex", "Won"))
        self.assertEqual(shown["card"]["blocks"][0]["items"][0]["value"], "$9k")
        # What's sent beside the kind wins over the template.
        self.assertEqual(json.loads(cards.handle({"kind": "deal-update", "data": {"name": "G"}, "title": "Override"}))["card"]["title"], "Override")

    def test_kinds_are_found_mine_first_then_shared_and_can_be_removed(self):
        cards.handle_kind({"name": "brief", "shared": True, "template": {"app": "Notes", "title": "Shared"}})
        self.assertEqual(json.loads(cards.handle({"kind": "brief"}))["card"]["title"], "Shared")
        cards.handle_kind({"name": "brief", "template": {"app": "Notes", "title": "Mine"}})
        self.assertEqual(json.loads(cards.handle({"kind": "brief"}))["card"]["title"], "Mine")
        cards.handle_kind({"name": "brief", "remove": True})
        self.assertEqual(json.loads(cards.handle({"kind": "brief"}))["card"]["title"], "Shared")
        self.assertIn("no card kind", json.loads(cards.handle({"kind": "nope"}))["error"])

    def test_a_kind_turned_off_in_the_app_is_refused_and_saving_again_keeps_it_off(self):
        cards.handle_kind({"name": "brief", "template": {"app": "Notes", "title": "{{t}}"}, "sample": {"t": "Sample"}})
        path = self.mine / "brief.json"
        saved = json.loads(path.read_text())
        self.assertEqual(saved["preview"]["title"], "Sample")
        saved["off"] = True
        path.write_text(json.dumps(saved))
        self.assertIn("turned off", json.loads(cards.handle({"kind": "brief", "data": {"t": "x"}}))["error"])
        cards.handle_kind({"name": "brief", "template": {"app": "Notes", "title": "{{t}}"}})
        self.assertTrue(json.loads(path.read_text())["off"])

    def test_saved_designs_reach_the_bot_with_each_app_message(self):
        self.assertEqual(cards.kinds_guide(), "")
        cards.handle_kind({"name": "brief", "description": "A morning brief.", "template": {"app": "Notes", "title": "{{day}}"},
                           "sample": {"day": "Friday", "meetings": []}})
        cards.handle_kind({"name": "hidden", "template": {"app": "Notes", "title": "T"}})
        path = self.mine / "hidden.json"
        kind = json.loads(path.read_text()); kind["off"] = True; path.write_text(json.dumps(kind))
        guide = cards.kinds_guide()
        self.assertIn("- brief: A morning brief. Data keys: day, meetings.", guide)
        self.assertNotIn("hidden", guide)
        context = cards.on_pre_llm_call(user_message="hi" + cards.APP_MARKER, session_id="s")["context"]
        self.assertIn("Saved card designs", context)

    def test_a_kind_can_be_read_back_to_change_it_and_keeps_its_card_id(self):
        cards.handle_kind({"name": "deploy", "description": "A deploy.", "template": {"id": "{{id}}", "app": "GitHub", "title": "{{title}}"},
                           "sample": {"id": "deploy-1", "title": "Deploy web"}})
        read = json.loads(cards.handle_kind({"name": "deploy", "read": True}))
        self.assertEqual(read["template"], {"id": "{{id}}", "app": "GitHub", "title": "{{title}}"})
        self.assertEqual(read["sample"], {"id": "deploy-1", "title": "Deploy web"})
        self.assertEqual(json.loads(cards.handle({"kind": "deploy", "data": {"id": "deploy-2", "title": "T"}}))["card"]["id"], "deploy-2")
        self.assertIn("no card kind", json.loads(cards.handle_kind({"name": "nope", "read": True}))["error"])

    def test_a_kind_that_wouldnt_show_isnt_saved(self):
        result = json.loads(cards.handle_kind({"name": "broken", "template": {"app": "X", "title": "T", "blocks": [{"type": "hologram"}]}}))
        self.assertIn("unknown block", result["error"])
        self.assertFalse((self.mine / "broken.json").exists())
        self.assertIn("lowercase", json.loads(cards.handle_kind({"name": "Bad Name", "template": {}}))["error"])


class CopyTests(unittest.TestCase):
    TEXT = "Hi Dana 👋🏽\n\nLoved the talk — here's the deck:\n  https://example.com/deck?a=1&b=2#top\n\n– Sam 👩‍💻\n"

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.devices = pathlib.Path(folder.name) / "devices.json"
        patch = mock.patch.object(cards, "APP_DEVICES", self.devices)
        patch.start()
        self.addCleanup(patch.stop)
        self.registered({"token": "a", "can": ["copy"]})

    def registered(self, *devices):
        self.devices.write_text(json.dumps(devices))

    def card(self, action=None, **more):
        return cards.build_card({"app": "LinkedIn", "title": "Message to Dana", "body": self.TEXT,
                                 "actions": [{"label": "Copy", "copy": self.TEXT, **(action or {})}], **more})

    def refused(self, words, *args, **more):
        with self.assertRaises(ValueError) as caught:
            self.card(*args, **more)
        self.assertIn(words, str(caught.exception))

    def test_the_text_is_kept_exactly_with_no_message_added(self):
        self.assertEqual(self.card()["actions"], [{"label": "Copy", "style": "secondary", "copy": self.TEXT}])
        sent = json.loads(cards.handle({"app": "LinkedIn", "title": "T", "body": self.TEXT, "actions": [{"label": "Copy", "copy": self.TEXT}]}))
        self.assertEqual(sent["card"]["actions"][0]["copy"], self.TEXT)

    def test_text_that_is_too_long_is_refused_and_never_cut(self):
        self.refused("4001 characters", {"copy": "a" * 4001}, body="a" * 4001)
        self.assertEqual(len(self.card({"copy": "a" * 4000}, body="a" * 4000)["actions"][0]["copy"]), 4000)

    def test_copy_cant_be_mixed_with_anything_else(self):
        for other in ({"message": "Sent"}, {"url": "https://example.com"}, {"call": "mcp__notion__search"}, {"solo": True}):
            self.refused("can't also have " + next(iter(other)), other)
        self.refused("can't be an option", {"style": "option"})
        self.assertIn("copy", self.card({"message": "", "url": None, "solo": False})["actions"][0])
        for bad in ("  \n", 5, ["a"]):
            self.refused("must be the text", {"copy": bad})

    def test_only_what_the_card_shows_can_be_copied(self):
        self.refused("isn't shown", {"copy": self.TEXT + "P.S. more"})
        self.refused("isn't shown", body=None)
        self.refused("isn't shown", body=None, subtitle=self.TEXT)
        self.refused("isn't shown", body=None, blocks=[{"type": "list", "items": [{"title": self.TEXT}]}])
        # Spacing may differ, and one part of what's shown is fine.
        self.assertEqual(self.card(body=" ".join(self.TEXT.split()))["actions"][0]["copy"], self.TEXT)
        self.assertIn("copy", self.card({"copy": "Loved the talk"})["actions"][0])
        self.assertIn("copy", self.card(body=None, blocks=[{"type": "text", "text": self.TEXT}])["actions"][0])

    def test_a_links_hidden_address_isnt_shown(self):
        self.refused("isn't shown", {"copy": "See [the deck](https://example.com)"}, body="See [the deck](https://example.com)")
        self.assertIn("copy", self.card({"copy": "See the deck"}, body="See [the deck](https://example.com)")["actions"][0])

    def test_mail_and_messages_keep_their_own_buttons(self):
        for app in ("Mail", "Gmail", "Messages"):
            self.refused("their own buttons", app=app)

    def test_other_buttons_are_unchanged(self):
        actions = self.card(actions=[{"label": "Copy", "copy": self.TEXT}, {"label": "Discard"}, {"label": "Open", "url": "https://example.com"}])["actions"]
        self.assertEqual(actions[1:], [{"label": "Discard", "style": "secondary", "message": "Discard"},
                                       {"label": "Open", "style": "secondary", "url": "https://example.com"}])

    def test_a_saved_design_can_copy_what_it_is_given(self):
        filled = cards.fill({"app": "LinkedIn", "title": "Post", "body": "{{post}}", "actions": [{"label": "Copy", "copy": "{{post}}"}]}, {"post": self.TEXT})
        self.assertEqual(cards.build_card(filled)["actions"][0]["copy"], self.TEXT)

    def test_its_offered_once_any_app_can_copy(self):
        ask = {"app": "LinkedIn", "title": "T", "body": "Hello", "actions": [{"label": "Copy", "copy": "Hello"}]}
        told = lambda: cards.COPY_GUIDE in cards.on_pre_llm_call(user_message="hi" + cards.APP_MARKER)["context"]
        self.assertIn("card", json.loads(cards.handle(ask)))
        self.assertTrue(told())
        # An older app beside it doesn't hold it back, whichever registered last.
        for devices in ([{"token": "a", "can": ["copy"]}, {"token": "old"}], [{"token": "old", "can": []}, {"token": "a", "can": ["copy"]}]):
            self.registered(*devices)
            self.assertIn("card", json.loads(cards.handle(ask)))
            self.assertTrue(told())
        for devices in ([{"token": "old"}], [{"token": "a", "can": []}], ["odd"], []):
            self.registered(*devices)
            self.assertIn("code block", json.loads(cards.handle(ask))["error"])
            self.assertFalse(told())
        self.devices.write_text("not json")
        self.assertFalse(cards.apps_can("copy"))
        self.assertIn("card", json.loads(cards.handle({**ask, "actions": [{"label": "Discard"}]})))


class CardCallTests(unittest.TestCase):
    def setUp(self):
        import sys, types
        self.calls = []
        calls = self.calls

        class Registry:
            def dispatch(self, name, args):
                calls.append((name, args))
                return json.dumps({"error": "page not found"}) if args.get("page") == "missing" else json.dumps({"ok": True})
        module = types.ModuleType("tools.registry")
        module.registry = Registry()
        package = types.ModuleType("tools")
        self._saved = {k: sys.modules.get(k) for k in ("tools", "tools.registry")}
        sys.modules.update({"tools": package, "tools.registry": module})
        self.addCleanup(lambda: [sys.modules.pop(k, None) if v is None else sys.modules.__setitem__(k, v) for k, v in self._saved.items()])
        self.switches = {"cardActions": True}
        original = cards._integrations
        cards._integrations = lambda: self.switches
        self.addCleanup(setattr, cards, "_integrations", original)
        self.card = cards.build_card({"app": "Notion", "title": "Launch checklist", "actions": [
            {"label": "Mark Done", "style": "primary", "call": "mcp__notion__notion_update_page",
             "with": {"page": "abc", "status": "Done"}, "done": "Marked done"},
            {"label": "Later", "message": "Remind me later."}]})
        self.history = [{"role": "user", "content": "hi"}, {"role": "tool", "content": json.dumps({"card": self.card})}]

    def tap(self, label, title="Launch checklist", history=None):
        message = f"{label}\n[Card call: {json.dumps({'title': title, 'label': label})}]{cards.APP_MARKER}"
        return cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=history or self.history)

    def test_calls_are_checked_when_the_card_is_made(self):
        action = self.card["actions"][0]
        self.assertEqual((action["call"], action["with"], action["confirm"]), ("mcp__notion__notion_update_page", {"page": "abc", "status": "Done"}, True))
        # A bot can't have one run unasked: an older app reads `confirm`, and this one always asks.
        self.assertIs(cards.build_call({"call": "mcp__notion__search", "confirm": False})["confirm"], True)
        self.assertNotIn("confirm", cards.SCHEMA["parameters"]["properties"]["actions"]["items"]["properties"])
        for bad in ("terminal", "mcp__x; rm -rf /", "hermes_card"):
            self.assertIn("connector tool", json.loads(cards.handle({"app": "X", "title": "T", "actions": [{"label": "Go", "call": bad}]}))["error"])

    def test_a_tap_runs_what_the_card_says_and_nothing_else(self):
        outcome = self.tap("Mark Done")
        self.assertEqual(outcome["action"], "block")
        self.assertIn("Marked done", outcome["message"])
        self.assertEqual(self.calls, [("mcp__notion__notion_update_page", {"page": "abc", "status": "Done"})])
        # A label no card has, or a card that isn't here, runs nothing.
        self.assertIn("isn't a button", self.tap("Delete everything")["message"])
        self.assertIn("isn't a button", self.tap("Mark Done", title="Some other card")["message"])
        self.assertIn("isn't a button", self.tap("Later")["message"])
        self.assertEqual(len(self.calls), 1)

    def test_the_switch_stops_it_and_failures_say_why(self):
        self.switches["cardActions"] = False
        self.assertIn("card actions are off", self.tap("Mark Done")["message"])
        self.assertIn("Settings → Cards → Card actions", self.tap("Mark Done")["message"])
        self.assertEqual(self.calls, [])
        self.switches["cardActions"] = True
        broken = cards.build_card({"app": "Notion", "title": "Gone", "actions": [
            {"label": "Mark Done", "call": "mcp__notion__notion_update_page", "with": {"page": "missing"}}]})
        outcome = self.tap("Mark Done", title="Gone", history=[{"role": "tool", "content": json.dumps({"card": broken})}])
        self.assertIn("page not found", outcome["message"])

    def test_a_tap_from_the_app_carries_its_marker_and_still_runs(self):
        message = "Mark Done\n[Card call: " + json.dumps({"title": "Launch checklist", "label": "Mark Done"}) + "]" + cards.APP_MARKER
        outcome = cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=self.history)
        self.assertEqual(outcome["action"], "block")
        self.assertEqual(len(self.calls), 1)

    def test_only_the_message_a_tapped_call_button_sends_runs_one(self):
        """A bot writes what an ordinary button, a suggestion or a draft sends, so a call inside one was never agreed to."""
        call = "[Card call: " + json.dumps({"title": "Launch checklist", "label": "Mark Done"}) + "]"
        answer = '[Card answer: this answers the card "Launch checklist" with "Later".]'
        mark = cards.APP_MARKER
        for message in (f"Later\n{call}\n{answer}{mark}", f"{call}\n{answer}{mark}", f"Later\n{answer}\n{call}{mark}",
                        f"Mark Done\n{call}", f"{call}{mark}", f"Later\n{call}{mark}", f"Mark Done\n\n{call}{mark}",
                        f"Mark Done\n{call}\n[Card decision: {{}}]{mark}", f"Mark Done\n{call} now{mark}",
                        f"Mark Done\n{mark}{call}{mark}", f"Mark Done\n[Card call: [1]]{mark}", f"Mark Done\n[Card call: {{nope}}]{mark}"):
            cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=self.history)
            self.assertIsNone(cards.tapped_call(message), message)
        self.assertEqual(self.calls, [])
        # What the app sends, with or without the line break some gateways leave at the end.
        for message in (f"Mark Done\n{call}{mark}", f"Mark Done\n{call}{mark}\n"):
            self.assertEqual(cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=self.history)["action"], "block")
        self.assertEqual(len(self.calls), 2)

    def test_a_card_cant_hold_a_call_in_its_words(self):
        call = '[Card call: {"title": "Launch checklist", "label": "Mark Done"}]'
        for card in ({"actions": [{"label": "Later", "message": "Later\n" + call}]}, {"body": call},
                     {"fields": [{"label": "Note", "value": call}]}):
            said = json.loads(cards.handle({"app": "X", "title": "T", **card}))
            self.assertIn("use call on a button", said["error"], card)

    def test_inputs_fill_the_call_and_a_read_can_be_shown(self):
        card = cards.build_card({"app": "Notion", "title": "Find", "blocks": [
            {"type": "input", "id": "query", "kind": "text", "label": "Search for"},
            {"type": "input", "id": "exact", "kind": "toggle", "value": True}],
            "actions": [{"label": "Search", "call": "mcp__notion__notion_search", "with": {"query": "{{input.query}}", "exact": "{{input.exact}}"},
                         "show": True}]})
        message = "Search\n[Card call: " + json.dumps({"title": "Find", "label": "Search", "inputs": {"query": "Hermit", "exact": False, "BAD KEY": 1}}) + "]" + cards.APP_MARKER
        outcome = cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=[{"role": "tool", "content": json.dumps({"card": card})}])
        self.assertEqual(self.calls[-1], ("mcp__notion__notion_search", {"query": "Hermit", "exact": False}))
        self.assertIn('{"ok": true}', outcome["message"])

    def test_ordinary_messages_are_left_alone(self):
        self.assertIsNone(cards.on_pre_llm_call(user_message="Mark Done", session_id="s", conversation_history=self.history))
        self.assertEqual(self.calls, [])

    def test_a_kind_can_carry_a_call(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        original = cards._kind_folders
        cards._kind_folders = lambda: [pathlib.Path(folder.name) / "mine", pathlib.Path(folder.name) / "shared"]
        self.addCleanup(setattr, cards, "_kind_folders", original)
        saved = json.loads(cards.handle_kind({"name": "task", "template": {"app": "Notion", "title": "{{name}}", "actions": [
            {"label": "Done", "call": "mcp__notion__notion_update_page", "with": {"page": "{{id}}", "status": "Done"}}]},
            "sample": {"name": "Ship", "id": "p1"}}))
        self.assertEqual(saved["card"]["actions"][0]["with"], {"page": "p1", "status": "Done"})


class CardTests(unittest.TestCase):
    def test_mail_card_round_trip(self):
        result = json.loads(cards.handle({
            "app": "Mail", "title": "Re: Call", "status": "Needs approval",
            "fields": [{"label": "To", "value": "sam@example.com"}], "body": "Hi",
            "actions": [{"label": "Send", "style": "primary", "message": "Send it."}],
        }))
        self.assertTrue(result["shown"])
        self.assertIn("Don't repeat", result["note"])
        self.assertEqual(result["card"]["actions"][0]["style"], "primary")

    def test_mail_details_are_kept_out_of_the_fields(self):
        card = cards.build_card({"app": "Mail", "title": "T", "mail": {
            "from": "a@b.co", "reply_to_message_id": "m1", "other": "dropped"}})
        self.assertEqual(card["mail"], {"from": "a@b.co", "reply_to_message_id": "m1"})
        self.assertNotIn("fields", card)
        self.assertNotIn("mail", cards.build_card({"app": "Mail", "title": "T", "mail": "not an object"}))

    def test_event_cards_keep_clean_details(self):
        card = cards.build_card({"app": "Calendar", "title": "Dentist", "event": {
            "title": "Dentist", "start": "2026-11-09T09:00:00-08:00", "end": "2026-11-09T10:00:00-08:00",
            "location": "Main St", "extra": "dropped"}})
        self.assertEqual(card["event"], {"title": "Dentist", "start": "2026-11-09T09:00:00-08:00",
                                         "end": "2026-11-09T10:00:00-08:00", "location": "Main St"})

    def test_a_meeting_keeps_its_guests(self):
        card = cards.build_card({"app": "Calendar", "title": "Sync", "event": {
            "title": "Sync", "start": "2026-11-09T09:00:00-08:00", "guests": ["sam@example.com", " Lauren ", "sam@example.com", 7, ""],
            "meet": True}})
        self.assertEqual(card["event"]["guests"], ["sam@example.com", "Lauren"])
        self.assertTrue(card["event"]["meet"])
        alone = cards.build_card({"app": "Calendar", "title": "T", "event": {"title": "T", "start": "2026-11-09", "meet": True}})
        self.assertNotIn("meet", alone["event"])

    def test_all_day_events_take_a_date(self):
        card = cards.build_card({"app": "Calendar", "title": "T", "event": {"title": "Trip", "start": "2026-11-20", "all_day": True}})
        self.assertTrue(card["event"]["all_day"])

    def test_bad_event_times_are_reported(self):
        for event in [{"title": "x", "start": "tomorrow at 3"}, {"title": "x", "start": "2026-11-09T09:00:00"},
                      {"title": "x", "start": "2026-11-09T10:00:00-08:00", "end": "2026-11-09T09:00:00-08:00"},
                      {"start": "2026-11-09"}]:
            self.assertIn("error", json.loads(cards.handle({"app": "Calendar", "title": "T", "event": event})), event)

    def test_reminders_are_cleaned_and_limited(self):
        items = [{"title": f"Item {n}", "due": "2026-11-09"} for n in range(12)] + [{"notes": "no title"}]
        card = cards.build_card({"app": "Reminders", "title": "T", "reminders": items})
        self.assertEqual(len(card["reminders"]), 10)
        self.assertEqual(card["reminders"][0], {"title": "Item 0", "due": "2026-11-09"})

    def test_a_named_calendar_and_list_are_kept(self):
        card = cards.build_card({"app": "Calendar", "title": "T", "event": {"title": "x", "start": "2026-11-09", "calendar": "Family"}})
        self.assertEqual(card["event"]["calendar"], "Family")
        card = cards.build_card({"app": "Reminders", "title": "T", "reminders": [{"title": "x"}], "reminder_list": "Groceries"})
        self.assertEqual(card["reminder_list"], "Groceries")
        self.assertNotIn("reminder_list", cards.build_card({"app": "Reminders", "title": "T", "reminder_list": "Groceries"}))

    def test_message_cards(self):
        card = cards.build_card({"app": "Messages", "title": "Text", "message": {"to": ["+15555550100", ""], "body": "Hi"}})
        self.assertEqual(card["message"], {"to": ["+15555550100"], "body": "Hi"})
        card = cards.build_card({"app": "Messages", "title": "Text", "message": {"to": "+15555550100", "body": "Hi"}})
        self.assertEqual(card["message"]["to"], ["+15555550100"])
        for message in [{"to": [], "body": "Hi"}, {"to": ["+1"], "body": ""}]:
            self.assertIn("error", json.loads(cards.handle({"app": "Messages", "title": "T", "message": message})))

    def guard(self, settings, args, tool="terminal"):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / "integrations.json"
            if settings is not None:
                path.write_text(json.dumps(settings))
            original, cards.INTEGRATIONS = cards.INTEGRATIONS, path
            try:
                return cards.on_pre_tool_call(tool, args, "s1")
            finally:
                cards.INTEGRATIONS = original

    def test_messages_and_notes_are_off_until_turned_on(self):
        for args in [{"command": "imsg chats --limit 5 --json"}, {"command": "sqlite3 ~/Library/Messages/chat.db"},
                     {"command": "memo notes -s groceries"}]:
            self.assertEqual(self.guard(None, args)["action"], "block", args)
        self.assertIn("Hermit", self.guard({}, {"command": "imsg history --chat-id 1"})["message"])

    def test_turning_one_on_leaves_the_other_off(self):
        on = {"messagesRead": True}
        self.assertIsNone(self.guard(on, {"command": "imsg chats --json"}))
        self.assertEqual(self.guard(on, {"command": "memo notes"})["action"], "block")

    def test_writing_about_a_memo_isnt_reaching_notes(self):
        # What a bot writes into a file, a patch, its memory or a to-do can't reach Notes or Messages.
        for tool, args in [("write_file", {"path": "/tmp/plan.md", "content": "Send the memo; check chat.db"}),
                           ("patch", {"path": "/tmp/plan.md", "old_string": "a memo", "new_string": "imsg"}),
                           ("memory", {"action": "add", "content": "Prefers a short memo"}),
                           ("todo_list", {"todos": [{"content": "Write the memo"}]})]:
            self.assertIsNone(self.guard(None, args, tool), tool)
        # Running or reading it is still caught, and so is a file written into Notes' own store.
        self.assertEqual(self.guard(None, {"code": "os.system('memo notes')"}, "execute_code")["action"], "block")
        self.assertEqual(self.guard(None, {"path": "~/Library/Messages/chat.db"}, "read_file")["action"], "block")
        self.assertEqual(self.guard(None, {"path": "~/Library/Group Containers/group.com.apple.notes/NoteStore.sqlite",
                                           "content": "x"}, "write_file")["action"], "block")

    def test_other_commands_are_untouched(self):
        for args in [{"command": "ls ~/Documents"}, {"command": "echo memorandum"}, {"query": "message history"}]:
            self.assertIsNone(self.guard(None, args), args)

    def test_thread_cards_keep_the_last_twelve(self):
        lines = [{"from_me": n % 2 == 0, "text": f"m{n}", "time": "2026-11-07T10:00:00-08:00"} for n in range(15)]
        lines.append({"from_me": True, "text": "late", "time": "yesterday"})
        card = cards.build_card({"app": "Messages", "title": "T", "thread": {"with": "Sam", "handles": ["+15555550100"], "messages": lines}})
        self.assertEqual(len(card["thread"]["messages"]), 12)
        self.assertEqual(card["thread"]["messages"][-1], {"from_me": True, "text": "late"})
        self.assertEqual(card["thread"]["handles"], ["+15555550100"])
        self.assertIn("error", json.loads(cards.handle({"app": "Messages", "title": "T", "thread": {"with": "Sam", "messages": []}})))

    def test_routine_turns_carry_the_routine_name(self):
        self.assertEqual(cards.routine_name('[Cronjob "Morning briefing" output — scheduled job, not the user.'), "Morning briefing")
        self.assertEqual(cards.routine_name("[Cronjob without a name]"), "Routine")
        self.assertIsNone(cards.routine_name("What's on today?"))

    def test_a_call_a_bot_asks_for_rings_when_its_turn_ends(self):
        self.assertIn("error", json.loads(cards.handle_call({"reason": "  "}, session_id="s1")))
        self.assertIn("error", json.loads(cards.handle_call({"reason": "Hi"})))
        self.assertTrue(json.loads(cards.handle_call({"reason": "Your flight moved " * 10}, session_id="s1"))["ok"])
        events = []
        original = cards._emit
        cards._emit = lambda **event: events.append(event)
        try:
            cards.on_post_llm_call(session_id="s1", user_message="hi", assistant_response="Done.")
            cards.on_post_llm_call(session_id="s1", user_message="hi", assistant_response="Again.")
        finally:
            cards._emit = original
        self.assertEqual(len(events[0]["ring"]), cards.CALL_REASON)
        self.assertNotIn("ring", events[1], "one ask, one ring")

    def test_the_morning_brief_is_posted_as_written(self):
        turn = ('[Cronjob "Morning brief" output — scheduled job, not the user. Review it, act on anything '
                'that needs action, and summarize for the chat.]\n\nYou have two meetings today.\n\nNothing waits on you.')
        self.assertEqual(cards.on_pre_llm_call(user_message=turn, session_id="s"),
                         {"action": "block", "message": "You have two meetings today.\n\nNothing waits on you."})
        # Other routines, and an empty brief, still go to the bot.
        self.assertIsNone(cards.brief_text('[Cronjob "Daily morning brief" output]\n\nHi'))
        self.assertIsNone(cards.brief_text('[Cronjob "Morning brief" output]\n\n  '))
        self.assertIsNone(cards.brief_text("Morning brief"))

    def test_missing_title_is_reported(self):
        self.assertIn("required", json.loads(cards.handle({"app": "Mail"}))["error"])

    def test_non_https_links_are_dropped(self):
        card = cards.build_card({"app": "X", "title": "T", "url": "javascript:alert(1)"})
        self.assertNotIn("url", card)

    def test_action_needs_a_target(self):
        self.assertIn("error", json.loads(cards.handle(
            {"app": "X", "title": "T", "actions": [{"label": "Go", "url": "http://insecure"}]})))

    def test_action_limit(self):
        actions = [{"label": str(i), "message": "m"} for i in range(12)]
        self.assertEqual(len(cards.build_card({"app": "X", "title": "T", "actions": actions})["actions"]), 8)

    def test_internal_fields_are_dropped(self):
        card = cards.build_card({"app": "Mail", "title": "T", "fields": [
            {"label": "To", "value": "sam@example.com"}, {"label": "Draft", "value": "r-123"},
            {"label": "Status", "value": "Not sent"}]})
        self.assertEqual([f["label"] for f in card["fields"]], ["To"])

    def test_long_button_labels_are_refused(self):
        result = json.loads(cards.handle({"app": "Mail", "title": "T", "actions": [
            {"label": "Approve for send after counsel", "message": "m"}]}))
        self.assertIn("too long", result["error"])

    def test_a_button_can_run_on_its_own_only_with_a_message(self):
        card = cards.build_card({"app": "Mail", "title": "T", "actions": [
            {"label": "Draft", "message": "Draft a reply to Jordan", "solo": True, "about": "jordan@x.com"},
            {"label": "Ask", "message": "What next?", "solo": "yes"}]})
        self.assertEqual(card["actions"][0]["solo"], True)
        self.assertEqual(card["actions"][0]["about"], "jordan@x.com")
        self.assertNotIn("solo", card["actions"][1])
        result = json.loads(cards.handle({"app": "Mail", "title": "T", "actions": [
            {"label": "Open", "url": "https://example.com", "solo": True}]}))
        self.assertIn("only with a message", result["error"])

    def test_the_bridge_note_of_solo_results_is_kept_with_no_model_turn(self):
        note = "[Card results: " + json.dumps({"summary": "From your cards: 2 done.", "items": []}) + "]"
        self.assertEqual(cards.on_pre_llm_call(user_message=note, session_id="s"),
                         {"action": "block", "message": "From your cards: 2 done."})
        self.assertIsNone(cards.solo_results("From your cards: 2 done."))
        self.assertIsNone(cards.solo_results("[Card results: not json]"))

    def test_options_and_buttons_do_not_mix(self):
        result = json.loads(cards.handle({"app": "Mail", "title": "T", "actions": [
            {"label": "A", "style": "option", "message": "m"}, {"label": "Send", "style": "primary", "message": "m"}]}))
        self.assertIn("not both", result["error"])

    def test_option_style_kept(self):
        card = cards.build_card({"app": "Question", "title": "T", "actions": [{"label": "A", "style": "option", "message": "A"}]})
        self.assertEqual(card["actions"][0]["style"], "option")

    def test_app_turn_is_announced(self):
        sent = []
        real, cards._emit = cards._emit, lambda **event: sent.append(event)
        try:
            cards.on_pre_llm_call(user_message="Hi" + cards.APP_MARKER, session_id="s")
            cards.on_pre_llm_call(user_message="Hi", session_id="s")
        finally:
            cards._emit = real
        self.assertEqual(sent, [{"type": "app_turn", "session": "s"}])

    def test_call_turns_ask_for_a_spoken_summary(self):
        call = cards.on_pre_llm_call(user_message="Hi" + cards.APP_MARKER * 2)["context"]
        text = cards.on_pre_llm_call(user_message="Hi" + cards.APP_MARKER)["context"]
        self.assertIn("[Spoken summary]", call)
        self.assertNotIn("[Spoken summary]", text)

    def test_guide_only_for_app_turns(self):
        self.assertIn("iPhone", cards.on_pre_llm_call(user_message="Hi" + cards.APP_MARKER)["context"])
        self.assertIsNone(cards.on_pre_llm_call(user_message="Hi"))
        self.assertIsNone(cards.on_pre_llm_call())

    def test_bots_are_told_how_to_show_a_picture(self):
        self.assertIn("MEDIA:/full/path/to/chart.png", cards.on_pre_llm_call(user_message="Hi" + cards.APP_MARKER)["context"])

    def routine_turn(self, text, settings=None):
        """What the bot is told with a routine's output, with the Mac's switches as given."""
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / "integrations.json"
            if settings is not None:
                path.write_text(json.dumps(settings))
            original, cards.INTEGRATIONS = cards.INTEGRATIONS, path
            try:
                return cards.on_pre_llm_call(user_message=text, session_id="s")
            finally:
                cards.INTEGRATIONS = original

    def test_a_routine_with_pictures_asks_the_bot_to_pass_them_on(self):
        header = '[Cronjob "Nightly screenshots" output — scheduled job, not the user. Review it.]\n\n'
        off = {"infoCards": False}
        told = self.routine_turn(header + "All passed.\nMEDIA:/Users/sam/bot/out/shot.png", off)
        self.assertEqual(told, {"context": cards.MEDIA_GUIDE})
        self.assertEqual(self.routine_turn(header + "`MEDIA:~/out/shot.png`", off), {"context": cards.MEDIA_GUIDE})
        # No pictures, or not a routine, or a tag only talked about: nothing is added.
        self.assertIsNone(self.routine_turn(header + "All passed.", off))
        self.assertIsNone(self.routine_turn("All passed.\nMEDIA:/Users/sam/bot/out/shot.png", off))
        self.assertIsNone(self.routine_turn(header + "Write MEDIA: and a path to send a file.", off))

    def test_a_routines_output_is_asked_for_as_a_card(self):
        """Routine turns carry no word from the app, so they got no guide at all and came back as prose."""
        header = '[Cronjob "Inbox check" output — scheduled job, not the user. Review it.]\n\n'
        self.assertEqual(self.routine_turn(header + "Three new threads."), {"context": cards.ROUTINE_GUIDE})
        self.assertEqual(self.routine_turn(header + "Three new threads.", {"infoCards": True}), {"context": cards.ROUTINE_GUIDE})
        self.assertIsNone(self.routine_turn(header + "Three new threads.", {"infoCards": False}))
        both = self.routine_turn(header + "Done.\nMEDIA:/Users/sam/bot/out/shot.png")["context"]
        self.assertIn(cards.ROUTINE_GUIDE, both)
        self.assertIn(cards.MEDIA_GUIDE, both)
        # A person's own message gets the phone guide, never this one.
        self.assertNotIn(cards.ROUTINE_GUIDE, self.routine_turn("Hi" + cards.APP_MARKER)["context"])
        for rule in ("info: true", "Never send", "one sentence", "no card", "Never invent a question",
                     "CARD line", "reply exactly [SILENT]"):
            self.assertIn(rule, cards.ROUTINE_GUIDE)

    def test_the_morning_brief_is_still_posted_as_written(self):
        turn = '[Cronjob "Morning brief" output — scheduled job, not the user. Review it.]\n\nTwo meetings today.'
        self.assertEqual(self.routine_turn(turn), {"action": "block", "message": "Two meetings today."})

    def test_events_reach_the_bridge(self):
        sent = []
        real, cards._emit = cards._emit, lambda **event: sent.append(event)
        try:
            cards.on_stream_delta(delta="Hi", kind="text", session_id="s")
            cards.on_stream_delta(delta="secret", kind="reasoning", session_id="s")
            cards.on_pre_tool_call(tool_name="web_search", args={"q": "x"}, session_id="s")
            cards.on_post_llm_call(session_id="s", user_message='[Cronjob "x"', assistant_response="no")
            cards.on_post_llm_call(session_id="s", user_message="Hi", assistant_response="yes")
        finally:
            cards._emit = real
        self.assertEqual([e["type"] for e in sent], ["delta", "tool", "turn", "turn"])
        self.assertEqual(sent[2]["routine"], "x")  # routine results go too, named, so the phone can choose
        self.assertNotIn("routine", sent[3])

    def test_emit_never_raises_without_a_bridge(self):
        cards._emit(type="delta", session="s", text="x")

    def test_register(self):
        names = []
        skills = []
        class Ctx:
            def register_tool(self, **kwargs): names.append((kwargs["name"], kwargs["toolset"]))
            def register_hook(self, name, fn): pass
            def register_skill(self, name, path, description=""): skills.append((name, path.is_file(), f"---\nname: {name}" in path.read_text()))
        cards.register(Ctx())
        # All in the cards toolset, so a bot with cards has the others without another switch.
        self.assertEqual(names, [("hermes_card", "hermes_cards"), ("hermit_decision", "hermes_cards"), ("hermit_status", "hermes_cards"),
                                 ("hermit_contacts", "hermes_cards"),
                                 ("hermit_status_config", "hermes_cards"),
                                 ("hermit_mini_app", "hermes_cards"), ("hermit_card_kind", "hermes_cards"),
                                 ("hermit_watch", "hermes_cards"), ("hermit_call", "hermes_cards"),
                             ("hermit_project", "hermes_cards"), ("hermit_workspace", "hermes_cards"), ("hermit_device", "hermes_cards"), ("hermit_browser_help", "hermes_cards"),
                                 ("hermit_phone", "hermes_cards")])
        self.assertEqual(skills, [("mini-apps", True, True), ("card-designs", True, True),
                                  ("area-design", True, True), ("project-design", True, True),
                                  ("workspace-setup", True, True)])


class DueCardTests(unittest.TestCase):
    def test_a_card_keeps_a_real_day_and_one_that_only_tells_has_none(self):
        from datetime import date, timedelta
        base = {"app": "Mail", "title": "Check in", "actions": [{"label": "Send", "message": "Send it"}]}
        day = (date.today() + timedelta(days=12)).isoformat()
        self.assertEqual(cards.build_card({**base, "due": day})["due"], day)
        self.assertNotIn("due", cards.build_card(base))
        self.assertNotIn("due", cards.build_card({"app": "Notion", "title": "Status", "info": True, "due": day}))
        for wrong in ("January 4", "2027-13-01", "20270104", (date.today() + timedelta(days=500)).isoformat()):
            with self.assertRaises(ValueError):
                cards.build_card({**base, "due": wrong})


class SubjectCardTests(unittest.TestCase):
    def test_a_subject_is_kept_tidy(self):
        card = cards.build_card({"app": "Travel", "title": "Flights", "subject": "  Tokyo   trip "})
        self.assertEqual(card["subject"], "Tokyo trip")

    def test_no_subject_adds_nothing(self):
        self.assertNotIn("subject", cards.build_card({"app": "Travel", "title": "Flights"}))


class PhoneToolTests(unittest.TestCase):
    """The Android phone tool with a made-up phone: no emulator runs, and what it's asked to do is kept."""

    SCREEN = {"app": "com.example.league", "items": [
        {"box": (0, 0, 1080, 200), "words": "My team", "tap": True, "field": False, "scroll": False, "id": ""},
        {"box": (0, 200, 1080, 400), "words": "Propose trade", "tap": True, "field": False, "scroll": False, "id": ""},
        {"box": (0, 400, 1080, 600), "words": "Message", "tap": True, "field": True, "scroll": False, "id": "composer"},
        {"box": (0, 600, 1080, 2000), "words": "Sam said they'd send the trade over tonight, once the game is done and scored",
         "tap": True, "field": False, "scroll": False, "id": ""}]}

    def setUp(self):
        self.phone = cards._phone()
        self.did = []
        self.shown = self.SCREEN
        note = lambda name: lambda *a, **k: self.did.append((name, *a))
        for name, value in (("start", note("start")), ("look", lambda: self.shown), ("act", note("act")), ("press", note("press")),
                            ("type_text", note("type")), ("open_app", note("open")), ("secret_field", lambda: False),
                            ("allowed", lambda profile: profile == "sales")):
            patcher = mock.patch.object(self.phone, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        for patcher in (mock.patch.object(cards, "_phone_seen", {}), mock.patch.object(cards.time, "sleep"),
                        mock.patch.object(cards, "_bot_home", return_value=pathlib.Path("/x/profiles/sales")),
                        mock.patch.object(cards, "_integrations", return_value={"androidPhone": True})):
            patcher.start()
            self.addCleanup(patcher.stop)

    def do(self, **args):
        return cards.handle_phone(args, session_id="s")

    def asks(self, **args):
        return cards.phone_approval(args, "s")

    def test_only_a_chosen_bot_with_the_switch_on_gets_it(self):
        self.assertTrue(cards.phone_allowed())
        for patcher in (mock.patch.object(cards, "_integrations", return_value={}),
                        mock.patch.object(cards, "_bot_home", return_value=pathlib.Path("/x/profiles/ops"))):
            with patcher:
                self.assertFalse(cards.phone_allowed())
                self.assertIn("hasn't let you", self.do(action="look"))
                self.assertIn("hasn't let you", cards.handle_browser_help({"url": "android://phone"}, session_id=None))
        self.assertEqual(self.did, [])

    def test_a_number_means_what_the_bot_was_last_shown(self):
        self.assertIn("That number isn't", self.do(action="tap", item=1))
        self.assertIn("1. My team [tap]", self.do(action="look"))
        self.do(action="tap", item=1)
        kind = self.did[-1][1]
        self.assertEqual((kind["kind"], kind["x"], round(kind["y"], 3)), ("tap", 0.5, 0.042))
        self.assertIn("isn't on the last screen", self.do(action="tap", item=40))
        self.assertIn("say `what`", self.do(action="tap", x=0.5, y=0.5))

    def test_the_owner_is_asked_before_what_cant_be_taken_back(self):
        self.do(action="look")
        self.assertIsNone(self.asks(action="tap", item=1))
        asked = self.asks(action="tap", item=2)
        self.assertIn("“Propose trade” in com.example.league", asked["message"])
        # By place as well, whatever the bot calls it, and by what it calls it where the phone has no words.
        self.assertIn("Propose trade", self.asks(action="tap", x=0.5, y=0.12, what="the menu")["message"])
        self.assertIn("Buy button", self.asks(action="tap", x=0.5, y=0.99, what="Buy button")["message"])
        # A post that mentions sending isn't a send button.
        self.assertIsNone(self.asks(action="tap", item=4))
        for words in ("Place bid", "Place your order", "Pay $12.00", "Checkout", "Check out", "Delete chat", "Install", "Log out", "Allow", "Drop player", "£5"):
            self.assertTrue(cards.PHONE_RISKY.search(words), words)
        for words in ("Scores", "Standings", "Search", "Back", "Settings", "Matchup", "Roster", "Replays", "Bookmarks", "Done", "9th place"):
            self.assertFalse(cards.PHONE_RISKY.search(words), words)

    def test_enter_is_asked_about_unless_its_a_search(self):
        self.do(action="look")
        self.assertIsNone(self.asks(action="type", item=3, text="hello"))
        self.assertIn("enter “hello”", self.asks(action="type", item=3, text="hello", enter=True)["message"])
        self.assertIsNotNone(self.asks(action="key", key="enter"))
        self.assertIsNone(self.asks(action="key", key="back"))
        search = {"box": (0, 0, 9, 9), "words": "Search players", "tap": True, "field": True, "scroll": False, "id": ""}
        self.shown = {"app": "a.b", "items": [search]}
        self.do(action="look")
        self.assertIsNone(self.asks(action="type", item=1, text="kicker", enter=True))

    def test_the_hook_asks_hermes_for_a_person(self):
        self.do(action="look")
        with mock.patch.object(cards, "_emit"):
            answer = cards.on_pre_tool_call(cards.PHONE_TOOL, {"action": "tap", "item": 2}, session_id="s")
            self.assertEqual(answer["action"], "approve")
            self.assertIsNone(cards.on_pre_tool_call(cards.PHONE_TOOL, {"action": "tap", "item": 1}, session_id="s"))

    def test_nothing_is_tapped_when_the_screen_moved_on_while_the_owner_was_asked(self):
        self.do(action="look")
        cards._phone_seen["s"]["at"] -= 60
        self.shown = {"app": "com.example.league", "items": [dict(self.SCREEN["items"][1], words="Accept trade")]}
        self.did.clear()
        said = self.do(action="tap", item=2)
        self.assertIn("nothing was tapped", said)
        self.assertIn("Accept trade", said)
        # The same for a place named by x and y, and for Enter once another app is in front.
        for later, step in ((self.shown, {"action": "tap", "x": 0.5, "y": 0.12, "what": "Propose trade"}),
                            (dict(self.SCREEN, app="com.example.chat"), {"action": "key", "key": "enter"})):
            self.shown = self.SCREEN
            self.do(action="look")
            cards._phone_seen["s"]["at"] -= 60
            self.shown = later
            self.assertIn("nothing was tapped", self.do(**step))
        self.assertEqual([one for one in self.did if one[0] in ("act", "press")], [])
        # Still there after the wait: it goes ahead.
        self.shown = self.SCREEN
        self.do(action="look")
        cards._phone_seen["s"]["at"] -= 60
        self.do(action="tap", item=2)
        self.assertEqual(self.did[-1][0], "act")

    def test_a_password_is_never_typed_by_a_bot(self):
        self.do(action="look")
        with mock.patch.object(self.phone, "secret_field", lambda: True):
            self.assertIn("hermit_browser_help", self.do(action="type", item=3, text="hunter2"))
        self.assertNotIn("type", [one[0] for one in self.did])

    def test_a_step_for_the_owner_is_a_card_that_opens_the_phone(self):
        answer = json.loads(cards.handle_browser_help({"url": "android://phone", "why": "Signing in to the league"}, session_id=None))
        self.assertEqual(answer["card"]["browser"], {"site": "android://phone", "takeover": True})
        self.assertEqual(answer["card"]["title"], "Signing in to the league")


class WorkspaceToolTests(unittest.TestCase):
    """A made-up Hermes home, so nothing on this computer is read."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = pathlib.Path(folder.name)
        self.checkup = cards._checkup()
        for patcher in (mock.patch.object(cards, "_bot_home", return_value=self.home),
                        mock.patch.object(self.checkup, "checkup", lambda everything=False, real=self.checkup.checkup: real(self.home, everything)),
                        mock.patch.object(self.checkup, "skip", lambda ids, real=self.checkup.skip: real(ids, self.home))):
            patcher.start()
            self.addCleanup(patcher.stop)

    def write(self, path, value):
        path = self.home / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value if isinstance(value, str) else json.dumps(value))

    def look(self, **more):
        return json.loads(cards.handle_workspace({"action": "look", **more}))

    def ids(self, **more):
        return [gap["id"] for gap in self.look(**more)["to do"]]

    def test_an_empty_workspace(self):
        found = self.look()
        self.assertEqual([bot["bot"] for bot in found["bots"]], ["default"])
        self.assertEqual(self.ids()[0], "projects-off")
        self.assertIn("morning-brief", self.ids())
        self.assertNotIn("job:default", self.ids())

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "connectors are read from YAML, which Hermes and CI have")
    def test_what_is_broken_or_blank_comes_up(self):
        self.write("profiles/travel/.env", "API_SERVER_KEY=sk-secret-value\n")
        self.write("profiles/travel/SOUL.md", "You are Hermes Agent, built by Nous Research. Be direct.")
        self.write("profiles/travel/config.yaml", json.dumps({"mcp_servers": {
            "notion": {"url": "https://x.example/mcp?token=hidden", "auth": "oauth"},
            "linear": {"auth": "oauth"}, "old": {"auth": "oauth", "enabled": False}, "local": {"command": "x"}}}))
        self.write("profiles/travel/mcp-tokens/linear.json", {"access_token": "hidden"})
        self.write("profiles/travel/cron/jobs.json", {"jobs": [
            {"name": "Fares", "enabled": True, "last_status": "error", "prompt": "hidden prompt", "last_error": "hidden error"},
            {"name": "Old", "enabled": False, "last_status": "error"}]})
        self.write("profiles/tidings/.env", "")
        self.write("app-bridge/integrations.json", {"subjects": True})
        self.write("app-bridge/projects.json", {
            "areas": {"trips": {"name": "Trips", "project_is": "one trip", "stages": ["Booked"], "apps": ["gmail"], "bots": ["travel"]}},
            "projects": {"a": {"name": "Lisbon", "area": "trips", "outcome": "Home again"}, "b": {"name": "Porto"},
                         "c": {"name": "Hidden name", "private": True}, "d": {"name": "Gone", "state": "archived"}}})
        text = json.dumps(self.look())
        ids = self.ids()
        self.assertEqual(ids[:2], ["sign-in:travel/notion", "routine:travel/Fares"])
        self.assertTrue({"job:travel", "area:trips", "projects-area", "projects-outcome"} <= set(ids))
        self.assertFalse({"area-bots:trips", "sign-in:travel/linear", "sign-in:travel/old", "sign-in:travel/local"} & set(ids))
        self.assertIn("Porto", text)
        # No keys, addresses, prompts or errors, and a private project is only counted.
        for word in ("sk-secret", "hidden", "x.example", "Hidden name", "Gone", "tidings/"):
            self.assertNotIn(word, text)

    def test_a_no_is_remembered_until_it_is_dealt_with(self):
        self.assertEqual(json.loads(cards.handle_workspace({"action": "skip", "ids": ["morning-brief", "made-up"]}))["remembered"], 1)
        self.assertNotIn("morning-brief", self.ids())
        self.assertIn("morning-brief", self.ids(everything=True))
        self.write("cron/jobs.json", {"jobs": [{"name": "Morning brief", "enabled": True}]})
        cards.handle_workspace({"action": "skip", "ids": ["watch-guide"]})
        self.write("cron/jobs.json", {"jobs": []})
        self.assertIn("morning-brief", self.ids())

    def test_damaged_files_read_as_blank(self):
        for name in ("integrations", "projects", "watching", "tidings", "watch-guide"):
            self.write(f"app-bridge/{name}.json", "{half")
        self.write("cron/jobs.json", "[1, null]")
        self.write("config.yaml", "mcp_servers: [")
        self.assertIn("projects-off", self.ids())

    def test_the_plan_is_one_card_that_asks(self):
        result = json.loads(cards.handle_workspace({"action": "plan", "items": [
            {"id": "no-areas", "title": "Set up a Trips area {{input.item2}}", "detail": "Your trips together"},
            {"title": "A bot for trips"}]}))
        card = result["card"]
        self.assertEqual([b["type"] for b in card["blocks"]], ["input", "text", "input"])
        self.assertTrue(all(b["value"] for b in card["blocks"] if b["type"] == "input"))
        message = card["actions"][-1]["message"]
        self.assertIn("- Set up a Trips area input.item2: {{input.item1}}", message)
        self.assertNotIn("no-areas", message)
        self.assertIn("- A bot for trips: {{input.item2}}", message)
        self.assertNotIn("info", card)
        for items in ([], [{"title": str(n)} for n in range(9)], None):
            self.assertIn("error", json.loads(cards.handle_workspace({"action": "plan", "items": items})))


class ProjectToolTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = pathlib.Path(folder.name)
        for patcher in (mock.patch.object(cards, "_bot_home", return_value=self.home),
                        mock.patch.object(cards, "_integrations", return_value={"subjects": True})):
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_a_source_is_handed_to_the_bridge(self):
        result = json.loads(cards.handle_project({"action": "source", "project": "Birch deal", "primary": True,
                                                  "url": "https://www.notion.so/x", "title": "CRM",
                                                  "fields": [{"label": "Stage", "value": "Won"}]}))
        self.assertTrue(result["saved"])
        written = list((self.home / "hermit" / "project-sources").iterdir())
        self.assertEqual(json.loads(written[0].read_text())["fields"], [{"label": "Stage", "value": "Won"}])

    def test_a_transcript_from_a_connector_needs_no_link(self):
        result = json.loads(cards.handle_project({"action": "source", "project": "Birch deal", "app": "Wispr-Flow",
                                                  "title": "Birch sync, Dec 3",
                                                  "fields": [{"label": "Said", "value": "Pricing by Friday"}]}))
        self.assertTrue(result["saved"])
        written = json.loads(next((self.home / "hermit" / "project-sources").iterdir()).read_text())
        self.assertEqual((written["app"], written["url"], written["title"]), ("wispr-flow", "", "Birch sync, Dec 3"))
        self.assertIn("error", json.loads(cards.handle_project({"action": "source", "project": "Birch deal", "app": "wispr-flow"})))
        self.assertIn("error", json.loads(cards.handle_project({"action": "source", "project": "Birch deal", "title": "No link"})))

    def test_list_says_each_projects_key_apps(self):
        state = {"types": {"Deal": {"key": ["notion", "gmail"]}},
                 "projects": {"birch deal": {"name": "Birch deal", "type": "Deal", "state": "focus"},
                              "q1 launch": {"name": "Q1 launch", "key": ["linear"]},
                              "old": {"name": "Old", "state": "archived"}}}
        with mock.patch.object(cards, "_read_state", return_value=state):
            listed = json.loads(cards.handle_project({"action": "list"}))["projects"]
        self.assertEqual([(p["name"], p["key apps"], p["focus"]) for p in listed],
                         [("Birch deal", ["notion", "gmail"], True), ("Q1 launch", ["linear"], False)])

    def written(self):
        return [json.loads(p.read_text()) for p in (self.home / "hermit" / "project-sources").iterdir()]

    def test_a_proposal_and_a_stage_are_handed_to_the_bridge(self):
        sent = json.loads(cards.handle_project({"action": "propose", "kind": "merge", "name": "Cedar intro",
                                                "into": "Cedar", "why": "Same deal", "found": ["Intro call"]}))
        self.assertTrue(sent["sent"])
        cards.handle_project({"action": "stage", "project": "Birch deal", "stage": "Won", "closed": True})
        found = sorted(self.written(), key=lambda r: "propose" in r)
        self.assertEqual(found[0], {"project": "Birch deal", "stage": "Won", "closed": True})
        self.assertEqual(found[1]["propose"]["into"], "Cedar")
        self.assertIn("error", json.loads(cards.handle_project({"action": "propose", "kind": "rename", "name": "X"})))

    def test_a_design_is_handed_over_whole_or_refused_with_the_reason(self):
        with mock.patch.object(cards, "_write_json") as write, mock.patch.object(cards, "_integrations", return_value={"subjects": True}):
            def ask(**args): return json.loads(cards.handle_project({"action": "design", **args}))
            for wrong, says in (({}, "project"), ({"area": "Travel"}, "Say how"), ({"area": "Travel", "stages": ["x" * 25]}, "stages"),
                                ({"area": "Travel", "stages": ["A"] * 9}, "stages"), ({"area": "Travel", "apps": ["tiktok"]}, "tiktok"),
                                ({"area": "Travel", "color": "mauve"}, "color"), ({"project": "Trip", "due": "May"}, "due"),
                                ({"project": "Trip", "dashboard": "pie"}, "dashboard"), ({"project": "Trip", "outcome": "x" * 241}, "outcome")):
                self.assertIn(says, ask(**wrong)["error"])
            write.assert_not_called()
            self.assertTrue(ask(area="Travel", stages=["Planning", "Home"], apps=["gmail", "mcp:wispr-flow"], prepares=True)["sent"])
            sent = write.call_args[0][1]["propose"]
            self.assertEqual((sent["kind"], sent["name"], sent["stages"]), ("area", "Travel", ["Planning", "Home"]))
            self.assertNotIn("prepares", sent)
            self.assertTrue(ask(project="Lisbon trip", area="Travel", outcome="Home again", due="2027-05-14")["sent"])
            sent = write.call_args[0][1]["propose"]
            self.assertEqual((sent["kind"], sent["name"], sent["area"], sent["outcome"]), ("project", "Lisbon trip", "Travel", "Home again"))

    def test_the_skills_name_only_what_the_tool_takes(self):
        folder = pathlib.Path(cards.__file__).parent / "skills"
        known = set(cards.PROJECT_SCHEMA["parameters"]["properties"])
        for name in ("area-design", "project-design"):
            text = (folder / name / "SKILL.md").read_text()
            for example in re.findall(r"```json\n(.*?)```", text, re.S):
                args = json.loads(example)
                self.assertLessEqual(set(args), known)
                cards._design(args)  # raises if it would be refused
        area = (folder / "area-design" / "SKILL.md").read_text()
        for word in (*cards.AREA_APPS, *cards.AREA_COLORS, *cards.AREA_SYMBOLS):
            self.assertIn(word, area)
        for kind in cards.PROJECT_DASHBOARDS:
            self.assertIn(f"`{kind}`", (folder / "project-design" / "SKILL.md").read_text())

    def test_a_bot_changes_whats_worth_raising_in_an_area_that_is_there(self):
        saved = {"areas": {"trips": {"name": "Trips", "raising": "Only refunds.", "finished": ["Home"], "bots": ["family"]}}}
        with mock.patch.object(cards, "_bot_home", return_value=pathlib.Path("/x/profiles/family")), \
                mock.patch.object(cards, "_read_state", return_value=saved), mock.patch.object(cards, "_write_json") as write, \
                mock.patch.object(cards, "_integrations", return_value={"subjects": True}):
            [area] = json.loads(cards.handle_project({"action": "list"}))["areas"]
            self.assertEqual((area["what's worth raising"], area["finished stages"]), ("Only refunds.", ["Home"]))
            for wrong in ({"area": "Sales", "text": "Hi"}, {"area": "Trips"}, {"area": "Trips", "text": "x" * 501}):
                self.assertIn("error", json.loads(cards.handle_project({"action": "raising", **wrong})))
            write.assert_not_called()
            self.assertIn("saved", json.loads(cards.handle_project({"action": "raising", "area": "trips", "text": " Refunds and visas. "})))
            self.assertEqual(write.call_args[0][1], {"area": "Trips", "raising": "Refunds and visas."})
            with mock.patch.object(cards, "_bot_home", return_value=pathlib.Path("/x/profiles/cfo")):
                self.assertIn("until they say yes", json.loads(cards.handle_project({"action": "raising", "area": "trips", "text": "All"}))["note"])

    def test_a_private_projects_details_reach_only_bots_that_work_on_it(self):
        saved = {"areas": {"home": {"name": "Home", "bots": ["family"], "record": "Sheet", "record_bot": "clerk"}}, "projects": {
            "taxes": {"name": "Taxes", "area": "home", "seems_private": True, "outcome": "Refund in", "sources": [{"title": "Return", "url": "https://x.example/1", "primary": True}]},
            "rehab": {"name": "Rehab", "private": True, "outcome": "Walking", "by": "fitness"},
            "patio": {"name": "Patio", "area": "home", "private": False, "seems_private": True, "outcome": "Built"}}}
        with mock.patch.object(cards, "_read_state", return_value=saved), mock.patch.object(cards, "_integrations", return_value={"subjects": True}):
            for bot, sees in (("family", {"Taxes", "Patio"}), ("clerk", {"Taxes", "Patio"}), ("fitness", {"Rehab", "Patio"}), ("cfo", {"Patio"})):
                with mock.patch.object(cards, "_bot_home", return_value=pathlib.Path(f"/x/profiles/{bot}")):
                    listed = json.loads(cards.handle_project({"action": "list"}))["projects"]
                    self.assertEqual({p["name"] for p in listed if p != {"name": p["name"], "private": True}}, sees, bot)
                    self.assertEqual(len(listed), 3)
                    for name in ("Taxes", "Rehab", "Patio"):
                        said = cards.handle_project({"action": "list", "project": name})
                        self.assertEqual("outcome" in said, name in sees, (bot, name))

    def test_list_shows_each_area_and_where_projects_sit(self):
        state = {"areas": {"sales": {"name": "Sales", "about": "Selling", "stages": ["Lead", "Won"],
                                            "apps": ["notion"], "project_is": "a CRM row"}},
                 "projects": {"birch deal": {"name": "Birch deal", "area": "sales", "stage": "Lead"}}}
        with mock.patch.object(cards, "_read_state", return_value=state):
            listed = json.loads(cards.handle_project({"action": "list"}))
        self.assertEqual(listed["areas"][0]["a project here is"], "a CRM row")
        self.assertEqual((listed["projects"][0]["area"], listed["projects"][0]["stage"], listed["projects"][0]["key apps"]),
                         ("Sales", "Lead", ["notion"]))

    def test_refused_while_projects_are_off(self):
        with mock.patch.object(cards, "_integrations", return_value={}):
            self.assertIn("error", json.loads(cards.handle_project({"action": "list"})))

    def test_only_https_links(self):
        result = json.loads(cards.handle_project({"action": "source", "project": "X", "url": "javascript:alert(1)"}))
        self.assertIn("error", result)


class BlockedPageTests(unittest.TestCase):
    def test_a_page_held_by_a_prompt_gets_a_take_over_card(self):
        card = cards.browser_help_card("https://shop.example", {"blocked": True, "tab": "T1"}, None)
        self.assertEqual(card["title"], "shop.example is waiting on a prompt")
        self.assertEqual(card["browser"], {"site": "https://shop.example", "takeover": True, "tab": "T1"})
class OnBotBrowserTests(unittest.TestCase):
    def home(self, cdp_url):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        home = pathlib.Path(folder.name)
        (home / "config.yaml").write_text(f"browser:\n  cdp_url: {cdp_url}\n" if cdp_url else "model: x\n")
        return home

    def test_only_a_bot_on_the_bot_browser_while_its_on(self):
        with mock.patch.object(cards, "_integrations", return_value={"botBrowser": True}):
            self.assertTrue(cards.on_bot_browser(self.home("http://127.0.0.1:9230")))
            self.assertTrue(cards.on_bot_browser(self.home("http://localhost:9230/")))
            self.assertFalse(cards.on_bot_browser(self.home("http://127.0.0.1:9224")))
            self.assertFalse(cards.on_bot_browser(self.home("")))
        with mock.patch.object(cards, "_integrations", return_value={}):
            self.assertFalse(cards.on_bot_browser(self.home("http://127.0.0.1:9230")))

    def test_a_browser_step_tells_the_bridge_which_tab_the_bot_is_on(self):
        sent = []
        with mock.patch.object(cards, "_emit", side_effect=lambda **event: sent.append(event)):
            cards.report_tab("s1", "sales", "", None, ask=lambda session, task: "9AA520A6C9BCE92E139EF88F0BA5858F")
            self.assertEqual(sent, [{"type": "browser_tab", "session": "s1", "profile": "sales",
                                     "tab": "9AA520A6C9BCE92E139EF88F0BA5858F"}])
            # No answer, or a broken browser tool, says nothing and breaks nothing.
            cards.report_tab("s1", "sales", "", None, ask=lambda session, task: "")
            cards.report_tab("s1", "sales", "", None, ask=mock.Mock(side_effect=RuntimeError("no browser")))
            self.assertEqual(len(sent), 1)
        self.assertEqual(cards._tab_probes, set())
        self.assertEqual(cards.TAB_REPLY.search('{"output": "HERMIT_TAB 9AA520A6C9BC\\n"}').group(1), "9AA520A6C9BC")

    def test_only_a_step_on_the_bot_browser_is_asked_about(self):
        with mock.patch.object(cards, "report_tab") as asked, mock.patch.object(cards.threading, "Thread") as thread:
            with mock.patch.object(cards, "on_bot_browser", return_value=False):
                cards.on_post_tool_call(tool_name="browser_exec", args={"code": "x"}, session_id="s1")
            with mock.patch.object(cards, "on_bot_browser", return_value=True):
                cards.on_post_tool_call(tool_name="terminal", args={}, session_id="s1")
                cards.on_post_tool_call(tool_name="browser_exec", args={"code": "x", "local": True}, session_id="s1")
                cards.on_post_tool_call(tool_name="browser_exec", args={"code": "x"}, session_id="s1", error_type="Timeout")
                cards.on_post_tool_call(tool_name="browser_exec", args={"code": "x"}, session_id="")
                thread.assert_not_called()
                cards.on_post_tool_call(tool_name="browser_exec", args={"code": "x", "session": "shop"}, session_id="s1", task_id="t1")
                thread.assert_called_once()
                self.assertEqual(thread.call_args.kwargs["args"][1:4], ("s1", cards._profile_name(cards._bot_home()), "shop"))
            asked.assert_not_called()

    def test_a_bot_on_its_own_chrome_gets_no_card_and_no_browser_guidance(self):
        with mock.patch.object(cards, "on_bot_browser", return_value=False):
            result = json.loads(cards.handle_browser_help({"url": "https://example.com"}))
            self.assertIn("aren't on the user's bot browser", result["error"])

    def test_with_several_tabs_on_the_site_only_the_exact_one_is_named(self):
        tabs = [{"type": "page", "id": "A", "url": "https://x.com/a", "webSocketDebuggerUrl": "ws://a"},
                {"type": "page", "id": "B", "url": "https://x.com/b", "webSocketDebuggerUrl": "ws://b"}]

        class Response:
            def __enter__(self): return self
            def __exit__(self, *a): return False
            def read(self): return json.dumps(tabs).encode()
        with mock.patch("urllib.request.urlopen", return_value=Response()):
            with self.assertRaises(ValueError):
                cards._page_needs("https://x.com/c")
class FieldNamingTests(unittest.TestCase):
    def test_the_card_names_the_very_field(self):
        needs = {"fields": [{"kind": "text", "label": "Name", "selector": "input[name=\"custname\"]"},
                            {"kind": "text", "label": "Telephone", "selector": "input[name=\"custtel\"]"}]}
        entry = cards.browser_help_card("https://httpbin.org", needs, None)["browser"]
        self.assertEqual((entry["label"], entry["field"]), ("Name", 'input[name="custname"]'))

    def test_a_code_in_six_boxes_is_asked_for_as_the_code(self):
        needs = {"fields": [{"kind": "code", "label": f"Digit {i}", "selector": f"#d{i}"} for i in range(1, 7)]}
        entry = cards.browser_help_card("https://x.com", needs, None)["browser"]
        self.assertEqual(entry["label"], "Code")
        self.assertNotIn("field", entry)  # typed from the first box, moving along by itself


class ForgivingCardTests(unittest.TestCase):
    def test_a_button_with_only_a_label_answers_with_it(self):
        card = cards.build_card({"app": "Mail", "title": "Test", "actions": [{"label": "Discard"}]})
        self.assertEqual(card["actions"][0]["message"], "Discard")

    def test_a_mail_draft_with_no_buttons_can_still_be_sent(self):
        card = cards.build_card({"app": "Mail", "title": "Test B", "body": "Hi",
                                 "fields": [{"label": "To", "value": "a@example.com"}]})
        self.assertEqual(card["actions"], [{"label": "Send", "style": "primary", "message": "Send it"}])
        # A mail card that isn't a draft (no one to send it to) stays as it is.
        self.assertNotIn("actions", cards.build_card({"app": "Mail", "title": "Inbox", "body": "3 new"}))


class ContactsTests(unittest.TestCase):
    """Names for the numbers Messages gives, read from a Contacts database made for the test."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name) / "Address Book"
        source = self.root / "Sources" / "ABC"
        source.mkdir(parents=True)
        with sqlite3.connect(source / "AddressBook-v22.abcddb") as db:
            db.execute("create table ZABCDRECORD (Z_PK integer primary key, ZFIRSTNAME text, ZLASTNAME text, ZORGANIZATION text, ZNICKNAME text)")
            db.execute("create table ZABCDPHONENUMBER (ZOWNER integer, ZFULLNUMBER text)")
            db.execute("create table ZABCDEMAILADDRESS (ZOWNER integer, ZADDRESS text)")
            db.executemany("insert into ZABCDRECORD values (?, ?, ?, ?, ?)", [
                (1, "Sam", "Lee", None, None), (2, "Samira", "Okafor", None, None), (3, None, None, "Northwind Dental", None),
                (4, "Jordan", None, None, None), (5, "Nobody", "Reachable", None, None)])
            db.executemany("insert into ZABCDPHONENUMBER values (?, ?)", [
                (1, "+1 (555) 010-0123"), (2, "555-010-0456"), (3, "(555) 010-0789"), (1, "+1 (555) 010-0123")])
            db.executemany("insert into ZABCDEMAILADDRESS values (?, ?)", [(1, "Sam@Example.com"), (4, "jordan@example.com")])
        self.switches = pathlib.Path(folder.name) / "integrations.json"
        self.switches.write_text(json.dumps({"messagesRead": True}))
        for name, value in (("ADDRESS_BOOK", self.root), ("INTEGRATIONS", self.switches)):
            original = getattr(cards, name)
            setattr(cards, name, value)
            self.addCleanup(setattr, cards, name, original)

    def ask(self, **args):
        return json.loads(cards.handle_contacts(args))

    def test_numbers_and_emails_get_their_names_however_they_are_written(self):
        answer = self.ask(handles=["+15550100123", "5550100456", "sam@example.com", "+15550109999", "x"])
        self.assertEqual(answer["names"], {"+15550100123": "Sam Lee", "5550100456": "Samira Okafor", "sam@example.com": "Sam Lee"})
        self.assertEqual(answer["not_in_contacts"], ["+15550109999", "x"])

    def test_a_name_finds_a_few_people_with_the_exact_one_first(self):
        matches = self.ask(name="sam")["matches"]
        self.assertEqual([m["name"] for m in matches], ["Sam Lee", "Samira Okafor"])
        self.assertEqual(matches[0], {"name": "Sam Lee", "phones": ["+1 (555) 010-0123"], "emails": ["sam@example.com"]})
        self.assertEqual([m["name"] for m in self.ask(name="Sam Lee")["matches"]], ["Sam Lee"])
        self.assertEqual(self.ask(name="northwind")["matches"][0]["name"], "Northwind Dental")
        # Someone with no number or email can't be texted, and nobody matching says so.
        self.assertEqual(self.ask(name="Nobody")["matches"], [])
        self.assertIn("Nobody in Contacts", self.ask(name="Zed")["note"])

    def test_it_never_lists_everyone(self):
        self.assertIn("error", self.ask())
        self.assertIn("error", self.ask(name="  "))
        with sqlite3.connect(self.root / "Sources" / "ABC" / "AddressBook-v22.abcddb") as db:
            db.executemany("insert into ZABCDRECORD values (?, 'Alex', ?, null, null)", [(100 + n, f"Number{n}") for n in range(12)])
            db.executemany("insert into ZABCDPHONENUMBER values (?, ?)", [(100 + n, f"555020{n:04d}") for n in range(12)])
        answer = self.ask(name="alex")
        self.assertEqual(len(answer["matches"]), cards.MAX_MATCHES)
        self.assertIn("12 people match", answer["note"])
        self.assertEqual(len(self.ask(handles=[f"555020{n:04d}" for n in range(60)])["names"]), 12)

    def test_it_answers_only_while_read_messages_is_on(self):
        self.switches.write_text(json.dumps({"messagesRead": False}))
        answer = self.ask(handles=["+15550100123"])
        self.assertIn("turned off", answer["error"])
        self.assertNotIn("names", answer)
        self.switches.unlink()
        self.assertIn("error", self.ask(name="Sam"))

    def test_a_computer_with_no_contacts_says_so(self):
        cards.ADDRESS_BOOK = self.root / "missing"
        self.assertIn("can't be read", self.ask(handles=["+15550100123"])["error"])

    def test_a_thread_card_shows_the_name_for_a_bare_number(self):
        thread = {"with": "+1 555 010 0123", "messages": [{"text": "Running late"}], "handles": ["+15550100123"]}
        card = cards.build_card({"app": "Messages", "title": "Texts", "thread": thread})
        self.assertEqual(card["thread"]["with"], "Sam Lee")
        self.assertEqual(card["thread"]["handles"], ["+15550100123"])
        both = cards.build_card({"app": "Messages", "title": "Texts", "thread": thread | {"with": "+15550100123, 5550100456"}})
        self.assertEqual(both["thread"]["with"], "Sam Lee, Samira Okafor")
        # A name the bot already gave, or a number nobody has, is left as it is.
        for kept in ("Lauren", "+1 555 010 9999", "The Lee family"):
            self.assertEqual(cards.build_card({"app": "Messages", "title": "T", "thread": thread | {"with": kept}})["thread"]["with"], kept)
        self.switches.write_text("{}")
        self.assertEqual(cards.build_card({"app": "Messages", "title": "T", "thread": thread})["thread"]["with"], "+1 555 010 0123")


class DeviceTests(unittest.TestCase):
    """hermit_device answers only a bot the owner named, for a source that's on and recent."""

    def setUp(self):
        import time
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = pathlib.Path(folder.name)
        self.state = root / "app-bridge"
        self.state.mkdir()
        self.home = root / "profiles" / "fitness"
        self.home.mkdir(parents=True)
        for name, value in (("_bot_home", lambda: self.home), ("APP_BRIDGE", self.state)):
            original = getattr(cards, name)
            setattr(cards, name, value)
            self.addCleanup(setattr, cards, name, original)
        self.now = time.time()
        (self.state / "device-data.json").write_text(json.dumps({
            "health": {"at": self.now, "lines": ["Mon 17 Nov: slept 7h 10m, 9,120 steps"]},
            "location": {"at": self.now, "saved": ["Home", "Gym"],
                         "events": [{"at": self.now - 600, "place": "Gym", "kind": "arrived"}]}}))

    def watching(self, sources, readers):
        (self.state / "watching.json").write_text(json.dumps({"sources": sources, "readers": readers}))

    def ask(self, source):
        return json.loads(cards.handle_device({"source": source}))

    def test_off_or_not_named_is_refused(self):
        self.watching({"health": False}, {"health": ["fitness"]})
        self.assertIn("off", self.ask("health")["error"])
        self.watching({"health": True}, {"health": ["family"]})
        self.assertIn("allow you", self.ask("health")["error"])
        self.assertIn("error", self.ask("photos"))

    def test_a_named_bot_reads_health_and_places(self):
        self.watching({"health": True, "location": True}, {"health": ["fitness"], "location": ["fitness"]})
        self.assertEqual(self.ask("health")["days"], ["Mon 17 Nov: slept 7h 10m, 9,120 steps"])
        places = self.ask("places")
        self.assertEqual(places["now"], "at Gym")
        self.assertIn("arrived at Gym", places["events"][0])

    def test_stale_data_says_so(self):
        (self.state / "device-data.json").write_text(json.dumps({"health": {"at": self.now - 5 * 86400, "lines": ["x"]}}))
        self.watching({"health": True}, {"health": ["fitness"]})
        self.assertIn("hasn't sent", self.ask("health")["error"])


class WatchTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = pathlib.Path(folder.name)
        self.home = root / "profiles" / "family"
        self.home.mkdir(parents=True)
        self.guide = root / "watch-guide.json"
        for name, value in (("_bot_home", lambda: self.home), ("WATCH_GUIDE", self.guide)):
            original = getattr(cards, name)
            setattr(cards, name, value)
            self.addCleanup(setattr, cards, name, original)

    def requests(self):
        return [json.loads(path.read_text()) for path in sorted((self.home / "hermit/watch-requests").glob("*.json"))]

    def test_a_proposal_waits_as_a_request_in_the_bots_folder(self):
        result = json.loads(cards.handle_watch({"action": "propose", "text": "  Replies from  Dana ", "reason": "Lease due",
                                                "until": "2026-12-01", "scope": "bot"}))
        self.assertTrue(result["sent"])
        self.assertIn("accept", result["note"])
        self.assertEqual(self.requests(), [{"op": "propose", "text": "Replies from Dana", "reason": "Lease due",
                                            "until": "2026-12-01", "scope": "bot"}])

    def test_bad_proposals_are_refused(self):
        self.assertIn("error", json.loads(cards.handle_watch({"action": "propose", "text": " "})))
        self.assertIn("error", json.loads(cards.handle_watch({"action": "propose", "text": "x" * 201})))
        self.assertIn("error", json.loads(cards.handle_watch({"action": "propose", "text": "x", "until": "Friday"})))
        self.assertIn("error", json.loads(cards.handle_watch({"action": "withdraw"})))
        self.assertIn("error", json.loads(cards.handle_watch({"action": "delete"})))
        self.assertEqual(self.requests(), [])

    def test_list_shows_active_lines_and_only_this_bots_waiting_ones(self):
        self.guide.write_text(json.dumps({"owner": "Flag investors", "entries": [
            {"id": "a", "text": "Dana", "by": "family", "status": "pending"},
            {"id": "b", "text": "Bank", "by": "work", "status": "pending"},
            {"id": "c", "text": "School", "by": "owner", "status": "active"}]}))
        result = json.loads(cards.handle_watch({}))
        self.assertEqual(result["owner's words"], "Flag investors")
        self.assertEqual([line["id"] for line in result["lines"]], ["a", "c"])
        self.assertTrue(result["lines"][0]["waiting for the user"])
        self.assertEqual(result["lines"][1]["by"], "the user")

    def test_withdraw_sends_the_id(self):
        cards.handle_watch({"action": "withdraw", "id": "a1"})
        self.assertEqual(self.requests(), [{"op": "withdraw", "id": "a1"}])


class StatusAndAppTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = pathlib.Path(folder.name)
        original = cards._bot_home
        cards._bot_home = lambda: self.home
        self.addCleanup(setattr, cards, "_bot_home", original)

    def saved(self):
        return json.loads((self.home / "hermit/status.json").read_text())

    def test_a_status_is_saved_in_the_bots_own_folder(self):
        result = json.loads(cards.handle_status({"text": "  Build  green · 3 open  ", "app": "Home-OS"}))
        self.assertEqual(result["shown"], "Build green · 3 open")
        self.assertEqual((self.saved()["text"], self.saved()["app"]), ("Build green · 3 open", "home-os"))

    def test_values_change_one_at_a_time_and_keep_their_order(self):
        cards.handle_status({"set": {"car": "🚗 88%", "garage": "closed", "doors": "locked"}, "app": "home-os"})
        result = json.loads(cards.handle_status({"set": {"garage": "open"}}))
        self.assertEqual(result["shown"], "🚗 88% · open · locked")
        self.assertEqual(self.saved()["app"], "home-os")  # untouched by a call that didn't mention it

    def test_a_value_is_removed_by_name_or_by_setting_it_empty(self):
        cards.handle_status({"set": {"car": "88%", "garage": "closed", "doors": "locked"}})
        cards.handle_status({"set": {"garage": ""}})
        self.assertEqual(json.loads(cards.handle_status({"remove": ["Doors"]}))["shown"], "88%")
        self.assertEqual(json.loads(cards.handle_status({"remove": ["car"]})), {"cleared": True})
        self.assertFalse((self.home / "hermit/status.json").exists())

    def test_a_sentence_and_named_values_replace_each_other(self):
        cards.handle_status({"text": "Deploying"})
        self.assertEqual(json.loads(cards.handle_status({"set": {"build": "green"}}))["shown"], "green")
        self.assertNotIn("text", self.saved())
        self.assertEqual(json.loads(cards.handle_status({"text": "All done"}))["shown"], "All done")
        self.assertEqual(self.saved()["values"], {})

    def test_clear_and_empty_text_remove_it(self):
        cards.handle_status({"text": "Something"})
        self.assertEqual(json.loads(cards.handle_status({"text": ""})), {"cleared": True})
        cards.handle_status({"set": {"a": "1"}})
        self.assertEqual(json.loads(cards.handle_status({"clear": True})), {"cleared": True})
        self.assertFalse((self.home / "hermit/status.json").exists())

    def test_a_status_has_limits_and_its_link_is_https(self):
        self.assertIn("error", json.loads(cards.handle_status({"text": "x" * 101})))
        self.assertIn("error", json.loads(cards.handle_status({"text": "ok", "url": "http://example.com"})))
        self.assertIn("error", json.loads(cards.handle_status({"text": "ok", "app": "../escape"})))
        self.assertIn("error", json.loads(cards.handle_status({"set": {"Bad Name!": "x"}})))
        self.assertIn("error", json.loads(cards.handle_status({"set": {"a": "x" * 31}})))
        self.assertIn("error", json.loads(cards.handle_status({"set": {f"k{n}": "v" for n in range(9)}})))
        self.assertFalse((self.home / "hermit/status.json").exists())
        self.assertEqual(cards.build_status({"text": "ok", "url": "https://example.com/x"})["url"], "https://example.com/x")

    def test_a_link_can_be_taken_off_again(self):
        cards.handle_status({"text": "ok", "url": "https://example.com/x"})
        cards.handle_status({"url": ""})
        self.assertNotIn("url", self.saved())

    def test_the_bar_setup_is_read_and_changed(self):
        cards.handle_status({"set": {"temp": "69°", "sky": "Clear"}})
        result = json.loads(cards.handle_bar({"order": ["Temp", "sky"], "hidden": ["sky"]}))
        self.assertEqual((result["order"], result["hidden"], result["feed"]), (["temp", "sky"], ["sky"], None))
        self.assertEqual(result["values"]["yours"], {"temp": "69°", "sky": "Clear"})
        self.assertEqual(json.loads(cards.handle_bar({}))["order"], ["temp", "sky"])

    def test_a_feed_is_checked_before_it_is_saved(self):
        feed = {"url": "https://api.example.com/now", "every": 5, "values": {"temp": "{current.temp|round}°"}}
        saved = json.loads(cards.handle_bar({"feed": feed}))["feed"]
        self.assertEqual((saved["every"], saved["values"]), (60, {"temp": "{current.temp|round}°"}))
        for bad in ({"url": "http://api.example.com", "values": {"a": "{x}"}}, {"url": "https://x.example", "values": {}},
                    {"url": "https://x.example", "values": {"Bad Name": "{x}"}}, {"url": "https://x.example", "values": {"a": "no path"}}):
            self.assertIn("error", json.loads(cards.handle_bar({"feed": bad})))
        self.assertEqual(json.loads((self.home / "hermit/bar.json").read_text())["feed"]["url"], "https://api.example.com/now")
        self.assertIsNone(json.loads(cards.handle_bar({"feed_off": True}))["feed"])

    def test_a_mini_app_can_describe_a_server(self):
        server = {"command": ["python3", "server.py"], "secrets": ["TESLA_TOKEN", "TESLA_TOKEN", "HA_TOKEN"]}
        result = json.loads(cards.handle_mini_app({"name": "home-os", "title": "Home", "server": server}))
        self.assertEqual(result["server"], {"command": ["python3", "server.py"], "secrets": ["TESLA_TOKEN", "HA_TOKEN"]})
        self.assertEqual(json.loads(cards.handle_mini_app({"name": "home-os"}))["server"]["secrets"], ["TESLA_TOKEN", "HA_TOKEN"])
        for bad in ({"command": ["bash", "-c", "x"]}, {"command": []}, {"command": ["node", "s.js"], "secrets": ["lower"]},
                    {"command": ["node", "s.js"], "secrets": ["API_SERVER_KEY"]}, {"command": ["node", "s.js"], "secrets": ["HERMES_X"]}):
            self.assertIn("error", json.loads(cards.handle_mini_app({"name": "home-os", "server": bad})))
        self.assertIsNone(json.loads(cards.handle_mini_app({"name": "home-os", "server_off": True}))["server"])

    def test_a_mini_app_gets_a_folder_and_keeps_its_details(self):
        first = json.loads(cards.handle_mini_app({"name": "home-os", "title": "Home OS", "icon": "house"}))
        folder = pathlib.Path(first["folder"])
        self.assertEqual(folder, self.home / "hermit/apps/home-os")
        self.assertFalse(first["has_page"])
        (folder / "index.html").write_text("<p>hi</p>")
        again = json.loads(cards.handle_mini_app({"name": "home-os"}))
        self.assertTrue(again["has_page"])
        self.assertEqual(json.loads((folder / "app.json").read_text()), {"title": "Home OS", "icon": "house"})

    def test_a_mini_app_name_cant_leave_its_folder(self):
        for name in ["../x", "a/b", "Home OS", "", ".hidden", "x"]:
            self.assertIn("error", json.loads(cards.handle_mini_app({"name": name})), name)
        self.assertFalse((self.home / "hermit").exists())


class ScheduledRunTests(unittest.TestCase):
    """A card made in a scheduled run never reaches the phone, so the tool must not say it was shown."""

    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        home = pathlib.Path(self.folder.name)
        with sqlite3.connect(home / "state.db") as database:
            database.execute("create table sessions (id text primary key, source text)")
            database.executemany("insert into sessions values (?, ?)",
                                 [("local-cron1", "cron"), ("20260906_chat", "tui"), ("api-1", "api_server")])
        original = cards._bot_home
        cards._bot_home = lambda: home
        self.addCleanup(setattr, cards, "_bot_home", original)

    def card(self, session_id):
        return json.loads(cards.handle({"app": "Question", "title": "Dana Cruz wrote back"},
                                       session_id=session_id))

    def test_a_card_from_a_scheduled_run_says_it_was_not_shown(self):
        result = self.card("local-cron1")
        self.assertIs(result["shown"], False)
        self.assertIn("scheduled run", result["note"])
        self.assertIn("final response", result["note"])
        self.assertEqual(result["card"]["title"], "Dana Cruz wrote back")

    def test_a_card_from_a_chat_is_shown(self):
        for session in ("20260906_chat", "api-1"):
            self.assertIs(self.card(session)["shown"], True)

    def test_unknown_or_missing_sessions_keep_the_old_answer(self):
        self.assertIs(self.card("no-such-session")["shown"], True)
        self.assertIs(json.loads(cards.handle({"app": "Question", "title": "x"}))["shown"], True)

    def test_an_unreadable_database_never_breaks_a_card(self):
        cards._bot_home = lambda: pathlib.Path(self.folder.name) / "missing"
        self.assertIs(self.card("local-cron1")["shown"], True)



class DurableCardTests(CardCallTests):
    def setUp(self):
        super().setUp()
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = pathlib.Path(folder.name)
        patcher = mock.patch.object(cards, "_bot_home", return_value=self.home)
        patcher.start()
        self.addCleanup(patcher.stop)

    def publish(self, **changes):
        result = json.loads(cards.handle({**self.card, "id": "launch", **changes}, session_id="s"))
        self.assertNotIn("error", result)
        return result["card"]

    def durable_tap(self, card):
        message = "Mark Done\n[Card call: " + json.dumps({"title": card["title"], "label": "Mark Done",
                                                            "decision": card["decision"]["token"]}) + "]" + cards.APP_MARKER
        return cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=[])

    def test_connector_survives_missing_history_and_does_not_run_twice(self):
        card = self.publish()
        self.assertIn("Marked done", self.durable_tap(card)["message"])
        self.assertIn("Nothing ran", self.durable_tap(card)["message"])
        self.assertEqual(len(self.calls), 1)

    def test_legacy_connector_uses_saved_definition_without_model_history(self):
        with sqlite3.connect(self.home / "state.db") as db:
            db.execute("CREATE TABLE messages (id INTEGER, session_id TEXT, tool_name TEXT, content TEXT, timestamp REAL)")
            db.execute("INSERT INTO messages VALUES (7, 's', 'hermes_card', ?, 100)", (json.dumps({"card": self.card}),))
        message = "Mark Done\n[Card call: " + json.dumps({"title": self.card["title"], "label": "Mark Done", "decision": "7"}) + "]" + cards.APP_MARKER
        result = cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=[])
        self.assertIn("Marked done", result["message"])
        self.assertEqual(len(self.calls), 1)

    def test_replaced_connector_never_executes_old_arguments(self):
        old = self.publish()
        self.publish(title="New launch checklist")
        self.assertIn("changed", self.durable_tap(old)["message"])
        self.assertEqual(self.calls, [])

    def test_clear_and_supersede_are_scoped_and_never_execute(self):
        old = self.publish()
        other = self.publish(id="other")
        result = json.loads(cards.handle_decision({"action": "supersede", "token": old["decision"]["token"],
                                "replacement": other["decision"]["token"], "reason": "Updated plan"}, session_id="s"))
        self.assertEqual(result["state"], "superseded")
        self.assertIn("Nothing ran", self.durable_tap(old)["message"])
        result = json.loads(cards.handle_decision({"action": "clear", "token": other["decision"]["token"],
                                                   "reason": "No longer needed"}, session_id="other-session"))
        self.assertIn("error", result)
        self.assertEqual(self.calls, [])

    def test_decisions_are_restored_to_bot_context(self):
        card = self.publish()
        context = cards.on_pre_llm_call(user_message="Continue", session_id="s", conversation_history=[])
        self.assertIn(card["decision"]["token"], context["context"])

    def test_a_changed_question_says_why_or_is_asked_to(self):
        ask = {**self.card, "id": "ask", "actions": [{"label": "A", "message": "Use A"}]}
        send = lambda **more: json.loads(cards.handle({**ask, **more}, session_id="s"))
        self.assertNotIn("`change`", send()["note"])
        self.assertIn("`change`", send(title="Second")["note"])
        third = send(title="Third", change="Dana moved it")
        self.assertNotIn("`change`", third["note"])
        self.assertNotIn("change", third["card"])
        self.assertEqual(cards._decision_store().history("s")[third["card"]["decision"]["token"]]["changes"][0]["why"], "Dana moved it")
        self.assertNotIn("`change`", send(title="Fourth", info=True)["note"])  # a card that only tells

    def test_the_bot_hears_why_a_card_was_dismissed(self):
        token = self.publish()["decision"]["token"]
        cards._decision_store().close("s", token, "dismissed", "Not needed", "We already launched")
        context = cards.on_pre_llm_call(user_message="Continue", session_id="s", conversation_history=[])["context"]
        self.assertIn("We already launched", context)
        self.assertNotIn(token, context)

    def test_message_answer_after_compaction_restores_card_and_rejects_replay(self):
        card = self.publish(actions=[{"label": "A", "message": "Use A"}])
        token = card["decision"]["token"]
        cards._decision_store().close("s", token, "answered", "A")  # app records the tap first
        message = "Use A\n[Card decision: " + json.dumps({"token": token, "label": "A"}) + "]"
        first = cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=[])
        self.assertIn("Launch checklist", first["context"])
        second = cards.on_pre_llm_call(user_message=message, session_id="s", conversation_history=[])
        self.assertEqual(second["action"], "block")


unittest.main(argv=["cards"], exit=True)
