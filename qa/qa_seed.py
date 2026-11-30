"""Засев локальной БД для QA-прогона (#54): контент + QA-пользователи в нужных состояниях.

Запуск (из backend/, с DATABASE_URL на ЧИСТУЮ базу и JWT_SECRET):
    python ../qa/qa_seed.py --out /tmp/verge-qa/scenarios.json

Каждый сценарий — отдельный пользователь с enrollment mode='test' в заданной точке
программы. В JSON — токен и описание; UI-тест (ios/Verge/UITests) читает его и
открывает приложение под каждым пользователем. Данные синтетические.
"""
from __future__ import annotations

import argparse
import json
import sys
import tempfile
from datetime import timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT / "backend"), str(ROOT / "qa")]

import yaml  # noqa: E402
from sqlalchemy import select  # noqa: E402

from app import models as m  # noqa: E402
from app.database import SessionLocal  # noqa: E402
from app.content_loader import load_module  # noqa: E402
from app.services import auth, clock, progression  # noqa: E402
import release_reader  # noqa: E402

V2_CODE = "QAANX"
V2_SOURCE = ROOT / "materials/releases/2026-11-23/VERGE_TREVOGA_RELEASE_2026-11-20.md"
V1_CODE = "ANX"

# Синтетические ответы — чтобы История и Путь были не пустыми.
REFLECTIONS = [
    ["Заметила, что тревога начинается с плеч, а потом уже мысли.",
     "Пока не понимаю, почему вечером сильнее, чем утром."],
    ["Сравнила два случая: в одном доделала дело, в другом бросила.",
     "Хочу раньше замечать, когда начинаю всё перепроверять."],
    ["Когда сердце бьётся чаще, я сразу думаю, что со мной что-то не так.",
     ""],
]
TASK_ANSWER = "Вчера перед звонком начальнику: напряжение в плечах и мысль «сейчас будет разнос»."

# key: (программа, неделя, день, что сделать после перемотки, подпись для галереи)
SCENARIOS: list[dict] = [
    {"key": "onboarding", "program": None, "title": "Онбординг: пользователь без программы"},
    {"key": "v2_entry_test", "program": V2_CODE, "goto": "entry",
     "title": "v2 · Входной тест программы"},
    {"key": "v2_w1d1_morning", "program": V2_CODE, "goto": (1, 1),
     "title": "v2 · Неделя 1, день 1 · утро (часть 1 из 2, шаги задания)"},
    {"key": "v2_w1d1_evening", "program": V2_CODE, "goto": (1, 1), "open": True,
     "title": "v2 · Неделя 1, день 1 · вечер (закрытие дня)"},
    {"key": "v2_w1d2_morning", "program": V2_CODE, "goto": (1, 2),
     "title": "v2 · Неделя 1, день 2 · часть 2 из 2, вчерашняя часть свёрнута"},
    {"key": "v2_w1d7_morning", "program": V2_CODE, "goto": (1, 7),
     "title": "v2 · Неделя 1, день 7 · аудио недели и блоки"},
    {"key": "v2_w1_questions", "program": V2_CODE, "goto": "w1_questions",
     "title": "v2 · Пять вопросов недели 1"},
    {"key": "v2_w6d5_morning", "program": V2_CODE, "goto": (6, 5),
     "title": "v2 · Неделя 6, день 5 · доп. блок «Готовая памятка»"},
    {"key": "v2_final_test", "program": V2_CODE, "goto": "final",
     "title": "v2 · Итоговый тест программы"},
    {"key": "v2_completed", "program": V2_CODE, "goto": "completed",
     "title": "v2 · Программа завершена"},
    {"key": "v1_anx_w1d1_morning", "program": V1_CODE, "goto": (1, 1),
     "title": "v1 (для сравнения) · ANX неделя 1, день 1 · утро"},
    # У ANX v1 нет вопросов самопроверки и зон (только маркеры) — зона недели UNKNOWN;
    # самопроверку и Путь с зонами снимаем на BOUND.
    {"key": "v1_anx_w3d2", "program": V1_CODE, "goto": (3, 2),
     "title": "v1 · ANX неделя 3 — Путь (зона недели UNKNOWN: у ANX нет самопроверки)"},
    {"key": "v1_bound_selfcheck", "program": "BOUND", "goto": "w1_questions",
     "title": "v1 · BOUND самопроверка недели 1 (маркеры + вопросы с зонами)"},
    {"key": "v1_bound_w3d2", "program": "BOUND", "goto": (3, 2), "selfcheck_preset": "mixed",
     "title": "v1 · BOUND неделя 3 — Путь с зонами прошлых недель"},
]


def load_v2(db) -> None:
    data = release_reader.read(V2_SOURCE, V2_CODE)
    with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False, encoding="utf-8") as f:
        yaml.safe_dump(data, f, allow_unicode=True, sort_keys=False)
    load_module(db, f.name)


def _days_before(target) -> int:
    if target == "entry":
        return 0
    if isinstance(target, tuple):
        w, d = target
        return (w - 1) * 7 + (d - 1)
    if target == "w1_questions":
        return 7
    return 42


def _answer_test(db, e) -> None:
    pt = progression.get_program_test(db, e)
    n = len(pt["scale"])
    # синтетика: «Иногда» / «Часто» вперемешку
    progression.submit_program_test(db, e, {q["id"]: (2 + i % 2) % n
                                            for i, q in enumerate(pt["questions"])})


def _answer_week(db, e, preset: str = "mid") -> None:
    week = db.execute(select(m.ModuleWeek).where(m.ModuleWeek.module_code == e.module_code,
                                                 m.ModuleWeek.n == e.current_week)).scalar_one()
    ans = {}
    for i, q in enumerate(sorted(week.selfcheck, key=lambda q: q.q_index)):
        n = len(q.options)
        if preset == "mixed":   # разные зоны по неделям у v1
            ans[q.q_index] = (e.current_week + i) % n
        else:
            ans[q.q_index] = min(n - 1, (i % 3) + 1)
    progression.submit_selfcheck(db, e, ans)


def goto(db, e, target, *, selfcheck_preset: str = "mid") -> None:
    """Довести enrollment до точки программы, закрывая дни синтетическими ответами."""
    total = _days_before(target)
    today = clock.today_for(e.user)
    closed = 0
    for _ in range(200):
        t = progression.get_today(db, e)
        st = t["status"]
        if st == "completed":
            return
        if st == "program_test_due":
            if target == "entry" and t["kind"] == "entry":
                return
            if target == "final" and t["kind"] == "final":
                return
            _answer_test(db, e)
            continue
        if st == "selfcheck_due":
            if target == "w1_questions" and t["week"] == 1:
                return
            _answer_week(db, e, selfcheck_preset)
            continue
        if isinstance(target, tuple) and (t["week"], t["day"]) == target:
            return
        r = REFLECTIONS[closed % len(REFLECTIONS)]
        n_q = len(t.get("reflection") or [])
        progression.complete_day(
            db, e, task_status="DONE" if closed % 4 else "PARTIAL",
            task_answer=TASK_ANSWER if closed % 2 == 0 else None,
            quiz_answer=None, reflection=(r + [""] * n_q)[:n_q],
            entry_date=today - timedelta(days=max(1, total - closed)))
        closed += 1
    raise RuntimeError(f"не дошли до {target}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="/tmp/verge-qa/scenarios.json")
    ap.add_argument("--only", nargs="*", help="ключи сценариев")
    args = ap.parse_args()

    out = []
    with SessionLocal() as db:
        if db.get(m.Module, V2_CODE) is None:
            load_v2(db)
        for sc in SCENARIOS:
            if args.only and sc["key"] not in args.only:
                continue
            u = m.User(preferred_language="ru", timezone="Europe/Kyiv")
            db.add(u); db.commit()
            db.add(m.UserIdentity(user_id=u.id, provider="qa", provider_user_id=f"qa-{sc['key']}-{u.id}"))
            db.commit()
            eid = None
            if sc["program"]:
                e = progression.enroll(db, u.id, sc["program"], mode="test")
                goto(db, e, sc["goto"], selfcheck_preset=sc.get("selfcheck_preset", "mid"))
                if sc.get("open"):
                    progression.open_day(db, e)
                db.refresh(e)
                eid = e.id
                state = f"{e.status} W{e.current_week}D{e.current_day}"
            else:
                state = "no enrollment"
            tok = auth.issue_token(u.id)["access_token"]
            out.append({"key": sc["key"], "title": sc["title"], "user_id": u.id,
                        "enrollment_id": eid, "state": state, "token": tok,
                        "onboarded": sc["program"] is not None})
            print(f"{sc['key']:<22} uid={u.id:<4} {state}")

    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps({"scenarios": out}, ensure_ascii=False, indent=2))
    print("→", args.out)


if __name__ == "__main__":
    main()
