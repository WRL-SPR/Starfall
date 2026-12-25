import asyncio
import json

from freefall import instant
from freefall.server.session import Session
from freefall.elements import ElementStore


def test_ko_open():
    for phrase, name in [
        ("계산기 앱을 열어 줘.", "Calculator"),
        ("시스템 설정 열어줘", "System Settings"),
        ("사파리를 켜 주세요", "Safari"),
    ]:
        assert instant.match(phrase, platform="macos").text == name
        assert instant.match(phrase, platform="windows") is None
    for text in ["계산기를 열어서 100 곱하기 100을 실행해줘", "계산기 열지마", "메일 보내줘"]:
        assert instant.match(text, platform="macos") is None


def test_opened_controls_scope():
    s = Session.__new__(Session)
    s.owner, s.local, s.mode, s.platform, s.capture_mode, s.target_app = (
        True,
        False,
        "background",
        "macos",
        "screen",
        None,
    )
    s.current, s.user_tasks, s.frames_held = 1, {1}, None
    s.elements = ElementStore()
    for key, value in [
        ("owner", False),
        ("local", True),
        ("mode", "drive"),
        ("mode", "guide"),
        ("target_app", "Notes"),
        ("capture_mode", "app"),
    ]:
        orig = getattr(s, key)
        setattr(s, key, value)
        assert not s.opened_controls()
        setattr(s, key, orig)
    assert s.opened_controls()
    msg = json.dumps(
        dict(
            type="ax.elements",
            data=dict(
                table="e1",
                frame_seq=1,
                frame=[800, 600],
                elements=[dict(role="AXButton", label="등호", n=1, x=10, y=10, w=35, h=35)],
            ),
        )
    )
    s.current = None
    asyncio.run(s.receive(msg))
    assert s.elements.latest is None
    s.current = 1
    asyncio.run(s.receive(msg))
    assert s.elements.latest.get(1)["label"] == "등호"


def test_calculation_scope():
    from freefall.calculator import parse

    assert parse("계산기를 열어서 47 더하기 36을 계산하고 결과를 확인해 줘") == ("47", "+", "36", "83")
    assert parse("계산기 앱을 열어서 백 곱하기 백을 실행해줘") == ("100", "×", "100", "10000")
    assert parse("계산기에서 이십삼 더하기 십구를 계산해 줘")[-1] == "42"
    for phrase in (
        "계산기에서 3/0 해줘",
        "계산기에서 4/3 해줘",
        "계산기에서 1+1 해줘 그리고 전송",
        "1+1",
        "계산기에서 1 2+3 해줘",
    ):
        assert parse(phrase) is None


def test_calculator_modal():
    from freefall.calculator import controls
    from types import SimpleNamespace

    t = SimpleNamespace(
        truncated=False, elements={1: dict(role="AXButton", label="등호"), 2: dict(role="AXStaticText", value="10,000")}
    )
    assert controls(t) == ({"등호": 1}, ["10000"])
    t.elements[3] = dict(role="AXButton", label="등호")
    assert controls(t)[0]["등호"] is None
    t.elements[3]["layer"] = "dialog"
    assert controls(t) == ({}, [])


def test_verified_calculation():
    from freefall.calculator import calculate
    from freefall.elements import ElementTable
    from types import SimpleNamespace

    async def run():
        store = ElementStore()

        def update(*values):
            els = {
                n: dict(role="AXButton", label=k)
                for n, k in enumerate(["등호", "더하기", "4", "7", "3", "6", "지우기"], 1)
            }
            els.update({10 + i: dict(role="AXStaticText", value=v) for i, v in enumerate(values)})
            store.put(ElementTable("id", 1, 100, 100, els))

        update("47 + 36", "83")
        steps = [([3, 4, 2, 5, 6], ["47 + 36"]), ([1], ["47 + 36", "83"])]

        async def raw(lines, *, pinned):
            assert pinned is store.latest
            ids, values = steps.pop(0)
            assert lines == (["press escape"] if ids is None else [f"press #{n}" for n in ids])
            brain.timings.extend(SimpleNamespace(extra={}) for n in lines)
            update(*values)

        brain = SimpleNamespace(elements=store, timings=[], raw=raw, interrupted=asyncio.Event())
        assert await calculate(brain, "계산기에서 47+36 계산해줘") == "47 + 36 = 83"
        assert not steps
        update("47 + 36")
        steps.extend([(None, ["47 +"]), (None, ["0"]), ([3, 4, 2, 5, 6], ["47 + 36"]), ([1], ["47 + 36", "83"])])
        assert await calculate(brain, "계산기에서 47+36 계산해줘") == "47 + 36 = 83"
        assert not steps

    asyncio.run(run())


def test_spoken_korean_numbers():
    from freefall.calculator import parse

    for phrase in (
        "계산기에서 20셋 더하기 19 계산해줘.",
        "계산기에서 스물셋 더하기 열아홉 계산해 줘",
        "계산기에서 스물 셋 더하기 10아홉 계산해줘",
    ):
        assert parse(phrase) == ("23", "+", "19", "42")
    assert parse("계산기에서 아흔아홉 빼기 여든둘을 계산해줘")[-1] == "17"
    for text in ("21셋", "100셋", "스물셋넷", "20,셋,전송"):
        assert parse(f"계산기에서 {text} 더하기 19 계산해줘") is None


def test_browser_lookup():
    from freefall.brain.loop import browser_lookup_request, search_page

    for phrase in ["맥의 단축키를 찾아줄래?", "브라우저에서 애플 단축키를 검색해 줘", "인터넷에서 날씨 찾아줘"]:
        assert browser_lookup_request(phrase)
    for phrase in [
        "맥 단축키를 검색하지 마",
        "파일 찾아 줘",
        "메모에 맥 단축키를 찾아줘 입력해",
        "인터넷에서 내 비밀번호 찾아줘",
    ]:
        assert not browser_lookup_request(phrase)
    assert search_page("https://www.google.com/search?q=mac+keyboard")
    assert search_page("https://search.naver.com/search.naver?query=mac")
    for page in [
        "https://support.apple.com/ko-kr/102650",
        "https://www.google.com/search?q=",
        "https://www.google.com.example.org/search?q=mac",
    ]:
        assert not search_page(page)
