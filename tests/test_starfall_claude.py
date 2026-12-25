import asyncio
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

class WidgetTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        from freefall.config import load_config
        from freefall.audio.local_speech import MODELS
        self.ticket = str(uuid.uuid4()).upper()
        self.app = Session(load_config(), ws=AsyncMock())
        self.app.mode = "background"
        self.app.cfg.stt = next(iter(MODELS))
        self.app.emit = AsyncMock()
        self.app.start = AsyncMock()

    async def test_message(self):
        import json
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


class ReuseTests(unittest.IsolatedAsyncioTestCase):
    """One Claude Code terminal (starfall_mcp.py) taking several requests."""

    async def asyncSetUp(self):
        from freefall.config import load_config

        self.app = Session(load_config(), ws=AsyncMock())
        self.app.mode = "background"
        self.app.emit = AsyncMock()
        self.addAsyncCleanup(self.app.close)

    def roles(self):
        return [c.kwargs["role"].partition(":")[0] for c in self.app.emit.await_args_list if "role" in c.kwargs]

    async def queue(self, text):
        ticket = str(uuid.uuid4()).upper()
        await self.app.queue_widget(ticket, text)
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
