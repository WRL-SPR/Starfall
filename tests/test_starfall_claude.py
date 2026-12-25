import unittest
import runpy
import uuid
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock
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
        self.assertEqual((await self.observe_during(nothing, widget_id=self.ticket))["jpeg"], "screen")
        for change in (self.app.stop, answered, replaced):
            await self.app.queue_widget(self.ticket, "first")
            with self.assertRaisesRegex(ValueError, "Stopped"):
                await self.observe_during(change, widget_id=self.ticket)
        # A session opened from the menu has no ticket; stop revokes it too.
        with self.assertRaisesRegex(ValueError, "Stopped"):
            await self.observe_during(self.app.stop)
