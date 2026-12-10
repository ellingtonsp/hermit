#!/usr/bin/env python3
"""A pretend OIDC sign-in proxy in front of a Hermes server, for trying Hermit's proxy sign-in.

Two small servers, standard library only:

  - an OpenID Connect provider on localhost:8663 (discovery, authorization code with PKCE, token,
    userinfo, published keys), with one user, demo / hermit, and RS256 ID tokens (HS256 with the client
    secret if the cryptography package is missing);
  - a proxy on 127.0.0.1:8662 that sends anyone without a session through that provider, then forwards
    everything, streams included, to the real server. Like a real proxy, it tells the server who signed
    in: X-Forwarded-Email, the ID token as X-Forwarded-Id-Token, and with --secret the
    X-Hermit-Proxy-Secret header Hermit's bridge checks before believing a plain header.

The provider and the proxy are on different host names on purpose, as they would be in real life.

  --style oauth2-proxy  (default) a request asking for JSON gets a bare 401, the way oauth2-proxy answers
                        API calls; anything else is redirected to sign in
  --style redirect      every request without a session is redirected, the way Authelia, Authentik and
                        Pomerium do

To pair with no code, have the bridge trust it (`hermes hermit setup --proxy-allow demo@example.com` with
--proxy-jwks <provider>/api/oidc/jwks --proxy-jwt-header X-Forwarded-Id-Token, or --proxy-email-header
X-Forwarded-Email and this script's --secret), and --bridge sends /app/pair/proxy to a bridge of your choice.

Point a debug build at it: HERMES_URL=http://127.0.0.1:8662 with a real profile key. Sign out at
http://127.0.0.1:8662/oauth2/sign_out. --session-minutes makes the session lapse sooner.
"""

import argparse
import base64
import hashlib
import hmac
import html
import http.server
import json
import os
import pathlib
import secrets
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

CLIENT_ID = "hermit-proxy"
CLIENT_SECRET = secrets.token_urlsafe(32)
COOKIE_KEY = secrets.token_bytes(32)
USER = {"sub": "demo-user-1", "preferred_username": "demo", "email": "demo@example.com", "name": "Demo Person"}
PASSWORD = "hermit"
SESSION_COOKIE = "_oauth2_proxy"
STATE_COOKIE = "_oauth2_proxy_csrf"
HOP = {"connection", "keep-alive", "proxy-authenticate", "proxy-authorization", "te", "trailers",
       "transfer-encoding", "upgrade", "host", "content-length", "accept-encoding"}

args = None
codes = {}          # authorization code -> what it was issued for
tokens = {}         # access token -> user
lock = threading.Lock()


def log(*parts):
    print(time.strftime("%H:%M:%S"), *parts, flush=True)


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def unb64(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


try:
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.primitives.asymmetric import padding, rsa
    SIGNING_KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
except ImportError:
    SIGNING_KEY = None
KEY_ID = secrets.token_hex(4)


def jwks() -> dict:
    if not SIGNING_KEY:
        return {"keys": []}
    numbers = SIGNING_KEY.public_key().public_numbers()
    raw = lambda n: n.to_bytes((n.bit_length() + 7) // 8, "big")
    return {"keys": [{"kty": "RSA", "use": "sig", "alg": "RS256", "kid": KEY_ID, "n": b64(raw(numbers.n)), "e": b64(raw(numbers.e))}]}


def jwt_encode(claims: dict, key: str) -> str:
    alg = "RS256" if SIGNING_KEY else "HS256"
    head = b64(json.dumps({"alg": alg, "typ": "JWT", "kid": KEY_ID}).encode())
    body = b64(json.dumps(claims).encode())
    if SIGNING_KEY:
        sig = SIGNING_KEY.sign(f"{head}.{body}".encode(), padding.PKCS1v15(), hashes.SHA256())
    else:
        sig = hmac.new(key.encode(), f"{head}.{body}".encode(), hashlib.sha256).digest()
    return f"{head}.{body}.{b64(sig)}"


def jwt_decode(token: str, key: str) -> dict:
    head, body, sig = token.split(".")
    signed = f"{head}.{body}".encode()
    if SIGNING_KEY:
        SIGNING_KEY.public_key().verify(unb64(sig), signed, padding.PKCS1v15(), hashes.SHA256())
    elif not hmac.compare_digest(hmac.new(key.encode(), signed, hashlib.sha256).digest(), unb64(sig)):
        raise ValueError("bad signature")
    return json.loads(unb64(body))


def seal(data: dict) -> str:
    raw = b64(json.dumps(data).encode())
    return raw + "." + b64(hmac.new(COOKIE_KEY, raw.encode(), hashlib.sha256).digest())


def unseal(value: str):
    try:
        raw, sig = value.rsplit(".", 1)
        if not hmac.compare_digest(unb64(sig), hmac.new(COOKIE_KEY, raw.encode(), hashlib.sha256).digest()):
            return None
        return json.loads(unb64(raw))
    except Exception:
        return None


class Base(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def cookies(self) -> dict:
        jar = {}
        for part in (self.headers.get("Cookie") or "").split(";"):
            if "=" in part:
                k, v = part.strip().split("=", 1)
                jar[k] = v
        return jar

    def body(self) -> bytes:
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n) if n else b""

    def form(self) -> dict:
        return {k: v[0] for k, v in urllib.parse.parse_qs(self.body().decode()).items()}

    def send(self, code, data=b"", ctype="text/plain; charset=utf-8", headers=()):
        if isinstance(data, str):
            data = data.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        for k, v in headers:
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def json(self, code, obj, headers=()):
        self.send(code, json.dumps(obj), "application/json", headers)

    def redirect(self, to, headers=()):
        self.send(302, b"", headers=[("Location", to), *headers])

    def page(self, title, inner, code=200):
        self.send(code, f"""<!doctype html><meta name=viewport content="width=device-width,initial-scale=1">
<title>{title}</title><style>body{{font:17px -apple-system,system-ui;margin:0;background:#f4f4f6;color:#111}}
main{{max-width:380px;margin:12vh auto;padding:28px;background:#fff;border-radius:18px;box-shadow:0 2px 20px #0001}}
input{{width:100%;box-sizing:border-box;font-size:17px;padding:12px;margin:6px 0 14px;border:1px solid #ccc;border-radius:10px}}
button{{width:100%;font-size:17px;padding:13px;border:0;border-radius:10px;background:#3a5bd9;color:#fff}}
small{{color:#777}} .err{{color:#c33}}</style><main>{inner}</main>""", "text/html; charset=utf-8")


class Provider(Base):
    """The identity provider: what Keycloak, Authentik or Google would be."""

    @property
    def issuer(self):
        return args.provider_url

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        q = {k: v[0] for k, v in urllib.parse.parse_qs(url.query).items()}
        if url.path == "/.well-known/openid-configuration":
            return self.json(200, {
                "issuer": self.issuer,
                "authorization_endpoint": self.issuer + "/api/oidc/authorize",
                "token_endpoint": self.issuer + "/api/oidc/token",
                "userinfo_endpoint": self.issuer + "/api/oidc/userinfo",
                "jwks_uri": self.issuer + "/api/oidc/jwks",
                "response_types_supported": ["code"],
                "subject_types_supported": ["public"],
                "id_token_signing_alg_values_supported": ["RS256" if SIGNING_KEY else "HS256"],
                "code_challenge_methods_supported": ["S256"],
                "token_endpoint_auth_methods_supported": ["client_secret_basic", "client_secret_post"],
                "scopes_supported": ["openid", "profile", "email"],
            })
        if url.path == "/api/oidc/jwks":
            return self.json(200, jwks())
        if url.path == "/api/oidc/userinfo":
            user = tokens.get((self.headers.get("Authorization") or "").removeprefix("Bearer "))
            return self.json(200, user) if user else self.json(401, {"error": "invalid_token"})
        if url.path == "/api/oidc/authorize":
            problem = self.check_authorize(q)
            if problem:
                return self.page("Error", f"<h2>Can't sign in</h2><p class=err>{html.escape(problem)}</p>", 400)
            return self.login_form(q)
        self.send(404, "not found")

    def do_POST(self):
        url = urllib.parse.urlsplit(self.path)
        f = self.form()
        if url.path == "/api/oidc/authorize":
            problem = self.check_authorize(f)
            if problem:
                return self.page("Error", f"<p class=err>{html.escape(problem)}</p>", 400)
            if f.get("username") != USER["preferred_username"] or f.get("password") != PASSWORD:
                log("idp   wrong password")
                return self.login_form(f, "That username and password don't match.")
            code = secrets.token_urlsafe(24)
            with lock:
                codes[code] = {"redirect_uri": f["redirect_uri"], "nonce": f.get("nonce"),
                               "challenge": f["code_challenge"], "expires": time.time() + 60}
            log("idp   signed in demo, issued a code")
            sep = "&" if "?" in f["redirect_uri"] else "?"
            return self.redirect(f["redirect_uri"] + sep + urllib.parse.urlencode({"code": code, "state": f.get("state", "")}))
        if url.path == "/api/oidc/token":
            return self.token(f)
        self.send(404, "not found")

    def check_authorize(self, q):
        if q.get("client_id") != CLIENT_ID:
            return "Unknown client."
        if q.get("redirect_uri") != args.proxy_url + "/oauth2/callback":
            return "That redirect address isn't registered."
        if q.get("response_type") != "code" or "openid" not in q.get("scope", "").split():
            return "Only the authorization code flow with the openid scope is supported."
        if q.get("code_challenge_method") != "S256" or not q.get("code_challenge"):
            return "PKCE with S256 is required."
        return None

    def login_form(self, q, error=""):
        keep = "".join(f"<input type=hidden name='{k}' value='{html.escape(q.get(k, ''), quote=True)}'>"
                       for k in ("client_id", "redirect_uri", "response_type", "scope", "state", "nonce",
                                 "code_challenge", "code_challenge_method"))
        note = f"<p class=err>{html.escape(error)}</p>" if error else ""
        self.page("Sign in", f"""<h2>Example Identity</h2><p><small>Signing in to Hermes through a test
OIDC provider. User <b>demo</b>, password <b>hermit</b>.</small></p>{note}
<form method=post action=/api/oidc/authorize>{keep}
<label>Username<input name=username autocomplete=username autocapitalize=none value=demo></label>
<label>Password<input name=password type=password autocomplete=current-password></label>
<button type=submit>Sign In</button></form>""")

    def token(self, f):
        client, secret = f.get("client_id"), f.get("client_secret")
        auth = self.headers.get("Authorization") or ""
        if auth.startswith("Basic "):
            client, _, secret = base64.b64decode(auth[6:]).decode().partition(":")
        if client != CLIENT_ID or not hmac.compare_digest(secret or "", CLIENT_SECRET):
            return self.json(401, {"error": "invalid_client"})
        with lock:
            grant = codes.pop(f.get("code", ""), None)
        if f.get("grant_type") != "authorization_code" or not grant or grant["expires"] < time.time():
            return self.json(400, {"error": "invalid_grant"})
        if f.get("redirect_uri") != grant["redirect_uri"]:
            return self.json(400, {"error": "invalid_grant", "error_description": "redirect_uri differs"})
        verifier = f.get("code_verifier", "")
        if b64(hashlib.sha256(verifier.encode()).digest()) != grant["challenge"]:
            return self.json(400, {"error": "invalid_grant", "error_description": "PKCE check failed"})
        now = int(time.time())
        claims = {"iss": self.issuer, "aud": CLIENT_ID, "iat": now, "exp": now + 300, **USER}
        if grant["nonce"]:
            claims["nonce"] = grant["nonce"]
        access = secrets.token_urlsafe(24)
        tokens[access] = USER
        log("idp   exchanged a code for tokens")
        self.json(200, {"access_token": access, "token_type": "Bearer", "expires_in": 300,
                        "id_token": jwt_encode(claims, CLIENT_SECRET)})


class Proxy(Base):
    """The gate in front of Hermes: what oauth2-proxy or Authelia would be."""

    protocol_version = "HTTP/1.0"   # each answer ends by closing, so streams pass through unbuffered

    def provider(self):
        return args.provider_url

    def callback(self):
        return args.proxy_url + "/oauth2/callback"

    def session(self):
        data = unseal(self.cookies().get(SESSION_COOKIE, ""))
        return data if data and data.get("until", 0) > time.time() else None

    def handle_any(self):
        url = urllib.parse.urlsplit(self.path)
        if url.path == "/oauth2/start":
            return self.start(urllib.parse.parse_qs(url.query).get("rd", ["/"])[0])
        if url.path == "/oauth2/callback":
            return self.complete(url)
        if url.path == "/oauth2/sign_out":
            log("proxy signed out")
            return self.redirect("/", [("Set-Cookie", f"{SESSION_COOKIE}=; Path=/; Max-Age=0")])
        who = self.session()
        if not who:
            wants_json = "application/json" in (self.headers.get("Accept") or "")
            if args.style == "oauth2-proxy" and wants_json:
                log(f"proxy 401   {self.command} {url.path} (no session, asked for JSON)")
                return self.json(401, {})
            log(f"proxy login {self.command} {url.path}")
            return self.start(self.path if self.command == "GET" else "/")
        if url.path.startswith("/app/pair/proxy") and args.bridge:
            return self.forward(who, args.bridge + url.path.removeprefix("/app"))
        if url.path == "/" and self.command == "GET":
            return self.page("Signed in", f"<h2>Signed in</h2><p>as {html.escape(who['user'])}. "
                                          "Hermit can reach your server now.</p><p><a href=/oauth2/sign_out>Sign out</a></p>")
        self.forward(who)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = do_HEAD = handle_any

    def start(self, back):
        state = secrets.token_urlsafe(16)
        nonce = secrets.token_urlsafe(16)
        verifier = secrets.token_urlsafe(48)
        challenge = b64(hashlib.sha256(verifier.encode()).digest())
        csrf = seal({"state": state, "nonce": nonce, "verifier": verifier, "rd": back if back.startswith("/") else "/",
                     "until": time.time() + 600})
        query = urllib.parse.urlencode({"client_id": CLIENT_ID, "redirect_uri": self.callback(), "response_type": "code",
                                        "scope": "openid profile email", "state": state, "nonce": nonce,
                                        "code_challenge": challenge, "code_challenge_method": "S256"})
        self.redirect(f"{self.provider()}/api/oidc/authorize?{query}",
                      [("Set-Cookie", f"{STATE_COOKIE}={csrf}; Path=/oauth2; Max-Age=600; HttpOnly; SameSite=Lax")])

    def complete(self, url):
        q = {k: v[0] for k, v in urllib.parse.parse_qs(url.query).items()}
        csrf = unseal(self.cookies().get(STATE_COOKIE, ""))
        if not csrf or csrf["until"] < time.time() or not hmac.compare_digest(csrf["state"], q.get("state", "")):
            log("proxy callback with a bad or missing state")
            return self.page("Error", "<p class=err>The sign-in expired or didn't start here. Try again.</p>", 403)
        form = urllib.parse.urlencode({"grant_type": "authorization_code", "code": q.get("code", ""),
                                       "redirect_uri": self.callback(), "code_verifier": csrf["verifier"]}).encode()
        req = urllib.request.Request(f"http://127.0.0.1:{args.idp_port}/api/oidc/token", data=form, method="POST")
        req.add_header("Authorization", "Basic " + base64.b64encode(f"{CLIENT_ID}:{CLIENT_SECRET}".encode()).decode())
        req.add_header("Content-Type", "application/x-www-form-urlencoded")
        try:
            answer = json.load(urllib.request.urlopen(req, timeout=10))
            claims = jwt_decode(answer["id_token"], CLIENT_SECRET)
            if claims["iss"] != self.provider() or claims["aud"] != CLIENT_ID or claims["exp"] < time.time():
                raise ValueError("claims don't check out")
            if claims.get("nonce") != csrf["nonce"]:
                raise ValueError("nonce differs")
        except Exception as e:
            log("proxy token exchange failed:", e)
            return self.page("Error", "<p class=err>Sign-in failed.</p>", 403)
        until = time.time() + args.session_minutes * 60
        cookie = seal({"user": claims["preferred_username"], "email": claims["email"], "until": until,
                       "id_token": answer["id_token"]})
        log(f"proxy signed in {claims['preferred_username']} for {args.session_minutes} min")
        self.redirect(csrf["rd"], [("Set-Cookie", f"{SESSION_COOKIE}={cookie}; Path=/; Max-Age={args.session_minutes * 60}; HttpOnly; SameSite=Lax"),
                                   ("Set-Cookie", f"{STATE_COOKIE}=; Path=/oauth2; Max-Age=0")])

    def forward(self, who, target=None):
        body = self.body() if self.command in ("POST", "PUT", "PATCH", "DELETE") else None
        req = urllib.request.Request(target or args.upstream + self.path, data=body, method=self.command)
        # What the proxy says about who signed in can't come from the client, as with any real proxy.
        vouches = {"x-forwarded-user", "x-forwarded-email", "x-forwarded-id-token", "x-hermit-proxy-secret"}
        for k, v in self.headers.items():
            if k.lower() not in HOP and k.lower() != "cookie" and k.lower() not in vouches:
                req.add_header(k, v)
        req.add_header("X-Forwarded-User", who["user"])
        req.add_header("X-Forwarded-Email", who["email"])
        if who.get("id_token"):
            req.add_header("X-Forwarded-Id-Token", who["id_token"])
        if args.secret:
            req.add_header("X-Hermit-Proxy-Secret", args.secret)
        try:
            r = urllib.request.urlopen(req, timeout=600)
        except urllib.error.HTTPError as e:
            r = e
        except Exception as e:
            log("proxy upstream failed:", e)
            return self.send(502, "upstream unreachable")
        log(f"proxy pass  {self.command} {urllib.parse.urlsplit(self.path).path} -> {r.status}")
        self.send_response(r.status)
        for k, v in r.headers.items():
            if k.lower() not in HOP:
                self.send_header(k, v)
        length = r.headers.get("Content-Length")
        if length:
            self.send_header("Content-Length", length)
        if args.sliding:
            # A sliding session, as many proxies keep: each pass renews the cookie for another full term.
            renewed = dict(who, until=time.time() + args.session_minutes * 60)
            self.send_header("Set-Cookie", f"{SESSION_COOKIE}={seal(renewed)}; Path=/; Max-Age={args.session_minutes * 60}; HttpOnly; SameSite=Lax")
        self.end_headers()
        try:
            while chunk := r.read1(65536):
                self.wfile.write(chunk)
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass


def local_setting(name):
    """A setting from the environment, or from local.env at the top of the repo (kept out of git)."""
    if value := os.getenv(name):
        return value
    path = pathlib.Path(__file__).resolve().parent.parent / "local.env"
    for line in path.read_text().splitlines() if path.exists() else []:
        key, _, value = line.partition("=")
        if key.strip() == name:
            return value.strip().strip('"')
    return None


def main():
    global args
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--upstream", default=local_setting("HERMES_BASE"),
                   help="your Hermes address; defaults to HERMES_BASE in local.env")
    p.add_argument("--port", type=int, default=8662)
    p.add_argument("--idp-port", type=int, default=8663)
    p.add_argument("--style", choices=["oauth2-proxy", "redirect"], default="oauth2-proxy")
    p.add_argument("--session-minutes", type=int, default=60)
    p.add_argument("--sliding", action="store_true", help="renew the session cookie on every request, as many proxies do")
    p.add_argument("--proxy-url", help="the proxy's address as the phone sees it, when it's served elsewhere")
    p.add_argument("--provider-url", help="the provider's address as the phone sees it")
    p.add_argument("--secret", help="sent as X-Hermit-Proxy-Secret, for a bridge that trusts a plain header")
    p.add_argument("--bridge", help="where /app/pair/proxy goes instead of the upstream, such as http://127.0.0.1:8660")
    args = p.parse_args()
    args.upstream = args.upstream.rstrip("/")
    args.proxy_url = (args.proxy_url or f"http://127.0.0.1:{args.port}").rstrip("/")
    args.provider_url = (args.provider_url or f"http://localhost:{args.idp_port}").rstrip("/")
    idp = http.server.ThreadingHTTPServer(("127.0.0.1", args.idp_port), Provider)
    threading.Thread(target=idp.serve_forever, daemon=True).start()
    log(f"provider {args.provider_url}  (demo / {PASSWORD})")
    log(f"proxy    {args.proxy_url} -> {args.upstream}  style {args.style}")
    try:
        http.server.ThreadingHTTPServer(("127.0.0.1", args.port), Proxy).serve_forever()
    except KeyboardInterrupt:
        sys.exit(0)


if __name__ == "__main__":
    main()
