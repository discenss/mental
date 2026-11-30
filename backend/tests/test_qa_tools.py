"""QA-инструменты (#54): перемотка v2 в тестовом режиме и чтение RELEASE-файла."""
from __future__ import annotations

import sys
from pathlib import Path

import pytest
import yaml

from app import content_v2
from app import models as m
from app.content_loader import load_module
from app.database import SessionLocal
from app.services import progression, testmode
from v2_sample import sample

ROOT = Path(__file__).resolve().parents[2]
CODE = "TMV2"


@pytest.fixture(scope="module", autouse=True)
def _module(tmp_path_factory):
    f = tmp_path_factory.mktemp("tm") / "tm.yaml"
    f.write_text(yaml.safe_dump(sample(CODE), allow_unicode=True, sort_keys=False))
    with SessionLocal() as db:
        load_module(db, f)


def _enroll(db, mode="test"):
    u = m.User(preferred_language="ru", timezone="Europe/Kyiv")
    db.add(u); db.commit()
    return progression.enroll(db, u.id, CODE, mode=mode)


def test_advance_v2_program_end_to_end():
    with SessionLocal() as db:
        e = _enroll(db)
        res = testmode.run(db, e, scope="program", preset="best")
        events = [s["event"] for s in res["steps"]]
        assert events[0] == "program_test"                       # входной тест
        assert events.count("day") == 42
        assert events.count("week_questions") == 5               # недели 1–5, без зон
        assert all(s["zone"] is None for s in res["steps"] if s["event"] == "week_questions")
        assert [s["kind"] for s in res["steps"] if s["event"] == "program_test"] == ["entry", "final"]
        assert res["status"] == "completed" and "postmodule" not in res


def test_advance_v2_day_scope_answers_entry_then_one_day():
    with SessionLocal() as db:
        e = _enroll(db)
        res = testmode.run(db, e, scope="day")
        assert [s["event"] for s in res["steps"]] == ["program_test", "day"]
        assert (e.current_week, e.current_day) == (1, 2)


def test_advance_refuses_normal_mode():
    with SessionLocal() as db:
        e = _enroll(db, mode="normal")
        with pytest.raises(ValueError):
            testmode.run(db, e)


def test_release_reader_trevoga_passes_v2_validator():
    src = ROOT / "materials/releases/2026-11-23/VERGE_TREVOGA_RELEASE_2026-11-20.md"
    if not src.exists():
        pytest.skip("нет материалов релиза")
    sys.path.insert(0, str(ROOT / "qa"))
    import release_reader
    data = release_reader.read(src, "QAREAD")
    assert content_v2.check_module(data) == []
    assert data["weeks"][0]["days"][0]["title"] == "Что такое тревога"
    assert len(data["program_test"]["questions"]) == 10
