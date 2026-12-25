"""The ChatGPT plan planner in Starfall: it looks at the app it works in, never asks, and says what it left."""

import asyncio
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest

import brain_host
from freefall.brain.loop import search_page
from freefall.brain.prompt import system_prompt
from freefall.config import Config
from freefall.elements import parse_table
from freefall.open_links import link_error
from freefall.providers import chatgpt
from freefall.safety.gate import Verdict
from freefall.server.dispatch import LEFT_TO_USER_SAID, SENT_ONCE_SAID, TAB_UNREAD, WireGate
from freefall.server.session import APP_TURNS, Session


@pytest.fixture(autouse=True)
def mac(monkeypatch):
    brain_host.as_brain_host(monkeypatch, "macos")


def session(provider="chatgpt:", capabilities=("ax.query", "ax.elements", "frame.focus")):
    s = Session(Config(provider=provider, decider="local"), ws=AsyncMock())
    s.owner, s.local, s.mode, s.platform, s.capture_mode = True, False, "background", "macos", "screen"
    s.capabilities, s.current, s.user_tasks = set(capabilities), 1, {1}
    s.planning = SimpleNamespace()
    s.emit = AsyncMock()
    s.request = AsyncMock(return_value=False)
    return s


def test_codex_inside_the_chatgpt_app_is_looked_for_last():
    dirs = chatgpt._candidate_dirs(Path("/home/x"))
    assert dirs[0] == str(Path("/home/x/.local/bin"))
    assert dirs[-2:] == [str(Path(a, chatgpt.CHATGPT_APP_CODEX)) for a in ("/Applications", "/home/x/Applications")]


@pytest.mark.parametrize(
    "reason, force, runs, said",
    [
        ("multiline text presses Return", True, True, None),  # forced only because the field was not read
        ('target is button "Delete"', False, True, None),
        ('always asks: payment: button "Pay"', True, False, LEFT_TO_USER_SAID),
        ('always asks: payment: button "Pay"; sends again: x', True, False, LEFT_TO_USER_SAID),
        ("sends again: a message was already sent in turn 1 of this task", True, False, SENT_ONCE_SAID),
    ],
)
@pytest.mark.parametrize("request_text, language", [("메일 보내 줘", 0), ("Send the mail", 1)])
def test_chatgpt_requests_never_ask(reason, force, runs, said, request_text, language):
    s = session()
    s.current = s.tasks.add(request_text, activate=True).id
    s.user_tasks = {s.current}
    assert s.chatgpt_acting()
    gate = WireGate(s, None)
    ok = asyncio.run(gate.ask(SimpleNamespace(verb="type", raw="x"), Verdict("confirm", reason, force=force)))
    assert ok is runs
    s.request.assert_not_awaited()
    assert [c.kwargs["text"] for c in s.emit.await_args_list if c.args[0] == "say"] == (
        [said[language]] if said else []
    )


def test_other_requests_still_ask():
    for s in (session("openai:gpt-6-luna"), session(capabilities=("ax.query",))):
        assert not s.chatgpt_acting()
    live = session()
    live.user_tasks = set()  # started by a model or an MCP client
    assert not live.chatgpt_acting()


def test_unread_field_runs_but_payment_does_not():
    gate = WireGate(session(), None)
    cmd = SimpleNamespace(verb="type", raw="x", args={"text": "x"})
    assert gate.ordered_verdict(cmd, Verdict("confirm", f"always asks: {TAB_UNREAD}", force=True)).action == "allow"
    assert gate.ordered_verdict(cmd, Verdict("confirm", "always asks: payment: Pay", force=True)).action == "confirm"


@pytest.mark.parametrize(
    "name, asks",
    [
        ("침착맨 @ChimChakMan 구독자 289만명", False),
        ("구독자 수 1천명", False),
        ("구독", True),
        ("구독하기", True),
        ("유료 구독자 되기", True),
    ],
)
def test_a_subscriber_count_is_not_a_payment(name, asks):
    from freefall.commands import parse_line

    gate = WireGate(session(), None)
    v = asyncio.run(
        gate.assess(parse_line("click 10 10"), targets=[dict(role="AXLink", title=name)], under=f'link "{name}"')
    )
    assert v.reason.startswith("always asks: payment") is asks


def test_named_browser_links():
    assert link_error("Safari https://www.youtube.com/@a/videos") is None
    assert link_error("Safari http://user:pw@example.com") == link_error("http://user:pw@example.com")
    assert search_page("Safari https://www.google.com/search?q=x") is search_page("https://www.google.com/search?q=x")


def test_switches_are_said_as_on_and_off():
    t = parse_table(
        dict(
            table="e1",
            frame_seq=1,
            frame=[100, 100],
            elements=[
                dict(n=1, role="AXSwitch", title="탭하여 클릭하기", value="0", x=1, y=1, w=9, h=9),
                dict(n=2, role="AXTextField", title="크기", value="0", x=1, y=20, w=9, h=9),
            ],
        )
    )
    text = "\n".join(t.lines(onoff=True))
    assert "off" in text and '"0"' in text


def test_prompt_tells_the_planner_to_look_first():
    text = system_prompt(platform="macos", app_client=True)
    for part in (
        'open "System Settings > Trackpad"',
        'open "Safari https://',
        "never reply with a list of tips",
        "선택됨",
    ):
        assert part.replace("never reply with a list of tips", "never reply with a list of") in text


def test_app_turns():
    assert session().brain(planning=False).cfg.max_turns == 6 < APP_TURNS
