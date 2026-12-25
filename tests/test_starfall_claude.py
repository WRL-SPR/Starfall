import asyncio
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
import runpy
import uuid
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch
from freefall.server.session import Session


class ClaudeBridgeTests(unittest.IsolatedAsyncioTestCase):
    async def test_fresh(self):
        frame = SimpleNamespace(seq=9, width=40, height=20, b64=lambda: "test")
        ring = Mock()
        ring.newest.return_value = frame
        ring.wait_for = AsyncMock(return_value=None)
        app = SimpleNamespace(ws=True, idle=Mock(), ring=ring, mode="background", platform="macos",
                              emit=AsyncMock(), frames_held=None, stops=0, fresh=AsyncMock(), id="a")
        with self.assertRaisesRegex(ValueError, "No fresh"):
            await Session.call(app, "starfall_observe")
        predicate = ring.wait_for.await_args.args[0]
        self.assertFalse(predicate(frame))
        frame.seq += 1
        self.assertTrue(predicate(frame))
        app.mode = "drive"
        with self.assertRaises(ValueError):
            await Session.call(app, "starfall_observe")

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
    """These tests are about the terminal: never start the developer's own Claude Code."""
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

    async def test_message(self):
        text = '계산기에서 7 더하기 6 "확인"'
        await self.app.receive(json.dumps({"type":"starfall.queue", "data":{"ticket":self.ticket, "text":text}}))
        self.assertEqual(await self.app.call("widget_input", widget_id=self.ticket), text)
        with self.assertRaises(ValueError):
            await self.app.call("widget_input", widget_id="wrong")
        await self.app.call("widget_answer", widget_id=self.ticket, answer="13")
        self.app.emit.assert_awaited_with("starfall.widget", role="answer:"+self.ticket, text="13", final=True)
        with self.assertRaises(ValueError):
            await self.app.call("widget_input", widget_id=self.ticket)
        self.app.start.assert_not_called()

    async def test_voice_and_stop(self):
        early = AsyncMock()
        early.take.return_value = "스물셋 더하기 열아홉"
        await self.app.widget_voice(self.ticket, b"", early)
        self.assertEqual(await self.app.call("widget_input", widget_id=self.ticket), early.take.return_value)
        await self.app.stop()
        for op in ("widget_answer", "starfall_act", "starfall_observe"):
            with self.assertRaisesRegex(ValueError, "Stopped"):
                await self.app.call(op, widget_id=self.ticket)
        self.app.start.assert_not_called()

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

        async def answered():
            await self.app.call("widget_answer", widget_id=self.ticket, answer="done")

        async def replaced():
            await self.app.stop()
            await self.app.queue_widget(str(uuid.uuid4()).upper(), "next")

        await self.app.queue_widget(self.ticket, "first")
        with self.assertRaisesRegex(ValueError, "Read"):
            await self.observe_during(nothing, widget_id=self.ticket)
        await self.app.call("widget_input", widget_id=self.ticket)
        self.assertEqual((await self.observe_during(nothing, widget_id=self.ticket))["jpeg"], "screen")
        for change in (self.app.stop, answered, replaced):
            await self.app.queue_widget(self.ticket, "first")
            await self.app.call("widget_input", widget_id=self.ticket)
            with self.assertRaisesRegex(ValueError, "Stopped"):
                await self.observe_during(change, widget_id=self.ticket)
        # A session opened from the menu has no ticket; stop revokes it too.
        with self.assertRaisesRegex(ValueError, "Stopped"):
            await self.observe_during(self.app.stop)


BRIDGE = Path(__file__).parents[1] / "app/Resources/starfall_mcp.py"


@unittest.skipUnless(shutil.which("zsh"), "the launcher is a zsh script")
class LauncherTests(unittest.TestCase):
    def test_screen_and_actions_always_ask(self):
        """Ask rules are passed with and without a widget request; neither tool is allowed up front."""
        with tempfile.TemporaryDirectory() as tmp:
            home, resources = Path(tmp, "home"), Path(tmp, "res")
            cli, py = home / ".local/bin/claude", resources / "brain/python/bin/python3"
            for file in (cli, py):
                file.parent.mkdir(parents=True)
            py.write_text(f'#!/bin/sh\nexec "{sys.executable}" "$@"\n')
            login = json.dumps(dict(loggedIn=True, apiProvider="firstParty", authMethod="claude.ai", subscriptionType="max"))
            cli.write_text(f"#!/bin/sh\n[ \"$1\" = auth ] && echo '{login}' && exit\nprintf '%s\\0' \"$@\"\n")
            for file in (cli, py):
                file.chmod(0o700)
            script = shutil.copy(BRIDGE.with_name("Starfall-Claude.command"), resources)
            for ticket in ([], [str(uuid.uuid4()).upper()]):
                run = subprocess.run(
                    ["zsh", "-f", script, *ticket], env={**os.environ, "HOME": str(home)},
                    capture_output=True, text=True, check=True, timeout=30,
                )
                args = run.stdout.split("\0")
                rules = json.loads(args[args.index("--settings") + 1])["permissions"]
                self.assertEqual(rules, {"ask": ["mcp__starfall__observe", "mcp__starfall__act", "mcp__computer-use"]})
                hooks = json.loads(args[args.index("--settings") + 1]).get("hooks")
                bridge = json.loads(args[args.index("--mcp-config") + 1])["mcpServers"]["starfall"]
                self.assertEqual(bool(bridge["env"]["STARFALL_LISTENER"]), bool(ticket))
                self.assertEqual(bool(hooks), bool(ticket))
                if hooks:
                    (rule,) = hooks["PreToolUse"]
                    self.assertRegex("mcp__computer-use__left_click", rule["matcher"])
                    # No Starfall to ask here: the action is blocked, not let through.
                    env = {**os.environ, "HOME": str(home), "STARFALL_LISTENER": "x"}
                    blocked = subprocess.run(["sh", "-c", rule["hooks"][0]["command"]], env=env, capture_output=True)
                    self.assertEqual(blocked.returncode, 2)
                allowed = args[args.index("--allowedTools") + 1] if ticket else ""
                self.assertNotRegex(allowed, "observe|act")


class ReuseTests(unittest.IsolatedAsyncioTestCase):
    """One Claude Code terminal (starfall_mcp.py) taking several requests."""

    async def asyncSetUp(self):
        from freefall.config import load_config

        no_background_claude(self)
        self.app = Session(load_config(), ws=AsyncMock())
        self.app.mode = "background"
        self.app.emit = AsyncMock()
        self.addAsyncCleanup(self.app.close)

    def roles(self):
        return [c.kwargs["role"].partition(":")[0] for c in self.app.emit.await_args_list if "role" in c.kwargs]

    async def queue(self, text):
        ticket = str(uuid.uuid4()).upper()
        await self.app.queue_widget(ticket, text)
        if self.app.widget_run:
            await asyncio.wait([self.app.widget_run])
        return ticket

    def terminal(self, ticket):
        """The bridge of a terminal opened for `ticket`, calling this session."""
        with patch.dict("os.environ", STARFALL_WIDGET_ID=ticket):
            tools = runpy.run_path(str(BRIDGE))
        state = tools["next_request"].__globals__
        state["request"] = lambda op, **data: self.app.call(op, **data)
        state["RETRY_S"] = 0.01
        return SimpleNamespace(**tools, state=state)

    async def waiting(self, terminal):
        """A widget_next call that has reached the app and waits there."""
        task = asyncio.create_task(terminal.next_request(AsyncMock()))
        async with asyncio.timeout(5):
            while terminal.listener not in self.app.widget_waiters:
                await asyncio.sleep(0)
        return task

    async def test_same_terminal_takes_the_next_request(self):
        first = await self.queue("one")
        t = self.terminal(first)
        self.assertEqual(await t.next_request(AsyncMock()), (first, "one"))
        self.assertIn("widget_next", await t.widget_answer("1", first))
        waiting = await self.waiting(t)
        second = await self.queue("two")
        self.assertEqual(await waiting, (second, "two"))
        await self.app.widget_handoff
        self.assertEqual(self.roles(), ["ready", "answer", "reused"])
        # A late answer for the first request never reaches the second.
        with self.assertRaisesRegex(ValueError, "Stopped"):
            await t.widget_answer("late", first)
        await t.widget_answer("2", second)
        self.app.emit.assert_awaited_with("starfall.widget", role="answer:" + second, text="2", final=True)

    async def test_stop_then_next_request(self):
        first = await self.queue("one")
        t = self.terminal(first)
        await t.next_request(AsyncMock())
        await self.app.stop()
        waiting = await self.waiting(t)
        second = await self.queue("two")
        self.assertEqual(await waiting, (second, "two"))
        for call in (t.widget_answer("late", first), t.observe(first), t.observe(""), t.observe()):
            with self.assertRaisesRegex(ValueError, "Stopped"):
                await call

    async def test_action_needs_a_screen_of_its_own_request(self):
        t = self.terminal(await self.queue("one"))
        t.state["last"] = (time.monotonic(), self.app.id, [4, 4], "old")
        with self.assertRaisesRegex(ValueError, "Observe again"):
            await t.act("click 1 1", "new")

    async def test_closed_terminal_falls_back_to_a_new_one(self):
        with patch("freefall.server.session.WIDGET_HANDOFF_S", 0.05):
            gone = asyncio.create_task(self.app.call("widget_wait", listener="gone"))
            await asyncio.sleep(0)
            ticket = await self.queue("one")
            await self.app.widget_handoff
        self.assertEqual(await gone, {"ticket": ticket})
        self.assertEqual(self.roles(), ["ready"])
        # The terminal that missed it cannot take it back from the new one.
        with self.assertRaisesRegex(ValueError, "Another"):
            await self.app.call("widget_input", widget_id=ticket, listener="gone")
        t = self.terminal(ticket)
        self.assertEqual(await t.next_request(AsyncMock()), (ticket, "one"))
        for op in ("widget_input", "widget_answer", "starfall_observe", "starfall_act"):
            with self.assertRaisesRegex(ValueError, "Another"):
                await self.app.call(op, widget_id=ticket, listener="gone", answer="x")

    async def test_quick_follow_up_waits_for_the_terminal_that_just_answered(self):
        first = await self.queue("one")
        t = self.terminal(first)
        await t.next_request(AsyncMock())
        await t.widget_answer("1", first)
        second = await self.queue("two")  # before Claude calls widget_next again
        with self.assertRaisesRegex(ValueError, "Another"):
            await self.app.call("widget_input", widget_id=second, listener="other")
        self.assertEqual(await t.next_request(AsyncMock()), (second, "two"))
        await self.app.widget_handoff
        self.assertEqual(self.roles(), ["ready", "answer", "reused"])

    async def test_quick_follow_up_opens_a_new_terminal_if_the_last_one_is_gone(self):
        with patch("freefall.server.session.WIDGET_RETURN_S", 0.05):
            first = await self.queue("one")
            t = self.terminal(first)
            await t.next_request(AsyncMock())
            await t.widget_answer("1", first)
            await self.queue("two")
            await self.app.widget_handoff
        self.assertEqual(self.roles(), ["ready", "answer", "ready"])

    async def test_request_between_two_waits(self):
        first = await self.queue("one")
        t = self.terminal(first)
        await t.next_request(AsyncMock())
        await t.widget_answer("1", first)
        self.app.widget_back = 0.0  # long after the answer
        with patch("freefall.server.session.WIDGET_WAIT_S", 0.01):
            self.assertEqual(await self.app.call("widget_wait", listener=t.listener), {"ticket": None})
        second = await self.queue("two")
        self.assertEqual(await t.next_request(AsyncMock()), (second, "two"))
        await self.app.widget_handoff
        self.assertEqual(self.roles()[-1], "reused")

    async def test_another_waiting_terminal_is_tried_before_a_new_one(self):
        t = self.terminal("old")
        waiting = await self.waiting(t)
        gone = asyncio.create_task(self.app.call("widget_wait", listener="gone"))
        await asyncio.sleep(0)
        with patch("freefall.server.session.WIDGET_HANDOFF_S", 0.05):
            ticket = await self.queue("one")
            self.assertEqual(await gone, {"ticket": ticket})
            self.assertEqual(await waiting, (ticket, "one"))
            await self.app.widget_handoff
        self.assertEqual(self.roles(), ["reused"])
        with self.assertRaisesRegex(ValueError, "Another"):
            await self.app.call("widget_input", widget_id=ticket, listener="gone")

    async def test_moving_on_without_an_answer_ends_the_request(self):
        first = await self.queue("one")
        t = self.terminal(first)
        await t.next_request(AsyncMock())
        other = asyncio.create_task(self.app.call("widget_wait", listener="other"))
        await asyncio.sleep(0)
        self.assertIsNotNone(self.app.widget_request)  # only its own terminal ends it
        waiting = await self.waiting(t)
        self.assertIsNone(self.app.widget_request)
        self.assertEqual(self.roles(), ["ready", "answer"])
        with self.assertRaisesRegex(ValueError, "Stopped"):
            await t.widget_answer("late", first)
        second = await self.queue("two")
        self.assertEqual(await waiting, (second, "two"))
        await self.app.close()
        await other

    async def test_reading_a_request_is_retried_when_the_app_is_not_reached(self):
        t = self.terminal("T")
        request = t.state["request"] = AsyncMock(side_effect=[OSError(), TimeoutError(), "text"])
        self.assertEqual(await t.next_request(AsyncMock()), ("T", "text"))
        self.assertEqual({c.args[0] for c in request.await_args_list}, {"widget_input"})

    async def test_action_outlasts_the_confirmation_in_the_app(self):
        t = self.terminal("T")
        self.assertGreater(t.state["ACT_S"], 60 + 10)  # dispatch.py asks for up to 60 s
        t.state["last"] = (time.monotonic(), "s", [4, 4], "T")
        t.state["request"] = AsyncMock(side_effect=TimeoutError())
        with self.assertRaisesRegex(ValueError, "may still have run"):
            await t.act("click 1 1", "T")

    @unittest.skipIf(sys.platform == "win32", "the control socket is a Unix socket")
    async def test_computer_use_follows_the_request(self):
        """starfall_check.py against the real control socket: allowed only while this terminal's request is live."""
        from freefall.server import Hub

        async def check(listener):
            env = {**os.environ, "HOME": home, "STARFALL_LISTENER": listener}
            run = await asyncio.create_subprocess_exec(
                sys.executable, str(BRIDGE.with_name("starfall_check.py")), env=env, stderr=asyncio.subprocess.DEVNULL
            )
            return await run.wait()

        with tempfile.TemporaryDirectory(dir="/tmp") as home:
            Path(home, ".freefall").mkdir(mode=0o700)
            hub = SimpleNamespace(sessions={self.app}, _control_tasks=set())
            server = await asyncio.start_unix_server(
                lambda r, w: Hub.control(hub, r, w), str(Path(home, ".freefall/control-8765.sock"))
            )
            async with server:
                ticket = await self.queue("one")
                self.assertEqual(await check("t"), 2)  # not read yet
                await self.app.call("widget_input", widget_id=ticket, listener="t")
                self.assertEqual([await check("t"), await check("other")], [0, 2])
                await self.app.stop()
                self.assertEqual(await check("t"), 2)
                await self.app.call("widget_input", widget_id=await self.queue("two"), listener="t")
                self.assertEqual(await check("t"), 0)
                self.app.widget_request.expires = 0
                self.assertEqual(await check("t"), 2)

    async def test_stop_during_hand_off(self):
        waiting = asyncio.create_task(self.app.call("widget_wait", listener="a"))
        await asyncio.sleep(0)
        ticket = await self.queue("one")
        handoff = self.app.widget_handoff
        await self.app.stop()
        await asyncio.gather(handoff, return_exceptions=True)
        await waiting
        self.assertEqual(self.roles(), [])
        with self.assertRaisesRegex(ValueError, "Stopped"):
            await self.app.call("widget_input", widget_id=ticket, listener="a")

    async def test_prefers_the_terminal_used_last(self):
        t = self.terminal(await self.queue("one"))
        await t.widget_answer("1", (await t.next_request(AsyncMock()))[0])
        waiting = await self.waiting(t)
        other = asyncio.create_task(self.app.call("widget_wait", listener="other"))
        await asyncio.sleep(0)
        await self.queue("two")
        self.assertEqual((await waiting)[1], "two")
        self.assertFalse(other.done())
        await self.app.close()
        self.assertEqual(await other, {"ticket": None})

    async def test_wait_survives_a_restart_and_ends(self):
        t = self.terminal("expired")
        replies = [ValueError("Stopped"), ValueError("Open Starfall first"), OSError(), {"ticket": None}]
        request = t.state["request"] = AsyncMock(side_effect=[*replies, {"ticket": "T"}, "text"])
        self.assertEqual(await t.next_request(AsyncMock()), ("T", "text"))
        self.assertEqual(request.await_count, 6)
        t.state["NEXT_WAIT_S"] = 0
        self.assertIsNone(await t.next_request(AsyncMock()))

    async def test_session_opened_by_hand_has_no_widget_tools(self):
        with patch.dict("os.environ", STARFALL_WIDGET_ID=""):
            tools = runpy.run_path(str(BRIDGE))
        self.assertNotIn("widget_next", tools)
        self.assertEqual(tools["owned"](""), {})


class BackgroundTests(unittest.IsolatedAsyncioTestCase):
    """Claude Code run by Starfall without a window (server/claude_code.py)."""

    async def asyncSetUp(self):
        from freefall.config import load_config

        self.app = Session(load_config(), ws=AsyncMock())
        self.app.mode, self.app.modes, self.app.platform = "background", ["background"], "macos"
        self.app.confirmations = False  # the app's own switch must not matter here
        self.app.fresh = AsyncMock()
        frame = SimpleNamespace(seq=1, width=4, height=4, b64=lambda: "screen")
        self.app.ring = Mock()
        self.app.ring.newest.return_value = frame
        self.app.ring.wait_for = AsyncMock(return_value=frame)
        self.raw = AsyncMock(return_value=["done"])
        self.app.brain = lambda: SimpleNamespace(raw=self.raw)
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

    async def run_request(self, work):
        """Queue a request whose Claude Code does `work(call)`; returns the ticket."""
        ticket = str(uuid.uuid4()).upper()

        async def answer(cli, text, ticket, listener, timeout):
            return await work(lambda op, **a: self.app.call(op, widget_id=ticket, listener=listener, **a))

        with patch("freefall.server.claude_code.answer", answer):
            await self.app.queue_widget(ticket, "request")
            await asyncio.wait([self.app.widget_run])
        return ticket

    def asked(self):
        return [d["summary"] for k, d in self.events if k == "confirm.request"]

    def widget(self):
        return [(d["role"], d["text"]) for k, d in self.events if k == "starfall.widget"]

    async def test_every_share_and_action_asks(self):
        async def work(call):
            for _ in range(2):
                self.assertEqual((await call("starfall_observe"))["jpeg"], "screen")
                await call("starfall_act", session=self.app.id, size=[4, 4], lines=["click 1 2"])
            return "끝"

        ticket = await self.run_request(work)
        self.assertEqual(self.asked(), ["Claude에 현재 화면 공유", "Claude: 클릭 1 2"] * 2)
        self.assertEqual(self.raw.await_count, 2)
        self.assertEqual(self.widget(), [("answer:" + ticket, "끝")])  # no terminal
        self.assertIsNone(self.app.widget_request)

    async def test_opening_an_app_asks_and_runs(self):
        async def work(call):
            await call("starfall_act", session=self.app.id, size=[4, 4], lines=['open "Calculator"'])
            return "끝"

        await self.run_request(work)
        self.assertEqual(self.asked(), ['Claude: 열기 "Calculator"'])
        (request,) = [d for k, d in self.events if k == "confirm.request"]
        self.assertNotIn("cmd_id", request)  # the app: a panel that waits the full time, not Settings' few seconds
        self.raw.assert_awaited_once_with(['open "Calculator"'])

    async def test_declined_or_unanswered_shares_nothing(self):
        async def work(call):
            for op, args in (("starfall_observe", {}), ("starfall_act", dict(session=self.app.id, size=[4, 4], lines=["click 1 2"]))):
                with self.assertRaisesRegex(ValueError, "declined"):
                    await call(op, **args)
            return "거절됨"

        for self.reply in (False, None):
            with patch.dict("freefall.server.session.WIDGET_ASK_S", starfall_observe=0.01, starfall_act=0.01):
                await self.run_request(work)
        self.app.ring.wait_for.assert_not_awaited()
        self.raw.assert_not_awaited()
        self.assertEqual([t for _, t in self.widget()], ["거절됨"] * 2)

    async def test_stop_while_asking(self):
        self.reply = None
        seen = []

        async def work(call):
            asking = asyncio.create_task(call("starfall_act", session=self.app.id, size=[4, 4], lines=["click 1 2"]))
            while not self.asked():
                await asyncio.sleep(0)
            stopping = asyncio.create_task(self.app.stop())
            try:
                await asyncio.sleep(5)
            except asyncio.CancelledError:
                seen.append("cancelled")
                self.app.resolve(self.events[-1][1].get("confirm_id") or self.confirm_id(), True)  # a late yes
                with self.assertRaisesRegex(ValueError, "Stopped"):
                    await asking
                raise
            finally:
                await asyncio.sleep(0)
                self.stopping = stopping

        await self.run_request(work)
        await self.stopping
        self.assertEqual(seen, ["cancelled"])
        self.raw.assert_not_awaited()
        self.assertEqual(self.widget(), [])

    def confirm_id(self):
        return next(d["confirm_id"] for k, d in self.events if k == "confirm.request")

    async def test_failure_is_told_and_frees_the_widget(self):
        async def work(call):
            raise RuntimeError("limit reached")

        await self.run_request(work)
        self.assertIn("limit reached", self.widget()[0][1])
        self.assertIsNone(self.app.widget_request)

    async def test_not_signed_in_opens_the_terminal(self):
        with patch("freefall.server.claude_code.ready", AsyncMock(return_value=None)):
            ticket = await self.run_request(None)
        self.assertEqual(self.widget(), [("ready:" + ticket, "")])

    def test_command_is_closed_off(self):
        from freefall.server import claude_code

        with patch.object(claude_code, "bridge", return_value=BRIDGE):
            args = claude_code.command("claude", "T", "L")
        for flag in ("--setting-sources=", "--strict-mcp-config", "--tools=", "--no-session-persistence"):
            self.assertIn(flag, args)
        config = next(a for a in args if a.startswith("--mcp-config=")).partition("=")[2]
        (server,) = json.loads(config)["mcpServers"].values()
        with patch.dict("os.environ", server["env"]):
            tools = runpy.run_path(server["args"][-1])
        self.assertNotIn("widget_next", tools)
        self.assertIn('open "App name"', tools["act"].__doc__)
        self.assertEqual(tools["owned"](""), dict(widget_id="T", listener="L"))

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
                state = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
                self.assertTrue(not state or state.startswith("Z"), (pid, state))
