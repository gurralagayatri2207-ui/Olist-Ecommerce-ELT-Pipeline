import sys

from src import pipeline


def fake_call(codes):
    calls = []

    def call(command):
        calls.append(command[1:])
        return codes.get(command[2], 0)
    return calls, call


def test_pipeline_runs_all_steps_in_order(monkeypatch):
    calls, call = fake_call({})
    monkeypatch.setattr(pipeline.subprocess, "call", call)
    assert pipeline.main([]) == 0
    assert calls == [["-m", "src.validation"], ["-m", "src.loading", "--require-validation"], ["-m", "src.transformation"],
                     ["-m", "src.analytics", "build"]]


def test_pipeline_stops_at_first_failure_and_returns_its_code(monkeypatch):
    calls, call = fake_call({"src.loading": 1})
    monkeypatch.setattr(pipeline.subprocess, "call", call)
    assert pipeline.main([]) == 1
    assert [c[1] for c in calls] == ["src.validation", "src.loading"]


def test_pipeline_options(monkeypatch):
    calls, call = fake_call({})
    monkeypatch.setattr(pipeline.subprocess, "call", call)
    assert pipeline.main(["--skip-validate", "--full-refresh"]) == 0
    assert calls == [["-m", "src.loading"], ["-m", "src.transformation", "--full-refresh"],
                     ["-m", "src.analytics", "build"]]
    calls.clear()
    assert pipeline.main(["--from-step", "transform"]) == 0
    assert calls == [["-m", "src.transformation"], ["-m", "src.analytics", "build"]]
    calls.clear()
    assert pipeline.main(["--skip-analytics"]) == 0
    assert calls == [["-m", "src.validation"], ["-m", "src.loading", "--require-validation"], ["-m", "src.transformation"]]
    calls.clear()
    assert pipeline.main(["--from-step", "analytics"]) == 0
    assert calls == [["-m", "src.analytics", "build"]]


def test_pipeline_uses_current_interpreter(monkeypatch):
    seen = []
    monkeypatch.setattr(pipeline.subprocess, "call", lambda command: seen.append(command[0]) or 0)
    pipeline.main(["--from-step", "transform"])
    assert seen == [sys.executable, sys.executable]
