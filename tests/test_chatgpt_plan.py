"""Sign in with ChatGPT: OpenAI's documented flow for open-source apps, against a stand-in for its servers."""

import asyncio
import json
import stat
import sys
import threading
import time
from urllib.parse import parse_qs, urlencode, urlsplit

import httpx
import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa

from freefall.providers import chatgpt_plan as cp
from freefall.providers import get_provider
from freefall.providers.base import Message, ProviderError

KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
OTHER = rsa.generate_private_key(public_exponent=65537, key_size=2048)


class OpenAI:
    """auth.openai.com and api.openai.com as the documents describe them."""

    def __init__(self):
        self.calls, self.query, self.scope = [], {}, cp.SCOPES
        self.sub, self.sign, self.claims, self.token_error, self.revoke = "user-1", KEY, {}, None, [200]
        self.models = [dict(slug="gpt-hidden", visibility="hide"), dict(slug="gpt-6.3-astra", visibility="list")]
        self.reply = (
            200,
            'data: {"type":"response.output_text.delta","delta":"done \\"hi\\"\\n"}\n\n'
            'data: {"type":"response.completed","response":{"usage":{"input_tokens":5,"output_tokens":2}}}\n\n',
        )

    def __call__(self, req: httpx.Request) -> httpx.Response:
        url, form = str(req.url), {k: v[0] for k, v in parse_qs(req.content.decode("latin-1")).items()}
        self.calls.append((url, form, req))
        if url == cp.JWKS_URL:
            jwk = json.loads(jwt.algorithms.RSAAlgorithm.to_jwk(KEY.public_key()))
            return httpx.Response(200, json={"keys": [{**jwk, "kid": "k1", "alg": "RS256", "use": "sig"}]})
        if url == cp.REVOKE_URL:
            return httpx.Response(self.revoke.pop(0) if len(self.revoke) > 1 else self.revoke[0])
        if url == cp.TOKEN_URL:
            if self.token_error:
                return httpx.Response(400, json={"error": self.token_error})
            n, now = len(self.calls), int(time.time())
            out = dict(access_token=f"at-{n}", refresh_token=f"rt-{n}", expires_in=3600, scope=self.scope)
            if form["grant_type"] == "authorization_code":
                claims = (
                    dict(
                        iss=cp.ISSUER,
                        aud=form["client_id"],
                        sub=self.sub,
                        email="a@example.com",
                        iat=now,
                        exp=now + 600,
                        nonce=self.query["nonce"],
                    )
                    | self.claims
                )
                out["id_token"] = jwt.encode(claims, self.sign, algorithm="RS256", headers={"kid": "k1"})
            return httpx.Response(200, json=out)
        if url == f"{cp.API}/models":
            return httpx.Response(200, json={"models": self.models})
        return httpx.Response(self.reply[0], text=self.reply[1], headers={"content-type": "text/event-stream"})

    def browser(self, **answer):
        """The user on the sign-in page: OpenAI sends them back with `answer`."""

        def show(url):
            self.query = {k: v[0] for k, v in parse_qs(urlsplit(url).query).items()}
            back = dict(code="c-1", state=self.query["state"], client_id="oaiapp_1") | answer
            target = self.query["redirect_uri"] + "?" + urlencode({k: v for k, v in back.items() if v is not None})
            threading.Thread(target=lambda: httpx.get(target, trust_env=False), daemon=True).start()

        return show


posix_only = pytest.mark.skipif(
    sys.platform == "win32", reason="POSIX file modes and flock; the Mac app does not run there"
)


@pytest.fixture
def openai(tmp_path, monkeypatch):
    server = OpenAI()
    monkeypatch.setattr(cp, "store_path", lambda: tmp_path / "s" / "chatgpt.json")
    monkeypatch.setattr(cp, "_http", lambda: httpx.Client(transport=httpx.MockTransport(server)))
    monkeypatch.setattr(cp, "pooled", lambda base: httpx.AsyncClient(transport=httpx.MockTransport(server)))
    monkeypatch.setattr(cp.time, "sleep", lambda s: None)
    monkeypatch.setattr(cp, "_models", {})
    return server


@posix_only
def test_first_sign_in_registers_and_keeps_the_tokens_private(openai, capsys):
    cp.login(show=openai.browser())
    q = openai.query
    assert (q["client_id"], q["agent_name_hint"], q["resource"]) == (cp.NEW_CLIENT, "Starfall", cp.API)
    assert q["redirect_uri"].startswith("http://127.0.0.1:") and q["redirect_uri"].endswith(cp.CALLBACK)
    assert q["ext_agent_host_id"].startswith("urn:uuid:") and q["code_challenge_method"] == "S256"
    form = next(f for u, f, _ in openai.calls if u == cp.TOKEN_URL)
    assert form["client_id"] == "oaiapp_1" and form["redirect_uri"] == q["redirect_uri"] and form["code_verifier"]
    path = cp.store_path()
    assert stat.S_IMODE(path.stat().st_mode) == 0o600 and stat.S_IMODE(path.parent.stat().st_mode) == 0o700
    assert "id_token" not in path.read_text() and cp.status_line() == "Logged in using ChatGPT\na@example.com"
    out = capsys.readouterr().out
    assert "at-" not in out and "rt-" not in out and "code_verifier" not in out


def test_the_next_sign_in_reuses_the_registration(openai):
    cp.login(show=openai.browser())
    host = openai.query["ext_agent_host_id"]
    assert cp.logout() and cp.signed_in() is None
    cp.login(show=openai.browser(client_id=None))
    assert openai.query["client_id"] == "oaiapp_1" and "agent_name_hint" not in openai.query
    assert openai.query["ext_agent_host_id"] == host and cp.signed_in()


def test_another_account_never_replaces_the_first(openai):
    cp.login(show=openai.browser())
    openai.sub = "user-2"
    with pytest.raises(cp.SignInError, match="different ChatGPT account"):
        cp.login(show=openai.browser(client_id=None))
    assert cp.signed_in()["subject"] == "user-1"
    cp.login(another=True, show=openai.browser(client_id="oaiapp_2"))
    assert cp.signed_in()["subject"] == "user-2" and set(cp.load()["accounts"]) == {"oaiapp_1", "oaiapp_2"}


@pytest.mark.parametrize(
    "answer, why",
    [
        (dict(error="access_denied", code=None), "not allowed"),
        (dict(client_id=None), "registering"),
        (dict(client_id=cp.NEW_CLIENT), "registering"),
        (dict(iss="https://evil.example"), "did not come from OpenAI"),
    ],
)
def test_a_bad_answer_is_refused_before_the_code_is_used(openai, answer, why):
    with pytest.raises(cp.SignInError, match=why):
        cp.login(show=openai.browser(**answer))
    assert not openai.calls and cp.signed_in() is None


def test_an_answer_with_another_state_is_ignored(openai, monkeypatch):
    monkeypatch.setattr(cp, "LOGIN_TIMEOUT_S", 0.6)
    with pytest.raises(cp.SignInError, match="too long"):
        cp.login(show=openai.browser(state="guess"))
    assert not openai.calls


@pytest.mark.parametrize(
    "change",
    [
        dict(sign=OTHER),
        dict(claims=dict(nonce="x")),
        dict(claims=dict(aud="oaiapp_x")),
        dict(claims=dict(iss="https://evil.example")),
        dict(claims=dict(exp=1)),
    ],
)
def test_an_id_token_that_is_not_ours_is_refused(openai, change):
    vars(openai).update(change)
    with pytest.raises(cp.SignInError, match="ID token"):
        cp.login(show=openai.browser())
    assert cp.signed_in() is None


def test_without_the_plan_permission_it_is_not_signed_in_and_asks_again(openai):
    openai.scope = "openid email profile offline_access"
    with pytest.raises(cp.SignInError, match="plan was not allowed"):
        cp.login(show=openai.browser())
    assert cp.signed_in() is None and cp.status_line() == "Not logged in"
    openai.scope = cp.SCOPES
    cp.login(show=openai.browser())
    assert openai.query["prompt"] == "consent" and cp.signed_in()


@posix_only
def test_renewal_happens_once_for_two_callers(openai):
    cp.login(show=openai.browser())
    data = cp.load()
    cp.active(data)["expires_at"] = 0
    cp.save(data)
    openai.calls.clear()
    got = []
    ts = [threading.Thread(target=lambda: got.append(cp.access_token())) for _ in range(4)]
    [t.start() for t in ts], [t.join() for t in ts]
    renewals = [f for u, f, _ in openai.calls if u == cp.TOKEN_URL]
    assert len(set(got)) == 1 and len(renewals) == 1
    assert renewals[0]["grant_type"] == "refresh_token" and renewals[0]["client_id"] == "oaiapp_1"


@pytest.mark.parametrize(
    "code, kept", [("invalid_grant", False), ("refresh_token_reused", False), ("server_error", True)]
)
def test_only_a_dead_token_is_dropped(openai, code, kept):
    cp.login(show=openai.browser())
    data = cp.load()
    cp.active(data)["expires_at"] = 0
    cp.save(data)
    openai.token_error = code
    with pytest.raises(ProviderError):
        cp.access_token()
    assert bool(cp.signed_in()) is kept and "oaiapp_1" in cp.load()["accounts"]


def test_sign_out_says_when_openai_did_not_confirm(openai, capsys):
    cp.login(show=openai.browser())
    openai.revoke = [503]
    assert cp.main(["logout"]) == 2 and "did not confirm" in capsys.readouterr().out
    assert "rt-" not in cp.store_path().read_text() and len([1 for u, *_ in openai.calls if u == cp.REVOKE_URL]) == 3


def run(p, **kw):
    async def go():
        return "".join([t async for t in p.stream([Message("system", "rules"), Message("user", "task")], **kw)])

    return asyncio.run(go())


def test_a_turn_fits_what_the_route_accepts(openai):
    cp.login(show=openai.browser())
    p = get_provider("chatgpt:default")
    assert run(p) == 'done "hi"\n' and p.timing.input_tokens == 5
    url, _, req = openai.calls[-1]
    body = json.loads(req.content)
    assert url == f"{cp.API}/responses" and req.headers["authorization"].startswith("Bearer at-")
    assert set(body) == {"model", "input", "stream", "store", "instructions", "reasoning"}
    assert body["store"] is False and body["stream"] is True and body["instructions"] == "rules"
    assert body["model"] == "gpt-6.3-astra" and [m["role"] for m in body["input"]] == ["user"]


def test_the_default_prefers_the_screen_model(openai):
    cp.login(show=openai.browser())
    openai.models.append(dict(slug=cp.PREFERRED_MODEL, visibility="list"))
    run(get_provider("chatgpt:"))
    assert json.loads(openai.calls[-1][2].content)["model"] == cp.PREFERRED_MODEL


@pytest.mark.parametrize(
    "reply",
    [
        (429, '{"error":{"code":"subscription_sharing_usage_limit_exceeded","message":"x"}}'),
        (
            200,
            'data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}}\n\n',
        ),
    ],
)
def test_a_plan_limit_points_to_the_usage_page(openai, reply):
    cp.login(show=openai.browser())
    openai.reply = reply
    with pytest.raises(ProviderError, match="chatgpt.com/settings/usage"):
        run(get_provider("chatgpt:some-model"))


def test_signed_out_requests_say_what_to_do(openai):
    with pytest.raises(ProviderError, match="Continue with ChatGPT"):
        run(get_provider("chatgpt:"))
    assert not openai.calls


def test_models_for_the_menu(openai, capsys):
    cp.login(show=openai.browser())
    openai.models += [dict(slug="m-2", display_name="M 2", visibility="list"), dict(visibility="list"), "x"]
    capsys.readouterr()
    assert cp.main(["models"]) == 0
    assert capsys.readouterr().out == "gpt-6.3-astra\tgpt-6.3-astra\nm-2\tM 2\n"


@pytest.mark.parametrize(
    "written, used",
    [
        ("chatgpt:", "chatgpt:gpt-6.2-sol"),
        ("chatgpt:default", "chatgpt:gpt-6.2-sol"),
        ("chatgpt:gpt-6-luna", "chatgpt:gpt-6-luna"),
    ],
)
def test_the_model_picked_in_the_app_counts_unless_the_file_names_one(tmp_path, written, used):
    from freefall.config import load_config

    path = tmp_path / "config.toml"
    path.write_text(f'provider = "{written}"\n', encoding="utf-8")
    assert load_config(path, app_provider="chatgpt:gpt-6.2-sol").provider == used
