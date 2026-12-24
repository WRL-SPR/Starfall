import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

from freefall.server.session import Session


def test_local_caption():
    async def run():
        s = Session.__new__(Session)
        s.caption_epoch = s.caption_at = 0
        s.caption_job = None
        s.cfg = SimpleNamespace(stt="openai:whisper-1")
        s.audio = bytearray(b"\\x00\\x20" * 24000)
        s.emit = AsyncMock()
        with patch("freefall.server.session.make_stt") as make:
            make.return_value.transcribe = AsyncMock(return_value="계산기 열어 줘")
            s.preview_caption()
            assert s.caption_job is None
            s.cfg.stt = "whisper:turbo"
            s.preview_caption()
            s.preview_caption()
            await s.caption_job
            make.assert_called_once()
            s.emit.assert_awaited_once_with("speech.caption", role="user", text="계산기 열어 줘", final=False)
            s.reset_caption()
            await s.render_caption(bytes(s.audio), 0)
            assert s.emit.await_count == 1

    asyncio.run(run())
