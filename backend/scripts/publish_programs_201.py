"""Однократный выпуск 2.0.1. По умолчанию ведомость и откат, запись только с --apply.

Обычный load_content при старте не переводит существующие маршруты.
Здесь загрузка десяти версий v2 и переключение незавершённых v1 атомарны.
"""
from __future__ import annotations

import argparse
from collections import Counter
from pathlib import Path

from sqlalchemy import select
from sqlalchemy.orm import Session

from app import models as m, programs
from app.config import settings
from app.content_loader import load_module
from app.database import engine

CODES = ("ANX", "BURN", "REAL", "BOUND", "PARA", "RIGHT", "SELF", "PROCR", "VOPREKI", "LIFE")
OLD = {code + "_V1": code for code in ("ANX", "BOUND", "REAL")}


def migrate_open(db: Session) -> Counter:
    """Сохраняем id, неделю, день, утреннюю сессию и историю. Завершённые не меняем."""
    counts = Counter()
    routes = db.scalars(select(m.Enrollment).where(
        m.Enrollment.module_code.in_(OLD),
        m.Enrollment.status.in_(("active", "selfcheck_due")),
    ).with_for_update()).all()
    for route in routes:
        code = OLD[route.module_code]
        previous = db.get(m.Module, route.module_code)
        if previous.schema_version != 1 or previous.program_code != code:
            raise ValueError(f"Неверная исходная версия {route.module_code}")
        if not (1 <= route.current_week <= 6 and 1 <= route.current_day <= 7):
            raise ValueError(f"Недопустимая позиция в {code}")
        if db.scalar(select(m.Enrollment.id).where(
            m.Enrollment.user_id == route.user_id, m.Enrollment.mode == route.mode,
            m.Enrollment.module_code == code, m.Enrollment.status != "completed",
        )) is not None:
            raise ValueError(f"Уже есть второй открытый маршрут {code}")
        route.module_code = code
        # Такой же пропуск, как POST /program-test с пустыми ответами. Результаты не придумываем.
        # Если человек только записался, ему доступен обычный входной тест.
        started = (route.current_week, route.current_day) != (1, 1) or db.scalar(
            select(m.DailyEntry.id).where(m.DailyEntry.enrollment_id == route.id,
                                          m.DailyEntry.morning_done.is_(True))) is not None
        if started and db.scalar(select(m.ProgramTestResult.id).where(
            m.ProgramTestResult.enrollment_id == route.id, m.ProgramTestResult.kind == "entry",
        )) is None:
            db.add(m.ProgramTestResult(enrollment_id=route.id, kind="entry", answers={}))
            counts["entry_skipped"] += 1
        counts[code] += 1
    db.flush()
    return counts


def publish(conn) -> Counter:
    # load_module и reconcile вызывают Session.commit. Контроль внешней транзакции остаётся у вызывающего.
    with Session(bind=conn, join_transaction_mode="rollback_only", expire_on_commit=False) as db:
        for code in CODES:
            path = Path(settings.content_dir) / "modules" / f"{code.lower()}.yaml"
            if load_module(db, path) != code:
                raise ValueError(f"Неверный код в {path.name}")
            row = db.get(m.Module, code)
            if (row.schema_version != 2 or row.content_version != "2.0.1"
                    or (row.source or {}).get("release") != "2026-12-23"):
                raise ValueError(f"Неожиданная версия {code}")
        for msg in programs.reconcile(db):
            if msg.startswith("ERROR"):
                raise ValueError(msg)
        if {m.code for m in programs.catalog(db)} != set(CODES):
            raise ValueError("Каталог не соответствует релизу 2.0.1")
        if conn.dialect.name == "postgresql":
            conn.exec_driver_sql("LOCK TABLE enrollments IN SHARE ROW EXCLUSIVE MODE")
        counts = migrate_open(db)
        db.commit()
        return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    with engine.connect() as conn:
        tx = conn.begin()
        if conn.dialect.name == "postgresql":
            conn.exec_driver_sql("SET LOCAL lock_timeout = '5s'")
        counts = publish(conn)
        if args.apply:
            tx.commit()
        else:
            tx.rollback()
        print("applied" if args.apply else "dry run", "2.0.1", dict(counts))


if __name__ == "__main__":
    main()
