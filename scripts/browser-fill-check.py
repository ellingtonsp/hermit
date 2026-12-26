#!/usr/bin/env python3
"""Checks that a card's password and two-factor code reach the right fields in the bot browser.

A fake sign-in site runs inside the sandbox, next to the bot browser: an email and password page, then a
six-digit code page, either one box or six boxes that move along as you type, and a captcha stand-in. The
script plays both sides: the bot types the email itself, then asks for help with `hermit_browser_help`, which
reads the page and makes the card; the owner's entry on that card goes in through the bridge's own
`browser_fill` at the card's site, naming no field, so the bridge has to find it. It then asks the site
whether each was right, and checks the things that must not happen: typing into a tab on another site, typing
when there's no field that fits, and the secret appearing in anything the bridge printed.

Needs the bot browser running (Integrations → Bot browser on, so the bridge starts it). Run with the Hermes venv,
as a bot that uses the bot browser (its home in HERMES_HOME):

    HERMES_HOME=~/.hermes/profiles/<bot> ~/.hermes/hermes-agent/venv/bin/python3 scripts/browser-fill-check.py
"""

import contextlib
import io
import json
import pathlib
import secrets
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "bridge"))
import hermes_app_bridge as bridge  # noqa: E402
import importlib.util  # noqa: E402

_spec = importlib.util.spec_from_file_location(
    "hermes_cards", pathlib.Path(__file__).resolve().parent.parent / "plugin" / "hermes-cards" / "__init__.py")
cards = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(cards)

CONTAINER = "hermes-sandbox"
PORT = 8766
SITE = f"http://localhost:{PORT}"
PYTHON = "/lsiopy/bin/python3"

# The fake site. It keeps only whether each answer was right, never the answers it was given.
SERVER = r'''
import json, os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PASSWORD, CODE = os.environ["FAKE_PASSWORD"], os.environ["FAKE_CODE"]
state = {"stage": "login", "password_ok": None, "code_ok": None, "mode": "single", "email_ok": None, "rightclick": False}

PAGE = "<!doctype html><html><head><meta name=viewport content='width=device-width'><title>%s</title></head><body>%s</body></html>"
LOGIN = """<h1>Sign in</h1><form method=post action=/login>
<input name=email type=email placeholder=Email autocomplete=username>
<input name=password type=password placeholder=Password autocomplete=current-password>
<button>Next</button></form>"""
# Two steps, as Google signs in: the username alone, then a page with the password box.
STEP1 = """<h1>Sign in</h1><form method=post action=/login2>
<input name=identifier type=text placeholder="Email or phone" autocomplete="username webauthn">
<input name=hiddenPassword type=password style="display:none"><button>Next</button></form>"""
STEP2 = """<h1>Welcome</h1><form method=post action=/password2>
<input type=email name=identifier style="display:none" value=owner@example.com>
<input name=Passwd type=password placeholder="Enter your password" autocomplete="current-password webauthn">
<button>Next</button></form>"""
POPUP = """<h1>Pop-up</h1><button id=b onclick="window.open('/done', 'w', 'width=400,height=500')">Open</button>"""
SINGLE = """<h1>Enter the code we sent</h1><form method=post action=/verify>
<input name=code autocomplete=one-time-code inputmode=numeric maxlength=6 placeholder=Code>
<button>Verify</button></form>"""
SPLIT = """<h1>Enter the code we sent</h1><form id=f method=post action=/verify><div>""" + "".join(
    f"<input class=d inputmode=numeric maxlength=1 size=1 aria-label='Digit {i + 1}'>" for i in range(6)) + """</div>
<input type=hidden name=code><button>Verify</button></form>
<script>
const boxes = [...document.querySelectorAll('.d')];
const send = () => { document.querySelector('[name=code]').value = boxes.map(b => b.value).join(''); };
boxes.forEach((box, i) => box.addEventListener('input', () => {
  if (box.value && i < boxes.length - 1) boxes[i + 1].focus();
  send();
}));
document.getElementById('f').addEventListener('submit', send);
</script>"""

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def page(self, title, body):
        data = (PAGE % (title, body)).encode()
        self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(data)))
        self.end_headers(); self.wfile.write(data)
    def go(self, where):
        self.send_response(303); self.send_header("Location", where); self.end_headers()
    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/state":
            data = json.dumps(state).encode()
            self.send_response(200); self.send_header("Content-Type", "application/json"); self.end_headers(); self.wfile.write(data)
        elif url.path == "/reset":
            state.update(stage="login", password_ok=None, code_ok=None, email_ok=None, rightclick=False,
                         mode=(parse_qs(url.query).get("mode") or ["single"])[0])
            self.go("/login")
        elif url.path == "/login": self.page("Sign in", LOGIN)
        elif url.path == "/login2": self.page("Sign in", STEP1)
        elif url.path == "/password2": self.page("Welcome", STEP2)
        elif url.path == "/popup": self.page("Pop-up", POPUP)
        elif url.path == "/verify": self.page("Verify", SPLIT if state["mode"] == "split" else SINGLE)
        elif url.path == "/done": self.page("Signed in", "<h1 id=h>Signed in</h1><p id=w>alpha bravo charlie</p>"
                                           "<script>document.addEventListener('contextmenu', e => { e.preventDefault(); fetch('/rightclick'); });</script>")
        elif url.path == "/rightclick":
            state["rightclick"] = True
            self.page("ok", "")
        elif url.path == "/captcha": self.page("Check", "<h1>Are you a person?</h1><div class=g-recaptcha data-sitekey=test></div>"
                                              "<input type=password placeholder=Password>")
        else: self.go("/login")
    def do_POST(self):
        fields = parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode())
        if self.path == "/login":
            state["password_ok"] = (fields.get("password") or [""])[0] == PASSWORD
            state["email_ok"] = (fields.get("email") or [""])[0] == "owner@example.com"
            state["stage"] = "verify" if state["password_ok"] else "login"
            self.go("/verify" if state["password_ok"] else "/login")
        elif self.path == "/login2":
            state["email_ok"] = (fields.get("identifier") or [""])[0] == "owner@example.com"
            self.go("/password2")
        elif self.path == "/password2":
            state["password_ok"] = (fields.get("Passwd") or [""])[0] == PASSWORD
            state["stage"] = "verify" if state["password_ok"] else "login"
            self.go("/verify" if state["password_ok"] else "/password2")
        elif self.path == "/verify":
            state["code_ok"] = (fields.get("code") or [""])[0] == CODE
            state["stage"] = "done" if state["code_ok"] else "verify"
            self.go("/done" if state["code_ok"] else "/verify")

ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
'''.replace("PORT)", f"{PORT})")


def sandbox(*args: str, stdin: str | None = None, env: dict | None = None, detach: bool = False) -> str:
    flags = ["-d"] if detach else (["-i"] if stdin is not None else [])
    for key, value in (env or {}).items():
        flags += ["-e", f"{key}={value}"]
    done = subprocess.run(["docker", "exec", *flags, CONTAINER, *args], input=stdin, capture_output=True, text=True)
    return done.stdout


def site(path: str) -> dict:
    out = sandbox(PYTHON, "-c", f"import urllib.request;print(urllib.request.urlopen('{SITE}{path}',timeout=5).read().decode())")
    return json.loads(out) if out.strip().startswith("{") else {}


def wait_for(stage: str, seconds: float = 10) -> dict:
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        state = site("/state")
        if state.get("stage") == stage:
            return state
        time.sleep(0.4)
    return site("/state")


def start_site(password: str, code: str) -> None:
    sandbox("sh", "-c", "pkill -f hermit-fake-signin.py; true")
    sandbox("sh", "-c", "cat > /tmp/hermit-fake-signin.py", stdin=SERVER)
    sandbox(PYTHON, "/tmp/hermit-fake-signin.py", env={"FAKE_PASSWORD": password, "FAKE_CODE": code}, detach=True)
    for _ in range(30):
        if site("/state"):
            return
        time.sleep(0.3)
    sys.exit("The fake sign-in site didn't start in the sandbox")


def page_title(tab: str) -> str:
    return next((t["title"] for t in bridge.browser_tabs() if t["id"] == tab), "")


def settle(tab: str, title: str, seconds: float = 8) -> bool:
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if page_title(tab) == title:
            time.sleep(0.3)
            return True
        time.sleep(0.3)
    return False


def main() -> int:
    try:
        bridge.browser_tabs()
    except bridge.BrowserError:
        sys.exit("The bot browser isn't running. Turn on Integrations → Bot browser, and the bridge starts it.")
    password = "pw-" + secrets.token_urlsafe(12)
    code = f"{secrets.randbelow(10**6):06d}"
    start_site(password, code)
    results: list[tuple[str, bool, str]] = []
    printed = io.StringIO()

    def check(name: str, ok: bool, detail: str = "") -> None:
        results.append((name, ok, detail))

    def ask(url: str) -> dict:
        """What the bot's hermit_browser_help tool returns for the page at `url`: the card the owner sees."""
        answer = json.loads(cards.handle_browser_help({"url": url, "why": "Signing in"}))
        return answer.get("card") or {"error": answer.get("error")}

    opened = []
    try:
        with contextlib.redirect_stdout(printed), contextlib.redirect_stderr(printed):
            for mode in ("single", "split"):
                tab = bridge.browser_open(f"{SITE}/reset?mode={mode}")["id"]
                opened.append(tab)
                check(f"{mode}: sign-in page loads", settle(tab, "Sign in"))
                view = bridge.browser_view(tab)
                # The bot's own step: it types the email, naming the field as its browser tools would.
                view.fill("owner@example.com", field="input[name=email]")
                # Stuck at the password, the bot asks for help; Hermit reads the page and makes the card.
                card = ask(f"{SITE}/login")
                entry = card.get("browser") or {}
                check(f"{mode}: the page asks for a password", entry.get("secret") is True and entry.get("label") == "Password",
                      json.dumps(entry))
                # The owner types on that card: it goes to the card's own site, no field named.
                bridge.browser_fill({**entry, "text": password})
                state = wait_for("verify")
                check(f"{mode}: password reaches the password box", state.get("password_ok") is True, str(state.get("stage")))
                settle(tab, "Verify")
                card = ask(f"{SITE}/verify")
                entry = card.get("browser") or {}
                check(f"{mode}: the page asks for a code", "secret" not in entry and not entry.get("takeover")
                      and card.get("title", "").startswith("The code"), card.get("title", ""))
                bridge.browser_fill({**entry, "text": code})
                state = wait_for("done")
                check(f"{mode}: code reaches the code box", state.get("code_ok") is True, str(state.get("stage")))
                done = ask(f"{SITE}/done").get("browser") or {}
                check(f"{mode}: nothing to type asks for a look", done.get("takeover") is True, json.dumps(done))

            # The live view's own tools, on the signed-in page of the last run.
            view = bridge.browser_view(opened[-1])
            view.call("Runtime.evaluate", expression="getSelection().selectAllChildren(document.getElementById('h'))")
            copied = (view.act({"kind": "copy"}) or {}).get("text")
            check("copy sends the page's selection", copied == "Signed in", repr(copied))
            frame = view.next_frame(0)
            view.act({"kind": "tap", "x": 0.1, "y": 0.5})
            words = view.call("Runtime.evaluate", returnByValue=True, expression=(
                "(() => { const r = document.getElementById('w').getBoundingClientRect();"
                " return [r.left + 5, r.top + r.height / 2, innerWidth, innerHeight]; })()"))["result"]["result"]["value"]
            at = {"x": words[0] / words[2], "y": words[1] / words[3]}
            view.size = (words[2], words[3])
            view.act({"kind": "tap", **at, "clicks": 1})
            view.act({"kind": "tap", **at, "clicks": 2})
            selected = view.call("Runtime.evaluate", expression="String(getSelection())", returnByValue=True)
            check("a double-click selects a word", selected["result"]["result"]["value"].strip() == "alpha",
                  repr(selected["result"]["result"]["value"]))
            view.act({"kind": "rightclick", **at})
            time.sleep(0.8)
            check("a two-finger tap reaches the page as a right-click", site("/state").get("rightclick") is True)

            # Signing in from the phone's password manager: username, then password and Enter, no fields named.
            tab = bridge.browser_open(f"{SITE}/reset?mode=single")["id"]
            opened.append(tab)
            settle(tab, "Sign in")
            # Paste goes into the field tapped, and says so; with nothing focused it says that instead.
            view = bridge.browser_view(tab)
            view.call("Runtime.evaluate", expression="document.querySelector('[name=email]').focus()")
            into = (view.act({"kind": "text", "text": "pasted", "paste": True}) or {}).get("into")
            value = view.evaluate("document.querySelector('[name=email]').value")
            check("a paste lands in the focused field and names it", into == "Email" and value == "pasted", f"{into!r} {value!r}")
            view.call("Runtime.evaluate", expression="document.querySelector('[name=email]').value = ''; document.activeElement.blur()")
            try:
                view.act({"kind": "text", "text": "pasted", "paste": True})
                check("a paste with no field tapped says so", False, "it typed")
            except bridge.BrowserError as error:
                check("a paste with no field tapped says so", "Tap a field" in str(error), str(error))
            bridge.browser_sign_in({"site": SITE, "tab": tab, "username": "owner@example.com", "password": password})
            state = wait_for("verify")
            check("a saved login fills the username and the password", state.get("email_ok") is True
                  and state.get("password_ok") is True, json.dumps(state))

            # Google's way: the username on one page, the password on the next.
            site("/reset")
            tab = bridge.browser_open(f"{SITE}/login2")["id"]
            opened.append(tab)
            settle(tab, "Sign in")
            bridge.browser_sign_in({"site": SITE, "tab": tab, "username": "owner@example.com", "password": password})
            state = wait_for("verify")
            check("a two-step sign-in waits for the password page", state.get("email_ok") is True
                  and state.get("password_ok") is True, json.dumps(state))

            # A login picked by name from Hermes's password manager (a stand-in here): the bridge lists what
            # fits the page, fills it, then enters its one-time code. The real reading, matching and refusals run.
            def vault(bot, action, fields=None):
                if action == "list":
                    return {"logins": [{"id": "t:1", "label": "Fake site", "username": "owner@example.com", "origins": [SITE], "source": "Test vault"},
                                       {"id": "t:2", "label": "Elsewhere", "username": "x", "origins": ["https://elsewhere.example"], "source": "Test vault"}],
                            "sources": ["Test vault"], "locked": []}
                origins = [SITE] if (fields or {}).get("id") == "t:1" else ["https://elsewhere.example"]
                return {"origins": origins, "username": "owner@example.com", "password": password, "code": code}
            real_ask, bridge.hermit_vault.ask = bridge.hermit_vault.ask, vault
            bridge.hermit_vault.kept.clear()
            try:
                site("/reset")
                tab = bridge.browser_open(f"{SITE}/login2")["id"]
                opened.append(tab)
                settle(tab, "Sign in")
                offered = bridge.browser_logins(tab, None)
                check("a page is offered only the logins saved for it", [l["id"] for l in offered["logins"]] == ["t:1"]
                      and not any("password" in l for l in offered["logins"]), json.dumps(offered))
                try:
                    bridge.browser_login({"site": SITE, "tab": tab, "id": "t:2"})
                    check("refuses a login saved for another site", False, "it typed")
                except bridge.BrowserError as error:
                    check("refuses a login saved for another site", "another site" in str(error), str(error))
                bridge.browser_login({"site": SITE, "tab": tab, "id": "t:1"})
                state = wait_for("verify")
                check("a login from the password manager signs in", state.get("email_ok") is True
                      and state.get("password_ok") is True, json.dumps(state))
                settle(tab, "Verify")
                bridge.browser_login({"site": SITE, "tab": tab, "id": "t:1", "code": True})
                state = wait_for("done")
                check("its one-time code passes the next step", state.get("code_ok") is True, json.dumps(state))
            finally:
                bridge.hermit_vault.ask = real_ask
                bridge.hermit_vault.kept.clear()

            # A pop-up opened from a tab says which tab opened it, so the live view can follow it.
            tab = bridge.browser_open(f"{SITE}/popup")["id"]
            opened.append(tab)
            settle(tab, "Pop-up")
            view = bridge.browser_view(tab)
            box = view.evaluate("(() => { const r = document.getElementById('b').getBoundingClientRect();"
                                " return [r.left + r.width / 2, r.top + r.height / 2, innerWidth, innerHeight]; })()")
            view.size = (box[2], box[3])
            before = {t["id"] for t in bridge.browser_tabs()}
            view.act({"kind": "tap", "x": box[0] / box[2], "y": box[1] / box[3]})
            popup = None
            for _ in range(20):
                popup = next((t for t in bridge.browser_tabs() if t["id"] not in before), None)
                if popup:
                    break
                time.sleep(0.3)
            if popup:
                opened.append(popup["id"])
            check("a pop-up says which tab opened it", bool(popup) and popup.get("opener") == tab, json.dumps(popup))

            tab = bridge.browser_open(f"{SITE}/captcha")["id"]
            opened.append(tab)
            settle(tab, "Check")
            captcha = ask(f"{SITE}/captcha").get("browser") or {}
            check("a captcha asks the owner to take over", captcha.get("takeover") is True, json.dumps(captcha))

            # What must not happen.
            # The captcha tab has a password box on the same site; a card for the first tab must not reach it.
            try:
                bridge.browser_fill({"site": SITE, "tab": "0" * 32, "text": password, "secret": True})
                check("refuses a tab that isn't on the card's site", False, "it typed")
            except bridge.BrowserError as error:
                check("refuses a tab that isn't on the card's site", True, str(error))
            try:
                bridge.browser_fill({"site": "http://localhost:9999", "text": password, "secret": True})
                check("refuses a site with no tab open", False, "it typed")
            except bridge.BrowserError as error:
                check("refuses a site with no tab open", True, str(error))
            try:
                bridge.browser_fill({"site": SITE, "tab": opened[0], "text": password, "secret": True})
                check("refuses a page with no password box", False, "it typed")
            except bridge.BrowserError as error:
                check("refuses a page with no password box", True, str(error))
    finally:
        for tab in opened:
            with contextlib.suppress(Exception):
                bridge.browser_json(f"/json/close/{tab}")
        sandbox("sh", "-c", "pkill -f hermit-fake-signin.py; rm -f /tmp/hermit-fake-signin.py; true")

    leaked = password in printed.getvalue() or code in printed.getvalue()
    check("the secret appears in nothing the bridge printed", not leaked)
    width = max(len(name) for name, _, _ in results)
    for name, ok, detail in results:
        print(f"{'pass' if ok else 'FAIL'}  {name.ljust(width)}  {detail if not ok or 'refuses' in name else ''}".rstrip())
    failed = sum(not ok for _, ok, _ in results)
    print(f"\n{len(results) - failed} of {len(results)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
