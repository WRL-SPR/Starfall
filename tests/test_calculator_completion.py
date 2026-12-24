from freefall.brain.prompt import system_prompt


def test_calculator_completion_scope():
    marker = "visible equals (=)"
    for space in ("pixels", "norm1000"):
        for guide in (True, False):
            for app in (True, False):
                prompt = system_prompt(space, platform="macos", app_client=app, guide=guide, language="ko")
                assert (marker in prompt) == (app and not guide)
    assert marker not in system_prompt(platform="windows", app_client=True)
