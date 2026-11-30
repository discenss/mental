"""Чтение RELEASE-файла программы (materials/releases/**.md) в словарь схемы v2.

Только для QA (#54): чтобы экраны снимались на настоящих текстах, а не на заглушках.
Это НЕ конвертер #35: разбор терпимый, ошибки формата не исправляет, а переносит
как есть — валидатор content_v2.check_module их потом покажет. Утверждённые тексты
не меняются: строки копируются дословно.
"""
from __future__ import annotations

import hashlib
import re
import sys
from pathlib import Path

WEEK_WORDS = {"первая": 1, "вторая": 2, "третья": 3, "четвёртая": 4, "четвертая": 4,
              "пятая": 5, "шестая": 6}
RE_WEEK_A = re.compile(r"^## Неделя (\d)\.?\s*(.*)$")
RE_WEEK_B = re.compile(r"^# .+ (\S+) неделя\s*$", re.I)
RE_DAY = re.compile(r"^## День (\d)\.?\s*(.*)$")
RE_NUM = re.compile(r"^\d+\.\s+(.*)$")
RE_STEP = re.compile(r"^Шаг (\d)\.\s*(.*)$")


def _paras(lines: list[str]) -> list[str]:
    out, cur = [], []
    for ln in lines:
        if ln.strip():
            t = ln.rstrip()
            if t.startswith("**") and t.endswith("**") and len(t) > 4:
                t = t[2:-2]          # в части файлов строки целиком в **…**
            cur.append(t)
        elif cur:
            out.append("\n".join(cur)); cur = []
    if cur:
        out.append("\n".join(cur))
    return [p for p in out if not p.startswith("*VERGE")]


def _sections(lines: list[str], level: str) -> list[tuple[str, list[str]]]:
    """Разбить на (заголовок, строки) по заголовкам уровня level ('###')."""
    head, cur, out = "", [], []
    for ln in lines:
        if ln.startswith(level + " "):
            out.append((head, cur)); head, cur = ln[len(level) + 1:].strip(), []
        else:
            cur.append(ln)
    out.append((head, cur))
    return out


def _scale_and_questions(lines: list[str]) -> tuple[str, list[str], list[str]]:
    """Вступление, варианты ответа (маркированный список) и нумерованные вопросы."""
    intro, scale, qs = [], [], []
    for p in _paras(lines):
        if p.startswith("- "):
            scale.append(p[2:].strip().rstrip("."))
        elif RE_NUM.match(p):
            qs.append(RE_NUM.match(p).group(1).strip())
        elif p not in ("Варианты ответа",) and not p.startswith("Как часто"):
            intro.append(p)
    return "\n\n".join(intro), scale, qs


def read(path: str | Path, code: str) -> dict:
    path = Path(path)
    raw = path.read_text(encoding="utf-8")
    lines = raw.splitlines()
    name = next((ln[2:].strip() for ln in lines if ln.startswith("# ")), code)

    # 1) нарезка на шапку и недели
    head, weeks_raw, cur = [], [], None
    i = 0
    while i < len(lines):
        ln = lines[i]
        ma, mb = RE_WEEK_A.match(ln), RE_WEEK_B.match(ln)
        if ma or (mb and mb.group(1).lower() in WEEK_WORDS):
            n = int(ma.group(1)) if ma else WEEK_WORDS[mb.group(1).lower()]
            title = ma.group(2).strip() if ma else ""
            cur = {"n": n, "title": title, "lines": []}
            weeks_raw.append(cur)
        elif cur is None:
            head.append(ln)
        else:
            cur["lines"].append(ln)
        i += 1

    # 2) шапка: «О программе», входной тест
    passport, test = "", {}
    for h, body in _sections(head, "##"):
        if h.startswith("О программе"):
            passport = "\n\n".join(p for p in _paras(body) if not p.startswith("###"))
        elif h.startswith("Входной тест"):
            intro, scale, qs = _scale_and_questions(body)
            test = {"title": h, "intro": intro, "scale": scale,
                    "questions": [{"id": f"T{k}", "text": q} for k, q in enumerate(qs, 1)]}

    weeks, texts, audio, outro = [], [], [], None
    for w in weeks_raw:
        n = w["n"]
        # у «# Тревога Вторая неделя» заголовок недели — следующий «## …», не день
        pre, days_raw, dcur = [], [], None
        for ln in w["lines"]:
            md = RE_DAY.match(ln)
            if md:
                dcur = {"d": int(md.group(1)), "title": md.group(2).strip(), "lines": []}
                days_raw.append(dcur)
            elif dcur is None:
                if ln.startswith("## ") and not w["title"]:
                    w["title"] = ln[3:].strip()
                else:
                    pre.append(ln)
            else:
                dcur["lines"].append(ln)
        intro = "\n\n".join(p for p in _paras(pre) if p != "Фокус недели")
        week = {"n": n, "title": w["title"], "intro": intro, "days": []}
        text_parts: dict[int, list] = {}
        for dr in days_raw:
            secs = _sections(dr["lines"], "###")
            lead = _paras(secs[0][1])
            focus = ""
            rest_lead = []
            for p in lead:
                if p.startswith("Фокус дня.") and not focus:
                    focus = p[len("Фокус дня."):].strip()
                else:
                    rest_lead.append(p)
            day = {"d": dr["d"], "title": dr["title"], "focus": focus}
            blocks = []
            if rest_lead:
                blocks.append({"kind": "day_intro", "title": "", "text": "\n\n".join(rest_lead),
                               "at": "before_task"})
            for h, body in secs[1:]:
                hl = h.lower()
                if hl.startswith("текстовая практика") or hl.startswith("продолжение текстовой"):
                    k = (dr["d"] + 1) // 2
                    text_parts.setdefault(k, []).append("\n\n".join(_paras(body)))
                elif hl.startswith("задание дня"):
                    ps = _paras(body)
                    steps, st = [], None
                    for p in ps:
                        ms = RE_STEP.match(p)
                        if ms:
                            st = {"title": ms.group(2).strip(), "text": ""}; steps.append(st)
                        elif st is not None:
                            st["text"] = (st["text"] + "\n\n" + p).strip()
                    if dr["d"] == 7 or not steps:
                        blocks.append({"kind": "after_audio" if dr["d"] == 7 else "task_note",
                                       "title": "Задание дня", "text": "\n\n".join(ps),
                                       "at": "after_audio" if dr["d"] == 7 else "after_task"})
                    else:
                        day["task"] = {"steps": steps}
                elif hl.startswith("вечерняя саморефлексия"):
                    day["reflection"] = [RE_NUM.match(p).group(1) for p in _paras(body) if RE_NUM.match(p)]
                elif hl.startswith("аудиопрактика"):
                    ps = _paras(body)
                    title = ps[0].split(":", 1)[-1].strip(" «»\"") if ps and ps[0].startswith("Аудиопрактика") else h
                    audio.append({"code": f"AUDIO_{code}_W{n}", "week": n, "days": "7",
                                  "title": title, "script": "\n\n".join(ps[1:])})
                elif hl.startswith("пять итоговых вопросов"):
                    i2, scale, qs = _scale_and_questions(body)
                    week["week_questions"] = {"title": h, "intro": i2, "scale": scale, "questions": qs}
                elif hl.startswith("итоговый тест"):
                    pass   # = входной тест (стандарт: финальный совпадает с входным)
                elif hl.startswith("завершение программы"):
                    outro = {"kind": "outro", "title": h, "text": "\n\n".join(_paras(body)),
                             "at": "after_finish"}
                else:
                    blocks.append({"kind": "extra", "title": h, "text": "\n\n".join(_paras(body)),
                                   "at": "after_task"})
            if blocks:
                day["blocks"] = blocks
            week["days"].append(day)
        for k, parts in sorted(text_parts.items()):
            lo, hi = 2 * k - 1, 2 * k
            t = {"code": f"TEXT_{code}_W{n}_T{k}", "week": n, "days": f"{lo}-{hi}",
                 "title": f"Текстовая практика {k}"}
            if len(parts) == 1:
                t["text"] = parts[0]
            else:
                t["parts"] = parts
            texts.append(t)
        weeks.append(week)

    data = {
        "schema": 2,
        "module": {"code": code, "name": name, "content_version": "2.0.0-qa"},
        "source": {"release": path.parent.name, "file": str(path),
                   "sha256": hashlib.sha256(raw.encode()).hexdigest()},
        "passport": {"intro": passport},
        "scales": {},
        "program_test": test,
        "blocks": [outro] if outro else [],
        "weeks": weeks, "text_map": texts, "audio_map": audio,
    }
    return data


if __name__ == "__main__":
    import yaml
    d = read(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "QA")
    print(yaml.safe_dump(d, allow_unicode=True, sort_keys=False)[:3000])
