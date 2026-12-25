import asyncio
import json

from freefall import instant
from freefall.server.session import Session
from freefall.elements import ElementStore


def test_ko_open():
    for phrase, name in [("계산기 앱을 열어 줘.", "Calculator"), ("시스템 설정 열어줘", "System Settings"), ("사파리를 켜 주세요", "Safari")]:
        assert instant.match(phrase, platform="macos").text == name
        assert instant.match(phrase, platform="windows") is None
    for text in ["계산기를 열어서 100 곱하기 100을 실행해줘", "계산기 열지마", "메일 보내줘"]:
        assert instant.match(text, platform="macos") is None


def test_opened_controls_scope():
    s = Session.__new__(Session)
    s.owner, s.local, s.mode, s.platform, s.capture_mode, s.target_app = True, False, "background", "macos", "screen", None
    s.current, s.user_tasks, s.frames_held = 1, {1}, None
    s.elements = ElementStore()
    for key, value in [('owner',False),('local',True),('mode','drive'),('mode','guide'),('target_app','Notes'),('capture_mode','app')]:
        orig = getattr(s,key)
        setattr(s,key,value)
        assert not s.opened_controls()
        setattr(s,key,orig)
    assert s.opened_controls()
    msg = json.dumps(dict(type="ax.elements", data=dict(table="e1", frame_seq=1, frame=[800,600],
                         elements=[dict(role="AXButton",label="등호",n=1,x=10,y=10,w=35,h=35)])))
    s.current = None
    asyncio.run(s.receive(msg))
    assert s.elements.latest is None
    s.current = 1
    asyncio.run(s.receive(msg))
    assert s.elements.latest.get(1)["label"] == "등호"
