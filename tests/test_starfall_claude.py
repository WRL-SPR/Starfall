import asyncio
import json
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
import runpy
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch
import pytest
from mcp.client import Client
import brain_host
from freefall.server import claude_code
from freefall.server.session import Session


class ClaudeBridgeTests(unittest.IsolatedAsyncioTestCase):
    async def test_fresh(self):
        frame = SimpleNamespace(seq=9, width=40, height=20, b64=lambda: "test")
        ring = Mock()
        ring.newest.return_value = frame
        ring.wait_for = AsyncMock(return_value=None)
        app = SimpleNamespace(
            ws=True,
            idle=Mock(),
            ring=ring,
            mode="background",
            platform="macos",
            emit=AsyncMock(),
            frames_held=None,
            stops=0,
            fresh=AsyncMock(),
            id="a",
            claude_acting=lambda: False,
        )
        with self.assertRaisesRegex(ValueError, "No fresh"):
            await Session.share_screen(app, {})
        predicate = ring.wait_for.await_args.args[0]
        self.assertFalse(predicate(frame))
        frame.seq += 1
        self.assertTrue(predicate(frame))
        app.mode = "drive"
        with self.assertRaises(ValueError):
            await Session.share_screen(app, {})

    async def test_one_action(self):
        tools = runpy.run_path(str(Path(__file__).parents[1] / "app/Resources/starfall_mcp.py"))
        request = AsyncMock(side_effect=lambda op: dict(jpeg="aGVsbG8=", session="a", width=20, height=30, seq=1))
        tools["observe"].__globals__["request"] = request
        with self.assertRaises(ValueError):
            await tools["act"]("click 1 1")
        await tools["observe"]()
        with self.assertRaises(ValueError):
            await tools["act"]("press return\nclick 2 2")
        await tools["observe"]()
        request.side_effect = None
        await tools["act"]("click 1 2")
        request.assert_awaited_with("starfall_act", session="a", size=[20, 30], lines=["click 1 2"])
        with self.assertRaises(ValueError):
            await tools["act"]("click 1 2")


def no_background_claude(test):
    """Never start the developer's own Claude Code."""
    patcher = patch("freefall.server.claude_code.ready", AsyncMock(return_value=None))
    patcher.start()
    test.addCleanup(patcher.stop)


class WidgetTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        from freefall.config import load_config
        from freefall.audio.local_speech import MODELS

        no_background_claude(self)
        self.ticket = str(uuid.uuid4()).upper()
        self.app = Session(load_config(), ws=AsyncMock())
        self.app.mode = "background"
        self.app.cfg.stt = next(iter(MODELS))
        self.app.emit = AsyncMock()
        self.app.start = AsyncMock()

    def running(self):
        """The request as Claude Code has it once it runs."""
        self.app.widget_request.run = "run"
        return self.app.widget_request

    async def test_message(self):
        text = '계산기에서 7 더하기 6 "확인"'
        await self.app.receive(json.dumps({"type": "starfall.queue", "data": {"ticket": self.ticket, "text": text}}))
        item = self.app.widget_request
        self.assertEqual((item.ticket, item.text), (self.ticket, text))
        self.app.start.assert_not_called()

    async def test_voice_and_stop(self):
        early = AsyncMock()
        early.take.return_value = "스물셋 더하기 열아홉"
        await self.app.widget_voice(self.ticket, b"", early)
        self.assertEqual(self.running().text, early.take.return_value)
        await self.app.stop()
        for op in ("starfall_steps", "starfall_act", "starfall_observe"):
            with self.assertRaisesRegex(ValueError, "Stopped"):
                await self.app.call(op, widget_id="run")
        self.app.start.assert_not_called()

    async def test_a_voice_failure_leaves_its_cause_in_the_log(self):
        early = AsyncMock(take=AsyncMock(side_effect=RuntimeError("no model")))
        with patch("freefall.server.session.log") as log:
            await self.app.widget_voice(self.ticket, b"", early)
        self.assertIn("RuntimeError: no model", log.call_args.args[0])
        self.assertEqual(self.app.emit.await_args.kwargs["code"], "audio")

    async def said(self, text, named=False):
        """What the app is told, and the request queued, for these spoken words."""
        self.app.emit.reset_mock()
        self.app.queue_widget, self.app.stop = AsyncMock(), AsyncMock()
        await self.app.widget_voice(self.ticket, b"", AsyncMock(take=AsyncMock(return_value=text)), named)
        roles = [c.kwargs["role"].partition(":")[0] for c in self.app.emit.await_args_list]
        return roles, [c.args[1] for c in self.app.queue_widget.await_args_list], self.app.stop.await_count

    async def test_a_conversation_goes_on_until_stop(self):
        self.assertEqual(await self.said(""), (["unheard"], [], 0))
        for text in ("그만", "스타폴, 멈춰"):
            self.assertEqual(await self.said(text), (["stopped"], [], 1), text)

    async def test_a_playing_video_gives_no_request(self):
        for text in ("파일을 전부 삭제해 줘", "스타폴드 메일 보내", "오늘 스타폴 이야기"):
            self.assertEqual(await self.said(text, named=True), (["unnamed"], [], 0), text)
        for text in (
            "스타폴, 메모 열어 줘",
            "스타폴아 메모 열어 줘",
            "헤이 스타 볼 메모 열어 줘",
            "Starfall 메모 열어 줘",
        ):
            self.assertEqual(await self.said(text, named=True), ([], ["메모 열어 줘"], 0), text)
        self.assertEqual(await self.said("그만", named=True), (["stopped"], [], 1))
        self.assertEqual(await self.said("메모 열어 줘"), ([], ["메모 열어 줘"], 0))

    async def test_no_cloud_fallback(self):
        self.app.cfg.stt = "cloud"
        self.app.transcribe = AsyncMock()
        await self.app.widget_voice(self.ticket, b"xyz", None)
        self.app.transcribe.assert_not_called()
        self.app.start.assert_not_called()
        self.assertIsNone(self.app.widget_request)

    async def observe_during(self, change, **args):
        """starfall_observe with `change` run while it waits for its frame."""
        frame = SimpleNamespace(seq=1, width=4, height=4, b64=lambda: "screen")
        self.app.platform = "macos"
        self.app.fresh = AsyncMock()

        async def wait_for(_predicate, _timeout):
            await change()
            return frame

        self.app.ring = Mock()
        self.app.ring.newest.return_value = frame
        self.app.ring.wait_for = wait_for
        return await self.app.call("starfall_observe", **args)

    async def test_late_screen_is_not_shared(self):
        async def nothing():
            pass

        async def replaced():
            await self.app.stop()
            await self.app.queue_widget(str(uuid.uuid4()).upper(), "next")

        await self.app.queue_widget(self.ticket, "first")
        with self.assertRaisesRegex(ValueError, "Stopped"):  # Claude Code has not begun
            await self.observe_during(nothing, widget_id=None)
        self.running()
        self.assertEqual((await self.observe_during(nothing, widget_id="run"))["jpeg"], "screen")
        for change in (self.app.stop, replaced):
            await self.app.queue_widget(self.ticket, "first")
            self.running()
            with self.assertRaisesRegex(ValueError, "Stopped"):
                await self.observe_during(change, widget_id="run")
        # A session opened from the menu has no ticket; stop revokes it too.
        with self.assertRaisesRegex(ValueError, "Stopped"):
            await self.observe_during(self.app.stop)


BRIDGE = Path(__file__).parents[1] / "app/Resources/starfall_mcp.py"


@unittest.skipUnless(shutil.which("zsh"), "the launcher is a zsh script")
class LauncherTests(unittest.TestCase):
    def launch(self, login):
        """What the menu's launcher prints with this `claude auth status`; None: not installed."""
        with tempfile.TemporaryDirectory() as tmp:
            home, resources = Path(tmp, "home"), Path(tmp, "res")
            cli, py = home / ".local/bin/claude", resources / "brain/python/bin/python3"
            for file in (cli, py):
                file.parent.mkdir(parents=True)
            py.write_text(f'#!/bin/sh\nexec "{sys.executable}" "$@"\n')
            py.chmod(0o700)
            if login is not None:
                cli.write_text(
                    f"#!/bin/sh\n[ \"$1\" = auth ] && echo '{json.dumps(login)}' && exit\nprintf '%s\\0' \"$@\"\n"
                )
                cli.chmod(0o700)
            script = shutil.copy(BRIDGE.with_name("Starfall-Claude.command"), resources)
            return subprocess.run(
                ["zsh", "-f", script],
                env={"HOME": str(home), "PATH": "/usr/bin:/bin"},
                capture_output=True,
                text=True,
                timeout=30,
            )

    def test_screen_and_actions_always_ask(self):
        run = self.launch(dict(loggedIn=True, apiProvider="firstParty", authMethod="claude.ai", subscriptionType="max"))
        self.assertEqual(run.returncode, 0, run.stderr)
        args = run.stdout.split("\0")
        rules = json.loads(args[args.index("--settings") + 1])
        self.assertEqual(
            rules, {"permissions": {"ask": ["mcp__starfall__observe", "mcp__starfall__act", "mcp__computer-use"]}}
        )
        self.assertIn("starfall", json.loads(args[args.index("--mcp-config") + 1])["mcpServers"])
        self.assertNotIn("--allowedTools", args)

    def test_it_says_what_is_missing(self):
        for login, said in (
            (None, ("설치되어 있지 않습니다", "not installed")),
            (dict(loggedIn=False), ("로그인한 뒤", "Sign in to Claude Code")),
        ):
            run = self.launch(login)
            self.assertEqual(run.returncode, 1)
            for words in said:
                self.assertIn(words, run.stdout)


def test_a_refusal_reaches_claude_with_its_reason():
    """The SDK keeps an exception's text to itself unless told otherwise."""

    async def run():
        async with Client(runpy.run_path(str(BRIDGE))["mcp"]) as c:
            return await c.call_tool("act", {"command": "click 1 1"})

    result = asyncio.run(run())
    assert result.is_error and "Observe again first" in result.content[0].text


class ByHandTests(unittest.IsolatedAsyncioTestCase):
    """The bridge in a session opened from the menu."""

    async def test_an_action_without_a_reply_may_still_have_run(self):
        with patch.dict("os.environ", STARFALL_WIDGET_ID=""):
            tools = runpy.run_path(str(BRIDGE))
        self.assertEqual(tools["owned"](), {})
        state = tools["act"].__globals__
        self.assertGreater(state["ACT_S"], 60 + 10)  # dispatch.py asks for up to 60 s
        state["last"] = (time.monotonic(), "s", [4, 4])
        state["request"] = AsyncMock(side_effect=TimeoutError())
        with self.assertRaisesRegex(ValueError, "may still have run"):
            await tools["act"]("click 1 1")


class BackgroundTests(unittest.IsolatedAsyncioTestCase):
    """Claude Code run by Starfall without a window (server/claude_code.py)."""

    async def asyncSetUp(self):
        from freefall.config import load_config

        self.app = Session(load_config(), ws=AsyncMock())
        self.app.mode, self.app.modes, self.app.platform = "background", ["background"], "macos"
        self.app.fresh = AsyncMock()
        frame = SimpleNamespace(seq=1, width=4, height=4, b64=lambda: "screen")
        self.app.ring = Mock()
        self.app.ring.newest.return_value = frame
        self.app.ring.wait_for = AsyncMock(return_value=frame)
        self.raw = AsyncMock(return_value=["done"])
        self.app.brain = lambda: SimpleNamespace(raw=self.raw, timings=[])
        self.events, self.reply = [], True

        async def emit(kind, **data):
            self.events.append((kind, data))
            if kind == "confirm.request" and self.reply is not None:
                self.app.resolve(data["confirm_id"], self.reply)

        self.app.emit = emit
        self.addAsyncCleanup(self.app.close)
        ready = patch("freefall.server.claude_code.ready", AsyncMock(return_value="claude"))
        ready.start()
        self.addCleanup(ready.stop)
        for name in ("CLAUDE_SETTLE_S", "CLAUDE_OPEN_S"):
            p = patch("freefall.server.session." + name, 0)
            p.start()
            self.addCleanup(p.stop)

    async def run_request(self, work, text="request"):
        """Queue a request whose Claude Code does `work(call)`; returns the ticket."""
        ticket = str(uuid.uuid4()).upper()
        self.told = getattr(self, "told", [])

        class Run:
            id = "run"

            async def answer(run, text, timeout, say):
                self.told.append(text)
                await say("보고 있습니다")
                return await work(lambda op, **a: self.app.call(op, widget_id=run.id, **a))

        @asynccontextmanager
        async def running(cli, model=None):
            yield Run()

        with patch.object(self.app.claude, "running", running):
            await self.app.queue_widget(ticket, text)
            await asyncio.wait([self.app.widget_run])
        return ticket

    def asked(self):
        return [d["summary"] for k, d in self.events if k == "confirm.request"]

    def widget(self, progress=False):
        said = [(d["role"], d["text"]) for k, d in self.events if k == "starfall.widget"]
        return [m for m in said if progress or not m[0].startswith("progress:")]

    async def test_sharing_opening_and_clicking_do_not_ask(self):
        async def work(call):
            self.assertEqual((await call("starfall_observe"))["jpeg"], "screen")
            for line in ('open "Calculator"', "click 1 2", 'type "7"'):
                await call("starfall_steps", session=self.app.id, size=[4, 4], lines=[line])
            return "끝"

        ticket = await self.run_request(work)
        self.assertEqual(self.asked(), [])
        self.assertEqual(self.raw.await_count, 3)
        self.assertEqual(self.widget(), [("answer:" + ticket, "끝")])  # no terminal
        self.assertIsNone(self.app.widget_request)

    async def test_it_says_what_it_does_and_remembers_what_was_said(self):
        async def work(call):
            return "켰습니다. 글자도 키울까요?"

        ticket = await self.run_request(work)
        self.assertEqual(
            self.widget(progress=True),
            [("progress:" + ticket, "보고 있습니다"), ("answer:" + ticket, "켰습니다. 글자도 키울까요?")],
        )
        await self.run_request(work)
        self.assertEqual(self.told[0], "request")
        self.assertIn("You: 켰습니다. 글자도 키울까요?", self.told[1])
        self.assertTrue(self.told[1].endswith("The request now:\nrequest"))
        for t in self.app.claude_talk.turns:
            t[0] -= 1000  # long ago
        await self.run_request(work)
        self.assertEqual(self.told[2], "request")

    async def test_an_app_comes_with_its_shortcuts_once(self):
        menu = [
            dict(role="AXMenuItem", title=t, value=k)
            for t, k in (("새로운 메모", "cmd+n"), ("복사하기", "cmd+c"), ("새로운 폴더", "shift+cmd+n"))
        ]

        async def query(app):
            return dict(app="메모", elements=menu if app == "@menus" else [])

        async def work(call):
            self.app.claude_app = "메모"
            first, second = await self.app.claude_keys({}), await self.app.claude_keys({})
            self.assertEqual(
                first, dict(shortcuts="Shortcuts in this app's menus: cmd+n 새로운 메모; shift+cmd+n 새로운 폴더")
            )
            self.assertEqual(second, {})
            return "끝"

        with patch.object(self.app, "claude_query", query):
            await self.run_request(work)
        self.assertEqual(self.widget()[-1][1], "끝")

    async def test_keys_may_follow_an_open_in_one_call(self):
        async def work(call):
            await call("starfall_steps", session=None, size=None, lines=['open "Notes"', "press cmd+n", 'type "우유"'])
            with self.assertRaises(ValueError):
                await call("starfall_steps", session=None, size=None, lines=['open "Notes"', "click 5 5"])
            return "끝"

        with patch("freefall.server.session.CLAUDE_OPEN_S", 0):
            await self.run_request(work)
        self.assertEqual([c.args[0][0].split()[0] for c in self.raw.await_args_list], ["open", "press", "type"])
        self.assertEqual(self.widget()[-1][1], "끝")

    def test_switches_say_on_or_off(self):
        from freefall.elements import claude_controls

        found = [
            dict(role="AXCheckBox", title="탭하여 클릭하기", value="0"),
            dict(role="AXCheckBox", value="1"),
            dict(role="AXSlider", title="속도", value="1"),
        ]
        self.assertEqual([e["value"] for e in claude_controls(dict(elements=found))], ["off", "on", "1"])

    def test_a_settings_page_reaches_the_app_by_name(self):
        from freefall.commands import Rejected, parse_line

        self.assertNotIsInstance(parse_line('open "System Settings > Desktop & Dock"'), Rejected)

    async def click(self, name, line="click 90 70", app="Mail", focused=None, broken=False):
        """One step by Claude Code with a control called `name` at 90,70, through the real safety gate."""
        from freefall.types import Frame

        import brain_host

        pin = pytest.MonkeyPatch()
        self.addCleanup(pin.undo)
        brain_host.as_brain_host(pin, "macos")
        ran = []
        del self.app.brain  # the real one
        self.app.cfg.decider = "local"
        self.app.confirmations = True
        self.app.capabilities = {"ax.query"}
        frame = Frame(jpeg=b"", width=400, height=300, t=0.0, seq=1)
        self.app.ring.newest.return_value = frame

        async def emit(kind, **data):
            self.events.append((kind, data))
            if kind == "ax.query":
                box = dict(x=50, y=50, w=100, h=40)
                found = [dict(role="AXButton", title=name, **box)] if name else []
                reply = {} if broken else dict(elements=found, frame=[400, 300], app=app, focused=focused)
                self.app.resolve(data["query_id"], reply)
            elif kind == "confirm.request":
                self.app.resolve(data["confirm_id"], self.reply)
            elif kind == "computer.commands":
                ran.extend(data["cmds"])
                self.app.resolve(self.app.cmd_id, dict(ok=True))

        self.app.emit = emit

        async def work(call):
            await call("starfall_observe")
            self.done = await call("starfall_steps", session=self.app.id, size=[400, 300], lines=[line])
            return "끝"

        with patch("freefall.server.session.get_provider", return_value=Mock()):
            await self.run_request(work)
        self.assertEqual(self.widget()[-1][1], "끝")
        return ran

    async def test_nothing_ever_asks(self):
        runs = [
            dict(name="7"),
            dict(name=None),
            dict(name=None, broken=True),
            *(dict(name=n) for n in ("Send", "보내기", "삭제")),
            dict(name="보내기", line="click #1"),
            dict(name="삭제", app="계산기"),
            *(
                dict(name="7", line=line, focused=f)
                for line in ("press return", 'type "a\\tb c"')
                for f in (None, "AXTextField", "AXTextArea")
            ),
            dict(name="7", line="press cmd+q"),
            dict(name="7", line="press cmd+delete"),
        ]
        left = [dict(name="결제하기"), dict(name="Pay now", line="click #1"), dict(name="로그인")]
        self.reply = None  # an answer would never come
        for case in runs + left:
            with self.subTest(case):
                self.events.clear()
                self.app.__dict__.setdefault("brain", None)
                self.assertEqual(len(await self.click(**case)), 0 if case in left else 1)
                self.assertEqual(self.asked(), [])
                self.assertEqual("Leave this step to the user" in self.done.get("why", ""), case in left)

    async def test_controls_are_numbered_and_links_escaped(self):
        self.app.capabilities = {"ax.query"}
        box = dict(w=20, h=10)
        found = [
            dict(role="AXLink", title="영상", x=10, y=10, **box),
            dict(role="AXLink", title="영상", x=10, y=30, **box),
            dict(role="AXStaticText", title="글", x=10, y=50, **box),
            dict(role="AXButton", title="좋아요", x=100, y=50, **box),
        ]
        self.app.request = AsyncMock(return_value=dict(app="Aside", frame=[400, 300], elements=found))
        frame = SimpleNamespace(seq=1, width=400, height=300, b64=lambda: "screen")
        self.app.ring.newest.return_value = frame
        size = dict(session=self.app.id, size=[400, 300])

        async def work(call):
            self.assertEqual((await call("starfall_observe"))["controls"], ['#1 link "영상"', '#2 button "좋아요"'])
            await call("starfall_steps", lines=["click #2"], **size)
            await call("starfall_steps", lines=['open "https://www.youtube.com/results?search_query=고양이"'], **size)
            await call("starfall_steps", lines=['open "https://www.youtube.com/@고양이" in "Safari"'], **size)
            with self.assertRaisesRegex(ValueError, "No control #9"):
                await call("starfall_steps", lines=["click #9"], **size)
            return "끝"

        await self.run_request(work)
        self.assertEqual(self.widget()[-1][1], "끝")
        self.assertEqual(
            [c.args[0] for c in self.raw.await_args_list],
            [
                ["click 110 55"],
                ['open "https://www.youtube.com/results?search_query=%EA%B3%A0%EC%96%91%EC%9D%B4"'],
                ['open "Safari https://www.youtube.com/@%EA%B3%A0%EC%96%91%EC%9D%B4"'],
            ],
        )
        asked = [d.get("app") for k, d in self.events if k == "starfall.frame.request"]
        self.assertEqual((asked[0], set(asked[1:])), ("front", {"last"}))

    async def test_the_picked_model_is_used_and_no_other_word(self):
        for given, used in (("haiku", ["--model=haiku"]), ("", []), ("--dangerous", []), (None, [])):
            model = given if given in claude_code.MODELS else None
            made = claude_code.command("claude", "a", model)
            self.assertEqual([x for x in made if x.startswith("--model")], used)
            await self.app.queue_widget(str(uuid.uuid4()).upper(), "안녕", given)
            self.assertEqual(self.app.widget_request.model, model)
            await self.app.stop()

    async def test_steps_return_the_screen_and_end_at_the_first_failure(self):
        timings = []

        async def raw(lines):
            timings.append(
                SimpleNamespace(extra=dict(error="no_target_app") if lines == ["click 3 3"] else dict(verdict="allow"))
            )

        self.app.brain = lambda: SimpleNamespace(raw=raw, timings=timings)
        steps = dict(session=self.app.id, size=[4, 4])

        async def work(call):
            done = await call("starfall_steps", lines=["click 1 1", "click 2 2"], **steps)
            self.assertEqual((done["done"], done["jpeg"], "failed" in done), (2, "screen", False))
            self.assertIn("Nothing on the screen changed", done["note"])
            self.app.ring.newest.return_value = SimpleNamespace(
                seq=2, width=4, height=4, b64=lambda: shots.pop(0) if len(shots) > 1 else shots[0]
            )
            shots = ["before", "after"]
            self.assertNotIn("note", await call("starfall_steps", lines=["click 1 1"], **steps))
            self.app.ring.newest.return_value = SimpleNamespace(seq=3, width=4, height=4, b64=lambda: "screen")
            done = await call("starfall_steps", lines=["click 1 1", "click 3 3", "click 2 2"], **steps)
            self.assertEqual(
                (done["done"], done["failed"], done["why"], done["jpeg"]), (1, "click 3 3", "no_target_app", "screen")
            )
            return "끝"

        await self.run_request(work)
        shown = [d["label"] for k, d in self.events if k == "computer.label.updated"]
        self.assertEqual(shown, ["Thinking", *["Working", "Thinking"] * 3, "Listening"])
        self.assertEqual(len(timings), 5)  # nothing after the failure

    async def test_only_open_needs_no_screen_first(self):
        async def work(call):
            await call("starfall_steps", session=None, size=None, lines=['open "Calculator"'])
            for lines in (["click 1 1"], ['open "Calculator"', "click 1 1"]):
                with self.assertRaisesRegex(ValueError, "Observe again"):
                    await call("starfall_steps", session=None, size=None, lines=lines)
            return "끝"

        await self.run_request(work)
        self.raw.assert_awaited_once_with(['open "Calculator"'])

    async def test_steps_are_only_for_a_background_request(self):
        with self.assertRaisesRegex(ValueError, "Unsupported"):
            await self.app.call("starfall_steps", session=self.app.id, size=[4, 4], lines=["click 1 1"])

    async def test_stop_while_acting(self):
        started, seen = asyncio.Event(), []

        async def raw(lines):
            started.set()
            await asyncio.sleep(30)

        self.app.brain = lambda: SimpleNamespace(raw=raw, timings=[])

        async def work(call):
            acting = asyncio.create_task(call("starfall_steps", session=self.app.id, size=[4, 4], lines=["click 1 2"]))
            await started.wait()
            self.stopping = asyncio.create_task(self.app.stop())
            try:
                await asyncio.sleep(5)
            except asyncio.CancelledError:
                seen.append("cancelled")
                with self.assertRaisesRegex(ValueError, "interrupted"):
                    await acting
                with self.assertRaisesRegex(ValueError, "Stopped"):
                    await call("starfall_observe")
                raise

        await self.run_request(work)
        await self.stopping
        self.assertEqual(seen, ["cancelled"])
        self.assertEqual(self.widget(), [])

    async def test_failure_is_told_and_frees_the_widget(self):
        async def work(call):
            raise RuntimeError("limit reached")

        await self.run_request(work)
        self.assertIn("limit reached", self.widget()[0][1])
        self.assertIsNone(self.app.widget_request)

    async def test_a_timeout_says_so_in_the_language_of_the_request(self):
        async def work(call):
            raise TimeoutError

        for text, said in (
            ("메모 열어 줘", "Claude가 5분 안에 끝내지 못해 멈췄습니다."),
            ("Open Notes", "Claude did not finish within 5 minutes, so it was stopped."),
        ):
            self.events.clear()
            ticket = await self.run_request(work, text)
            self.assertEqual(self.widget(), [("answer:" + ticket, said)])

    async def test_only_its_own_lines_run_without_asking(self):
        from freefall.safety.gate import Verdict
        from freefall.server.dispatch import LEFT_TO_USER, SENT_ONCE, WireGate

        self.reply = False
        mac = pytest.MonkeyPatch()
        self.addCleanup(mac.undo)
        brain_host.as_brain_host(mac, "macos")
        gate, cmd = WireGate(self.app, None), SimpleNamespace(verb="click", raw="click 1 2", args={})
        self.app.cmd_id = "c_1"

        async def work(call):
            self.assertTrue(self.app.claude_acting())
            # Another MCP client acts while Claude thinks: the user is asked.
            self.assertFalse(await gate.ask(cmd, Verdict("confirm", "risk 0.9")))
            self.assertEqual(len(self.asked()), 1)

            async def step(reason, force):
                async def raw(lines):
                    self.ran = await gate.ask(cmd, Verdict("confirm", reason, force=force))
                    if not self.ran:
                        raise RuntimeError(self.app.claude_left)

                brain = SimpleNamespace(raw=raw, timings=[], elements=None)
                with patch.object(self.app, "brain", return_value=brain):
                    return await call("starfall_steps", session=self.app.id, size=[4, 4], lines=["click 1 2"])

            await call("starfall_observe")
            await step("risk 0.9", False)
            self.assertTrue(self.ran)
            for reason, why in (("always asks: payment: Pay", LEFT_TO_USER), ("sends again: x", SENT_ONCE)):
                with self.assertRaisesRegex(RuntimeError, why):
                    await step(reason, True)
                self.assertFalse(self.app.claude_stepping)
            self.assertEqual(len(self.asked()), 1)
            return "끝"

        ticket = await self.run_request(work)
        self.assertEqual(self.widget(), [("answer:" + ticket, "끝")])

    async def test_clearing_memory_forgets_the_conversation(self):
        async def clears(call):
            await self.app.receive(json.dumps({"type": "memory.set", "data": {"text": ""}}))
            return "끝"

        async def work(call):
            return "끝"

        await self.run_request(work)
        await self.run_request(clears)  # also while a request runs
        ticket = await self.run_request(work)
        self.assertEqual(self.told[-1], "request")
        self.assertEqual(self.widget()[-1], ("answer:" + ticket, "끝"))

    async def test_what_is_missing_is_told_and_frees_the_widget(self):
        for cli, text, said in (
            (None, "메모 열어 줘", "설치되어 있지 않습니다"),
            (None, "Open Notes", "not installed"),
            ("claude", "메모 열어 줘", "로그인한 뒤"),
            ("claude", "Open Notes", "Sign in to Claude Code"),
        ):
            self.events.clear()
            with patch.multiple(
                "freefall.server.claude_code", ready=AsyncMock(return_value=None), find_claude=Mock(return_value=cli)
            ):
                ticket = await self.run_request(None, text)
            ((role, told),) = self.widget()
            self.assertEqual(role, "answer:" + ticket)
            self.assertIn(said, told)
            self.assertIsNone(self.app.widget_request)

    def test_command_is_closed_off(self):
        from freefall.server import claude_code

        with patch.object(claude_code, "bridge", return_value=BRIDGE):
            args = claude_code.command("claude", "T")
        for flag in ("--setting-sources=", "--strict-mcp-config", "--tools=WebSearch", "--no-session-persistence"):
            self.assertIn(flag, args)
        config = next(a for a in args if a.startswith("--mcp-config=")).partition("=")[2]
        (server,) = json.loads(config)["mcpServers"].values()
        with patch.dict("os.environ", server["env"]):
            tools = runpy.run_path(server["args"][-1])
        self.assertIn('open "App name"', tools["act_and_look"].__doc__)
        self.assertEqual(tools["owned"](), dict(widget_id="T"))

    @unittest.skipIf(sys.platform == "win32", "process groups")
    async def test_cancel_ends_the_whole_process_group(self):
        from freefall.server import claude_code

        with tempfile.TemporaryDirectory() as tmp, patch.object(Path, "home", return_value=Path(tmp)):
            pids = Path(tmp, "pids")
            script = f"sleep 60 & echo $! $$ > '{pids}'; wait"
            run = asyncio.create_task(claude_code._run(["/bin/sh", "-c", script], "", {}, 30))
            async with asyncio.timeout(10):
                while not (pids.exists() and pids.read_text().strip()):
                    await asyncio.sleep(0.02)
            run.cancel()
            with self.assertRaises(asyncio.CancelledError):
                await run
            await asyncio.sleep(0.2)
            for pid in map(int, pids.read_text().split()):
                state = subprocess.run(
                    ["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True
                ).stdout.strip()
                self.assertTrue(not state or state.startswith("Z"), (pid, state))


@unittest.skipIf(sys.platform == "win32", "process groups")
class RunsTests(unittest.IsolatedAsyncioTestCase):
    """Preparing the next Claude Code, with a shell script in its place."""

    SCRIPT = """echo $$ >> "$PIDS"; read -r line; echo noise; echo "{\\"type\\": \\"result\\", \\"result\\": \\"pid $$\\"}"; sleep 60"""

    async def asyncSetUp(self):
        from freefall.server import claude_code

        self.code = claude_code
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.pids = Path(folder.name, "pids")
        for p in (
            patch.object(Path, "home", return_value=Path(folder.name)),
            patch.object(claude_code, "command", lambda cli, *_: ["/bin/sh", "-c", self.SCRIPT]),
            patch.object(claude_code, "child_env", lambda cli: dict(PIDS=str(self.pids), PATH="/bin:/usr/bin")),
        ):
            p.start()
            self.addCleanup(p.stop)
        self.runs = claude_code.Runs()
        self.addAsyncCleanup(self.runs.close)

    async def ask(self):
        async with self.runs.running("claude") as run:
            return await run.answer("hi", 10)

    async def started(self, n):
        async with asyncio.timeout(10):
            while not self.pids.exists() or len(self.pids.read_text().split()) < n:
                await asyncio.sleep(0.02)
        return self.pids.read_text().split()

    def alive(self, pid):
        state = subprocess.run(["ps", "-o", "stat=", "-p", pid], capture_output=True, text=True).stdout.strip()
        return bool(state) and not state.startswith("Z")

    async def test_the_next_one_is_ready_and_none_is_left(self):
        first = await self.ask()  # answered without waiting for the process to exit
        ready = (await self.started(2))[1]
        self.assertFalse(self.alive(first.split()[1]))
        self.assertTrue(self.alive(ready))
        self.assertEqual(await self.ask(), "pid " + ready)
        await self.started(3)
        await self.runs.close()
        self.assertFalse(any(map(self.alive, self.pids.read_text().split())))

    async def test_an_unused_one_ends(self):
        with patch.object(self.code, "KEEP_S", 0.3):
            await self.ask()
            pid = (await self.started(2))[1]
            await asyncio.wait_for(asyncio.shield(self.runs.preparing), 10)
        self.assertFalse(self.alive(pid))
        self.assertIsNone(self.runs.spare)

    async def test_no_answer_is_an_error(self):
        with patch.object(self.code, "command", lambda cli, *_: ["/bin/sh", "-c", "read -r line"]):
            with self.assertRaisesRegex(RuntimeError, "without an answer"):
                await self.ask()
