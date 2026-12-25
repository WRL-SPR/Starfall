import unittest
import runpy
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
                              emit=AsyncMock(), frames_held=None, fresh=AsyncMock(), id="a")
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
