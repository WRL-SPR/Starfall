"""A report written before the page it opened was ever seen is not taken."""

import asyncio

import pytest
from brain_host import as_brain_host
from test_brain import make


def run(monkeypatch, scripts, task):
    as_brain_host(monkeypatch, "macos")
    brain, provider, backend, _ = make(
        scripts,
        background=True,
        platform="macos",
        app_client=True,
        app_response_timeout_s=0.05,
        early_done_threshold=None,
    )
    brain.cfg.dry_run = False
    return asyncio.run(brain.run(task)), provider


@pytest.mark.parametrize("report", ['done "Could not see the page."', 'say "Could not see it."\ndone "No."'])
def test_a_report_after_open_and_wait_needs_a_look(monkeypatch, report):
    scripts = [f'open "Safari"\nwait 10\nwait 10\n{report}\n', 'done "It is on."\n']
    result, provider = run(monkeypatch, scripts, "is it on?")
    assert result.status == "done" and result.turns == 2 and result.summary == "It is on."
    assert "What you opened is on this new screenshot" in provider.calls[1]["messages"][1].content


@pytest.mark.parametrize(
    "script", ['open "Notes"\ndone "Opened."\n', 'open "Notes"\nwait 10\npress cmd+n\ndone "New note."\n']
)
def test_plain_opens_and_whole_runs_stay_one_turn(monkeypatch, script):
    result, _ = run(monkeypatch, [script], "go")
    assert result.status == "done" and result.turns == 1
