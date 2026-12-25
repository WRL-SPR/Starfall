"""ChatGPT plan provider through OpenAI's own "Sign in with ChatGPT".

`chatgpt:` sends the planner's turns to the public Responses API with an OAuth
token the user granted to this app, as OpenAI documents for open-source apps
that run on the user's own computer:
https://developers.openai.com/siwc/token-sharing-open-source

- The user signs in on OpenAI's page in their own browser and allows the use
  of their plan there. This app never sees a password or a session cookie.
- The tokens are this app's own. They stay in one file on this computer that
  only the user can read, and go only to auth.openai.com and api.openai.com.
  They are never printed or logged.
- Requests start only from what this computer's user asks for.

`python -m freefall.providers.chatgpt_plan login|login status|logout|models` is what the app
runs. `codex:` (providers/chatgpt.py) is the older way through the Codex CLI.
"""

from __future__ import annotations

import asyncio
import base64
import contextlib
import hashlib
import hmac
import json
import os
import secrets
import subprocess
import sys
import tempfile
import time
import uuid
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlencode, urlsplit

import httpx

from ._http import client as pooled
from .base import ProviderError
from .openai_responses import OpenAIResponses, inputs

APP_NAME = "Starfall"
ISSUER = "https://auth.openai.com"
AUTHORIZE_URL = f"{ISSUER}/api/accounts/authorize"
TOKEN_URL = f"{ISSUER}/api/accounts/oauth/token"
REVOKE_URL = f"{ISSUER}/api/accounts/oauth/revoke"
JWKS_URL = f"{ISSUER}/.well-known/jwks.json"
API = "https://api.openai.com/v1"
USAGE_PAGE = "https://chatgpt.com/settings/usage"
NEW_CLIENT = "dynamic_agent_client"  # only to register; the callback returns the real id
PLAN_SCOPE = "chatgpt.tokens.use.direct"
SCOPES = f"openid profile email offline_access resource.invoke {PLAN_SCOPE}"
CALLBACK = "/auth/callback"
LOGIN_TIMEOUT_S = 170  # the app stops waiting at 180
REFRESH_EARLY_S = 300

# "default": good at reading screens and quick; else the account's first model.
PREFERRED_MODEL = "gpt-6.1-terra"

SIGN_IN_HINT = "Open Settings > Models and choose Continue with ChatGPT."
# The refresh token is of no more use: only a new sign-in helps.
DEAD_TOKEN = {
    "invalid_grant",
    "invalid_refresh_token",
    "token_expired",
    "refresh_token_expired",
    "refresh_token_invalidated",
    "refresh_token_reused",
}
ERRORS = {
    "subscription_sharing_usage_limit_exceeded": f"your ChatGPT plan's limit is reached. See {USAGE_PAGE}",
    "subscription_sharing_user_not_eligible": "this ChatGPT account or workspace cannot use its plan in other apps",
    "subscription_sharing_usage_unavailable": "ChatGPT could not check your plan's usage. Try again in a minute",
    "subscription_sharing_user_unavailable": "ChatGPT could not read your account. Try again in a minute",
}


class SignInError(ProviderError):
    """Signing in did not work; the message is safe to show. `exit` tells the app which way."""

    exit = 1


class PlanNotAllowed(SignInError):
    exit = 3


class OtherAccount(SignInError):
    exit = 4


# --- the file ---------------------------------------------------------------


def store_path() -> Path:
    return Path.home() / ".config" / "starfall" / "chatgpt.json"


def load() -> dict[str, Any]:
    try:
        data = json.loads(store_path().read_text(encoding="utf-8"))
    except (OSError, ValueError):
        data = {}
    if not isinstance(data, dict) or not isinstance(data.get("accounts"), dict):
        data = {"accounts": {}}
    return data


def save(data: dict[str, Any]) -> None:
    """Replace the file in one step; only the user can read it."""
    path = store_path()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".chatgpt-")  # mkstemp makes it 0600
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
        raise


@contextlib.contextmanager
def locked():
    """One process at a time: a refresh token works once, so two must not race."""
    path = store_path().with_suffix(".lock")
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        try:
            import fcntl

            fcntl.flock(fd, fcntl.LOCK_EX)
        except ImportError:  # Windows: the app does not run there
            pass
        yield
    finally:
        os.close(fd)


def active(data: dict[str, Any]) -> dict[str, Any] | None:
    rec = data["accounts"].get(data.get("active"))
    return rec if isinstance(rec, dict) else None


def host_id(data: dict[str, Any]) -> str:
    """This Mac's name towards OpenAI: random, made once, says nothing about it."""
    if not data.get("host_id"):
        data["host_id"] = f"urn:uuid:{uuid.uuid4()}"
    return data["host_id"]


def signed_in() -> dict[str, Any] | None:
    """The active account when it can plan: tokens and the plan permission."""
    rec = active(load())
    return rec if rec and rec.get("refresh_token") and PLAN_SCOPE in rec.get("scopes", []) else None


def _keep(rec: dict[str, Any], reply: dict[str, Any]) -> None:
    """Take over a token reply, everything of it together."""
    rec["access_token"] = reply["access_token"]
    rec["refresh_token"] = reply.get("refresh_token") or rec.get("refresh_token")
    rec["expires_at"] = time.time() + float(reply.get("expires_in") or 3600)
    if reply.get("scope"):
        rec["scopes"] = sorted(str(reply["scope"]).split())


def _forget_tokens(rec: dict[str, Any]) -> None:
    for k in ("access_token", "refresh_token", "expires_at"):
        rec.pop(k, None)


# --- talking to auth.openai.com ----------------------------------------------


def _http() -> httpx.Client:
    return httpx.Client(timeout=20, follow_redirects=False)


def _error_code(r: httpx.Response) -> str:
    try:
        err = r.json().get("error")
    except (ValueError, AttributeError):
        return ""
    code = err.get("code") or err.get("type") if isinstance(err, dict) else err
    return code if isinstance(code, str) and code.replace("_", "").isalnum() else ""


def _token_request(http: httpx.Client, form: dict[str, str]) -> dict[str, Any]:
    r = http.post(TOKEN_URL, data=form)
    if r.status_code != 200:
        code = _error_code(r)
        raise SignInError(f"OpenAI sign-in: {code or f'HTTP {r.status_code}'}", status=r.status_code)
    reply = r.json()
    if not isinstance(reply, dict) or not isinstance(reply.get("access_token"), str):
        raise SignInError("OpenAI sign-in: a reply without a token")
    return reply


def verify_id_token(token: str, client_id: str, nonce: str, http: httpx.Client) -> dict[str, Any]:
    """The claims of an ID token OpenAI signed for this app and this attempt."""
    import jwt

    try:
        kid = jwt.get_unverified_header(token).get("kid")
        keys = [k for k in jwt.PyJWKSet.from_dict(http.get(JWKS_URL).json()).keys if k.key_id == kid]
        if not keys:
            raise SignInError("OpenAI sign-in: unknown signing key")
        claims = jwt.decode(
            token,
            keys[0].key,
            algorithms=["RS256"],
            audience=client_id,
            issuer=ISSUER,
            leeway=30,
            options={"require": ["exp", "iat", "sub", "aud", "iss"]},
        )
    except (jwt.PyJWTError, ValueError) as exc:
        raise SignInError(f"OpenAI sign-in: the ID token is not valid ({type(exc).__name__})") from None
    if not hmac.compare_digest(str(claims.get("nonce", "")), nonce):
        raise SignInError("OpenAI sign-in: the ID token is for another attempt")
    return claims


def access_token() -> str:
    """A token that still works, renewed when it is about to end. Blocking."""
    rec = signed_in()
    if rec is None:
        raise ProviderError(f"ChatGPT is not signed in. {SIGN_IN_HINT}")
    if rec.get("access_token") and rec.get("expires_at", 0) - time.time() > REFRESH_EARLY_S:
        return rec["access_token"]
    with locked():
        data = load()  # another process may just have renewed it
        rec = active(data)
        if rec is None or not rec.get("refresh_token"):
            raise ProviderError(f"ChatGPT is not signed in. {SIGN_IN_HINT}")
        if rec.get("access_token") and rec.get("expires_at", 0) - time.time() > REFRESH_EARLY_S:
            return rec["access_token"]
        form = {
            "grant_type": "refresh_token",
            "client_id": rec["client_id"],
            "refresh_token": rec["refresh_token"],
            "resource": API,
        }
        try:
            with _http() as http:
                _keep(rec, _token_request(http, form))
        except SignInError as exc:
            if any(code in str(exc) for code in DEAD_TOKEN):
                _forget_tokens(rec)
                save(data)
                raise ProviderError(f"The ChatGPT sign-in has ended. {SIGN_IN_HINT}") from None
            raise
        save(data)
        return rec["access_token"]


# --- signing in and out -------------------------------------------------------

PAGE = (
    "<!doctype html><meta charset=utf-8><title>Starfall</title>"
    "<body style='font:17px -apple-system,sans-serif;text-align:center;padding-top:20vh'><p>{}</p>"
)


class _Callback(BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        url = urlsplit(self.path)
        got = {k: v[0] for k, v in parse_qs(url.query).items()}
        # Only the page this attempt opened knows `state`; anything else on
        # this Mac or on the web that calls the port changes nothing.
        ours = url.path == CALLBACK and hmac.compare_digest(got.get("state", ""), self.server.state)
        if ours:
            self.server.result = got
        if not ours:
            text = "Not found"
        elif "code" in got:
            text = "Starfall로 돌아가세요. 이 창은 닫아도 됩니다.<br>You can close this window and go back to Starfall."
        else:
            text = "로그인하지 않았습니다. 이 창은 닫아도 됩니다.<br>Not signed in. You can close this window."
        body = PAGE.format(text).encode()
        self.send_response(200 if ours else 404)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):  # the address holds the code
        pass


def _wait_for_callback(server: HTTPServer, deadline: float) -> dict[str, str]:
    while server.result is None:
        left = deadline - time.monotonic()
        if left <= 0:
            raise SignInError("sign-in took too long")
        server.timeout = min(left, 1)
        server.handle_request()
    return server.result


def open_page(url: str) -> None:
    if sys.platform == "darwin":
        subprocess.run(["/usr/bin/open", url], check=False, stdin=subprocess.DEVNULL)
    else:
        import webbrowser

        webbrowser.open(url)


def login(another: bool = False, show=open_page) -> dict[str, Any]:
    """Sign in on OpenAI's page. The last account is asked for again;
    `another` registers this app for a different one."""
    with locked():
        data = load()
        host = host_id(data)
        save(data)
    known = None if another else active(data)
    state, nonce, verifier = (secrets.token_urlsafe(48) for _ in range(3))
    server = HTTPServer(("127.0.0.1", 0), _Callback)
    server.state, server.result = state, None
    with contextlib.closing(server.socket):
        redirect = f"http://127.0.0.1:{server.server_address[1]}{CALLBACK}"
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
        query = {
            "client_id": known["client_id"] if known else NEW_CLIENT,
            "ext_agent_host_id": host,
            "response_type": "code",
            "redirect_uri": redirect,
            "scope": SCOPES,
            "resource": API,
            "state": state,
            "nonce": nonce,
            "code_challenge_method": "S256",
            "code_challenge": challenge,
        }
        if known is None:
            query["agent_name_hint"] = APP_NAME
        elif PLAN_SCOPE not in known.get("scopes", []):
            query["prompt"] = "consent"  # the plan was not allowed last time: ask for it again
        url = f"{AUTHORIZE_URL}?{urlencode(query)}"
        print(url, flush=True)  # the app offers it when no page opened
        show(url)
        got = _wait_for_callback(server, time.monotonic() + LOGIN_TIMEOUT_S)
    if "code" not in got:
        denied = got.get("error") == "access_denied"
        raise (
            PlanNotAllowed("not allowed on the ChatGPT page")
            if denied
            else SignInError("ChatGPT did not finish the sign-in")
        )
    if got.get("iss", ISSUER) != ISSUER:
        raise SignInError("the answer did not come from OpenAI")
    issued = got.get("client_id")
    if known:
        if issued and issued != known["client_id"]:
            raise SignInError("ChatGPT answered for another registration")
        issued = known["client_id"]
    elif not issued or issued == NEW_CLIENT:
        raise SignInError("ChatGPT did not finish registering Starfall")
    with _http() as http:
        reply = _token_request(
            http,
            {
                "grant_type": "authorization_code",
                "client_id": issued,
                "code": got["code"],
                "code_verifier": verifier,
                "redirect_uri": redirect,
                "resource": API,
            },
        )
        claims = verify_id_token(str(reply.get("id_token", "")), issued, nonce, http)
    if known and known.get("subject") != claims["sub"]:
        raise OtherAccount("that is a different ChatGPT account. Choose Use another account")
    rec = {"client_id": issued, "subject": claims["sub"], "email": claims.get("email"), "scopes": []}
    _keep(rec, reply)
    with locked():
        data = load()
        data["host_id"] = host
        data["accounts"][issued] = rec
        data["active"] = issued
        save(data)
    if PLAN_SCOPE not in rec["scopes"]:
        raise PlanNotAllowed("signed in, but the use of your ChatGPT plan was not allowed")
    return rec


def logout() -> bool:
    """End the sign-in at OpenAI, then drop the tokens. False when OpenAI did
    not confirm it. The registration stays, for the next sign-in."""
    with locked():
        data = load()
        rec = active(data)
        if rec is None:
            return True
        confirmed = not rec.get("refresh_token")
        for wait in (0, 1, 2):
            if confirmed:
                break
            time.sleep(wait)
            form = {
                "token": rec["refresh_token"],
                "token_type_hint": "refresh_token",
                "client_id": rec["client_id"],
            }
            try:
                with _http() as http:
                    r = http.post(REVOKE_URL, data=form)
            except httpx.HTTPError:
                continue
            confirmed = r.status_code == 200
            if r.status_code < 500:
                break
        _forget_tokens(rec)
        save(data)
        return confirmed


# --- the provider -------------------------------------------------------------


def listed_models(reply: Any) -> list[tuple[str, str]]:
    """(id, name) of the models OpenAI offers this account, in its order."""
    models = reply.get("models") if isinstance(reply, dict) else None
    return [
        (m["slug"], str(m.get("display_name") or m["slug"]))
        for m in models or []
        if isinstance(m, dict) and m.get("visibility") == "list" and isinstance(m.get("slug"), str) and m["slug"]
    ]


_models: dict[str, str] = {}  # client id -> the model "default" means there


class ChatGPTPlanProvider(OpenAIResponses):
    """Plans with the user's ChatGPT plan over the Responses API."""

    def __init__(self, model: str = "", *, effort: str = "low"):
        super().__init__("" if model in ("", "default") else model, base_url=API)
        self.name = f"chatgpt:{self.model or 'default'}"
        self.effort = effort

    def http(self):
        # Kept open between turns, so a turn does not wait for a new connection.
        return contextlib.nullcontext(pooled(API))

    async def key(self) -> str:
        return await asyncio.to_thread(access_token)

    async def _default(self) -> str:
        rec = signed_in() or {}
        client_id = rec.get("client_id", "")
        if client_id not in _models:
            async with self.http() as http:
                r = await http.get(f"{API}/models", headers={"Authorization": f"Bearer {await self.key()}"})
            if not r.is_success:
                raise self.refused(r.status_code, await r.aread())
            listed = [slug for slug, _ in listed_models(r.json())]
            if not listed:
                raise ProviderError("ChatGPT lists no model for this account")
            _models[client_id] = PREFERRED_MODEL if PREFERRED_MODEL in listed else listed[0]
        return _models[client_id]

    async def warm(self) -> None:
        """Renew the token and find the model before the first request. No
        planning request is sent."""
        if not self.model:
            await self._default()
        else:
            await self.key()

    async def body(self, messages, images, tools, max_tokens) -> dict[str, Any]:
        # This route refuses a system message and max_output_tokens.
        system = "\n\n".join(m.content for m in messages if m.role == "system")
        out: dict[str, Any] = {
            "model": self.model or await self._default(),
            "input": inputs([m for m in messages if m.role != "system"], images),
            "stream": True,
            "store": False,
        }
        if system:
            out["instructions"] = system
        if self.effort:
            out["reasoning"] = {"effort": self.effort}
        return out

    def refused(self, status: int, body: bytes, retry_after=None) -> ProviderError:
        err = super().refused(status, body, retry_after)
        for code, why in ERRORS.items():
            if code.encode() in body:
                # No status: "re-enter the key" is no help here.
                return ProviderError(f"ChatGPT: {why}")
        if status == 401:
            return ProviderError(f"ChatGPT did not accept the sign-in. {SIGN_IN_HINT}")
        return err

    def failed(self, kind: str, event: dict) -> ProviderError:
        # A plan limit can also arrive after the stream began.
        text = json.dumps(event)
        why = next((why for code, why in ERRORS.items() if code in text), None)
        return ProviderError(f"ChatGPT: {why}") if why else super().failed(kind, event)


def create(model: str, config: Any) -> ChatGPTPlanProvider:
    return ChatGPTPlanProvider(model, effort=getattr(config, "codex_effort", "low"))


# --- what the app runs ----------------------------------------------------------


def status_line() -> str:
    rec = signed_in()
    if rec:
        return "Logged in using ChatGPT" + (f"\n{rec['email']}" if rec.get("email") else "")
    return "Not logged in"


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    try:
        if args in (["login"], ["login", "--another"]):
            login(another=len(args) > 1)
        elif args == ["logout"]:
            if not logout():
                print(
                    "Signed out here. OpenAI did not confirm it: you can also disconnect Starfall in ChatGPT's settings."
                )
                return 2
        elif args == ["models"]:  # for the widget's menu: id, tab, name
            with _http() as http:
                r = http.get(f"{API}/models", headers={"Authorization": f"Bearer {access_token()}"})
            if r.status_code != 200:
                print(f"error: HTTP {r.status_code}")
                return 1
            print("\n".join(f"{slug}\t{' '.join(name.split())}" for slug, name in listed_models(r.json())))
            return 0
        elif args != ["login", "status"]:
            print("usage: chatgpt_plan login [--another | status] | logout | models")
            return 64
    except ProviderError as exc:
        print(f"error: {exc}")
        return getattr(exc, "exit", 1)
    except httpx.HTTPError as exc:
        print(f"error: no connection to OpenAI ({type(exc).__name__})")
        return 5
    print(status_line())
    return 0


if __name__ == "__main__":
    sys.exit(main())
