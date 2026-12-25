"""Speech in Starfall: the app's own transcript, and the language the user set."""

import asyncio
import json
from types import SimpleNamespace

import pytest

from freefall.audio import local_speech as ls
from freefall.audio.early import early_enabled
from freefall.audio.stt import make_stt, voice_stays_local
from freefall.config import Config
from freefall.safety.gate import _PAYMENT_NAMES
from freefall.server import session as S


def test_apples_speech_is_local_and_needs_nothing_here(monkeypatch):
    cfg = Config(stt=ls.APPLE)
    assert ls.is_local(ls.APPLE) and voice_stays_local(cfg) and ls.problem(ls.APPLE) is None
    assert not early_enabled(cfg)
    with monkeypatch.context() as m:
        m.setattr(ls.threading, "Thread", lambda **k: pytest.fail("nothing to load"))
        ls.preload(ls.APPLE)
    with pytest.raises(ls.LocalSpeechError):
        asyncio.run(make_stt(ls.APPLE, cfg).transcribe(b"\0" * 9600, 24000))


@pytest.mark.parametrize(
    "spec, hint, told",
    [
        ("whisper:turbo", "ko", {"language": "ko"}),
        ("whisper:turbo", "", {}),
        ("canary:180m-flash", "ko", {"language": "en"}),
        ("canary:180m-flash", "fr", {"language": "fr"}),
    ],
)
def test_the_language_the_user_set_reaches_the_model(spec, hint, told):
    np = pytest.importorskip("numpy")
    m = ls.Model.__new__(ls.Model)
    seen = {}
    m.np, m.spec, m.options = np, spec, {"language": "en"} if ls.MODELS[spec].languages else {}
    m.asr = SimpleNamespace(recognize=lambda wave, sample_rate, **k: seen.update(k) or "다음")
    assert m.transcribe(b"\1\0" * 24000, 24000, hint) == "다음" and seen == told


def heard(**data):
    """What the app's end of a recording starts, with a session cut down to that."""
    got = []
    s = S.Session.__new__(S.Session)
    s.cfg, s.audio, s.audio_overflow, s.early, s.transcription = (
        Config(stt=ls.APPLE),
        bytearray(b"\1\0" * 4800),
        False,
        None,
        None,
    )
    s.caption_epoch = s.caption_at = 0
    s.telemetry = s.frame_guard = None

    async def note(kind, *a, **k):
        got.append((kind, *a, *k.values()))

    s.emit = lambda type, **k: note(type, k.get("role") or k.get("code"), k.get("text") or k.get("message"))
    s.start = lambda text, user: note("start", text)
    s.stop = lambda: note("stop")
    s.queue_widget = lambda ticket, text, model: note("claude", ticket, text)
    s.transcribe = lambda pcm: note("transcribe")

    async def go():
        await s.receive(json.dumps(data))
        await s.transcription

    asyncio.run(go())
    return got


def test_the_apps_words_start_the_request_at_once():
    assert heard(type="input.audio.end", data={"text": "사파리 열어 줘"})[-1] == ("start", "사파리 열어 줘")
    assert heard(type="starfall.audio", data={"ticket": "t", "text": "다음"}) == [("claude", "t", "다음")]
    assert heard(type="input.audio.end", data={"text": ""}) == [("error", "audio", "No speech heard")]


def test_while_another_app_plays_only_words_for_starfall_count():
    assert heard(type="input.audio.end", data={"text": "오늘의 뉴스입니다", "named": True}) == [
        ("error", "audio", "No speech heard")
    ]
    assert heard(type="input.audio.end", data={"text": "스타폴 소리 줄여 줘", "named": True})[-1] == (
        "start",
        "소리 줄여 줘",
    )
    assert heard(type="input.audio.end", data={"text": "멈춰", "named": True})[-1] == ("stop",)


def test_youtubes_free_subscribe_is_no_payment():
    import re

    assert not re.search(_PAYMENT_NAMES, "침착맨을(를) 구독합니다.")
    assert re.search(_PAYMENT_NAMES, "구독하기") and re.search(_PAYMENT_NAMES, "월 9,900원 구독")


def test_an_unattended_brain_keeps_apples_speech_on():
    from freefall.cli import serve_notes

    cfg = Config(provider="chatgpt:default", stt=ls.APPLE)
    assert not [n for n in serve_notes(cfg) if "speech-to-text" in n]
    assert cfg.stt == ls.APPLE and voice_stays_local(cfg)


def test_korean_stop_words_with_an_ending_stop_too():
    from freefall.audio.utterance import is_stop

    assert all(is_stop(w) for w in ("그만해.", "멈춰 줘", "중지", "취소해", "스톱"))
    assert not any(is_stop(w) for w in ("중지 버튼 눌러 줘", "예약 취소해 줘", "그만 보고 메모장 열어 줘"))
