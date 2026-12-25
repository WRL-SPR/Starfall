from freefall.brain.loop import arithmetic_return, parse_line


def test_arithmetic_return():
    for task in ["39 더하기 49를 해줘", "계산기 앱을 열어서 삼십구 더하기 사십구를 계산해줘", "39+49"]:
        assert arithmetic_return(task, parse_line("press enter"))
        for line in ["press =", "press cmd+return", "click 40 60", "press 9"]:
            assert not arithmetic_return(task, parse_line(line))
    for task in ["설정 검색해줘", "39+49 검색", "계산기 열어줘", "주소를 보내"]:
        assert not arithmetic_return(task, parse_line("press return"))
