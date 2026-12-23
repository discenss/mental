"""Однократный переход на новые тексты с сохранением текущего шага."""
from sqlalchemy import select

from app import main, models as m
from app.database import SessionLocal
from scripts.publish_programs_201 import migrate_open


def test_real_continuations_reach_the_client():
    with SessionLocal() as db:
        for code, heading in (
            ("TEXT_REAL_W1_T3", "Что я всё-таки могу выбрать?"),
            ("TEXT_REAL_W2_T2", "Почему бывает трудно прислушаться к себе?"),
        ):
            parts = main.text_resolve(code, db=db)["parts"]
            assert parts[1].startswith(heading)


def test_switch_only_unfinished_routes_and_keep_history():
    with SessionLocal() as db:
        user = m.User()
        db.add(user)
        db.flush()
        evening = m.Enrollment(user_id=user.id, module_code="BOUND_V1", current_week=2, current_day=3)
        fresh = m.Enrollment(user_id=user.id, module_code="ANX_V1")
        archived = m.Enrollment(user_id=user.id, module_code="REAL_V1", status="completed")
        week = m.Enrollment(user_id=user.id, module_code="REAL_V1", status="selfcheck_due",
                            current_week=3, current_day=7)
        first = m.Enrollment(user_id=user.id, module_code="BOUND_V1", mode="test")
        db.add_all([evening, fresh, archived, week, first])
        db.flush()
        db.add_all([
            m.DailyEntry(enrollment_id=evening.id, week_n=2, day_n=3, morning_done=True),
            m.DailyEntry(enrollment_id=first.id, week_n=1, day_n=1, morning_done=True),
            m.JournalEntry(user_id=user.id, module_code="BOUND_V1", source_type="note", text="Запись"),
        ])
        db.flush()
        before = main.journal_list({"module_code": "BOUND"}, user.id, db)["entries"]
        assert len(before) == 1
        migrate_open(db)
        assert not migrate_open(db)
        assert archived.module_code == "REAL_V1"
        assert evening.module_code == first.module_code == "BOUND"
        steps = main.day_steps(evening.id, user.id, db)
        assert (steps["schema"], steps["week"], steps["day"], steps["session"]) == (2, 2, 3, "evening")
        assert len([s for s in steps["steps"] if s["kind"] == "free_text"]) == 2
        assert main.day_steps(first.id, user.id, db)["session"] == "evening"
        assert main.day_steps(fresh.id, user.id, db)["kind"] == "entry"
        assert main.day_steps(week.id, user.id, db)["status"] == "selfcheck_due"
        assert main.journal_list({"module_code": "BOUND"}, user.id, db)["entries"] == before
        answers = db.scalars(select(m.ProgramTestResult).join(m.Enrollment).where(
            m.Enrollment.user_id == user.id)).all()
        assert len(answers) == 3
        assert all(a.kind == "entry" and a.answers == {} for a in answers)
