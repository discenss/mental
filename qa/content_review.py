"""Ревью контента программ глазами пользователя (#56).

    python qa/content_review.py --dump                       # Markdown «как в приложении», без LLM
    python qa/content_review.py --llm --persona student      # + ревью агентом (нужен ключ)

--dump собирает каждую программу в линейный текст по дням — ровно в том порядке и с теми
подписями, как его покажет приложение (часть практики на день, шаги задания, вопросы).
Источник: RELEASE-файлы (materials/releases/<дата>/*.md, через qa/release_reader) и
действующие YAML v1 (content/modules/*.yaml). Этот текст можно отдать любой модели вместе
с промптом qa/prompts/content_reviewer.md.

--llm прогоняет промпт по неделям и пишет таблицу замечаний. Модель и ключ:
QA_REVIEW_PROVIDER (anthropic|openai), QA_REVIEW_MODEL, ANTHROPIC_API_KEY / OPENAI_API_KEY.
"""
from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "qa"))
import release_reader  # noqa: E402

RELEASES = ROOT / "materials/releases"


def _quote(text: str) -> str:
    return "\n".join(("> " + ln) if ln.strip() else ">" for ln in (text or "").splitlines())


def render_v2(d: dict) -> list[tuple[str, str]]:
    """[(заголовок недели, markdown недели)] для программы схемы v2."""
    texts = {}
    for t in d["text_map"]:
        lo, hi = (int(x) for x in str(t["days"]).split("-")) if "-" in str(t["days"]) else (int(t["days"]),) * 2
        parts = t.get("parts") or [t.get("text", "")]
        for k, day in enumerate(range(lo, hi + 1)):
            texts[(t["week"], day)] = (t["title"], k, len(parts), parts[k] if len(parts) > 1 else parts[0],
                                       len(parts) == 1 and k > 0)
    audio = {a["week"]: a for a in d["audio_map"]}
    out = []
    head = [f"# {d['module']['name']}", "", "## До старта: " + (d["program_test"].get("title") or "Тест"), "",
            d["program_test"].get("intro") or "", "", "Шкала: " + " · ".join(d["program_test"].get("scale") or []), ""]
    head += [f"{i}. {q['text']}" for i, q in enumerate(d["program_test"].get("questions") or [], 1)]
    out.append(("Тест программы", "\n".join(head)))
    for w in d["weeks"]:
        md = [f"# Неделя {w['n']}. {w['title']}", "", w.get("intro") or "", ""]
        for day in w["days"]:
            md += [f"## День {day['d']}. {day['title']}", "", f"**Фокус дня.** {day.get('focus', '')}", ""]
            for b in day.get("blocks") or []:
                if b["at"] == "before_task":
                    md += [f"**{b.get('title') or 'Вступление'}**", "", b["text"], ""]
            if (w["n"], day["d"]) in texts:
                title, k, n, part, cont = texts[(w["n"], day["d"])]
                label = "Продолжаем вчерашнюю практику" if cont else (f"Часть {k + 1} из {n}" if n > 1 else "")
                md += [f"**Текстовая практика — {title}** _{label}_", "", _quote(part), ""]
            if day["d"] == 7 and w["n"] in audio:
                md += [f"**Аудиопрактика: {audio[w['n']]['title']}** (сценарий для записи, пользователь слушает аудио)", ""]
            for i, s in enumerate((day.get("task") or {}).get("steps") or [], 1):
                md += [f"**Задание, шаг {i}. {s.get('title', '')}**", "", s.get("text", ""), ""]
            for b in day.get("blocks") or []:
                if b["at"] != "before_task":
                    md += [f"**{b.get('title') or b['kind']}** _(блок {b['at']})_", "", b["text"], ""]
            md += ["**Вечерняя рефлексия:**", ""] + [f"- {q}" for q in day.get("reflection") or []] + [""]
        wq = w.get("week_questions")
        if wq:
            md += [f"## {wq.get('title', 'Вопросы недели')}", "", wq.get("intro") or "",
                   "Шкала: " + " · ".join(wq.get("scale") or []), ""] + [f"{i}. {q}" for i, q in enumerate(wq["questions"], 1)]
        out.append((f"Неделя {w['n']}", "\n".join(md)))
    return out


def render_v1(d: dict) -> list[tuple[str, str]]:
    out = []
    for w in d.get("weeks") or []:
        md = [f"# Неделя {w.get('n')}. {w.get('title', '')}", ""]
        for day in w.get("days") or []:
            md += [f"## День {day.get('d') or day.get('n')}. {day.get('title', '')}", "",
                   f"**Фокус дня.** {day.get('focus', '')}", ""]
            task = day.get("task") or {}
            if isinstance(task, dict):
                md += [f"**Задание.** {task.get('text', '')}", ""] + [f"- {s}" for s in task.get("subtasks") or []] + [""]
            md += ["**Рефлексия:**", ""] + [f"- {q}" for q in day.get("reflection") or []] + [""]
        out.append((f"Неделя {w.get('n')}", "\n".join(md)))
    return out


def collect() -> list[dict]:
    items = []
    latest = sorted(p for p in RELEASES.iterdir() if p.is_dir())[-1] if RELEASES.exists() else None
    if latest:
        for f in sorted(latest.glob("*.md")):
            code = f.stem.replace("VERGE_", "").split("_RELEASE")[0]
            d = release_reader.read(f, "QA")
            problems = []
            try:
                sys.path.insert(0, str(ROOT / "backend"))
                from app import content_v2
                problems = content_v2.check_module(d)
            except Exception as e:                  # noqa: BLE001 — без бэкенда просто пропускаем
                problems = [f"валидатор недоступен: {e}"]
            parsed = (len(d["weeks"]) == 6 and all(len(w["days"]) == 7 for w in d["weeks"])
                      and len(problems) <= 10)   # частичный разбор потерял бы текст
            if parsed:
                weeks = render_v2(d)
            else:
                # формат файла пока не разбирается (см. ревью PR #42) — отдаём RELEASE как есть,
                # по неделям, чтобы ревьюер всё равно получил весь текст
                raw = f.read_text(encoding="utf-8")
                chunks = [c for c in raw.split("\n# ") if c.strip()]
                weeks = [(f"Часть {i}", ("# " if i > 1 else "") + c) for i, c in enumerate(chunks, 1)]
                problems = ["структура файла не разобрана автоматически — текст отдан как есть"] + problems
            items.append({"code": code, "source": str(f.relative_to(ROOT)), "weeks": weeks,
                          "problems": problems})
    for f in sorted((ROOT / "content/modules").glob("*.yaml")):
        d = yaml.safe_load(f.read_text())
        if d.get("schema") == 2:
            continue
        items.append({"code": f"{d['module']['code']}_v1", "source": str(f.relative_to(ROOT)),
                      "weeks": render_v1(d), "problems": []})
    return items


def llm(system: str, user: str) -> str:
    provider = os.environ.get("QA_REVIEW_PROVIDER", "anthropic")
    if provider == "anthropic":
        import anthropic
        r = anthropic.Anthropic().messages.create(
            model=os.environ.get("QA_REVIEW_MODEL", "claude-sonnet-4-20250514"), max_tokens=4000,
            system=system, messages=[{"role": "user", "content": user}])
        return "".join(b.text for b in r.content if getattr(b, "type", "") == "text")
    import openai
    r = openai.OpenAI().chat.completions.create(
        model=os.environ.get("QA_REVIEW_MODEL", "gpt-5.1"),
        messages=[{"role": "system", "content": system}, {"role": "user", "content": user}])
    return r.choices[0].message.content or ""


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dump", action="store_true")
    ap.add_argument("--llm", action="store_true")
    ap.add_argument("--persona", default="student")
    ap.add_argument("--programs", nargs="*", help="коды (TREVOGA, GRANITSY, ANX_v1…)")
    ap.add_argument("--out", default="/tmp/verge-qa/content")
    a = ap.parse_args()
    if not (a.dump or a.llm):
        ap.error("нужен --dump и/или --llm")

    out = Path(a.out); out.mkdir(parents=True, exist_ok=True)
    personas = {p["key"]: p for p in yaml.safe_load((ROOT / "qa/personas.yaml").read_text())["personas"]}
    persona = personas[a.persona]
    system = (ROOT / "qa/prompts/content_reviewer.md").read_text().replace(
        "{persona}", f"{persona['name']}. {persona['about'].strip()}")
    index = ["# Контент программ — как видит пользователь\n",
             "| Программа | Источник | Недель | Проблем разбора/стандарта |", "|---|---|---|---|"]
    for it in collect():
        if a.programs and it["code"] not in a.programs:
            continue
        body = "\n\n".join(md for _, md in it["weeks"])
        if it["problems"]:
            body = ("> **Проблемы разбора / несоответствия стандарту** (валидатор v2):\n" +
                    "\n".join(f"> - {p}" for p in it["problems"][:40]) + "\n\n" + body)
        if a.dump:
            (out / f"{it['code']}.md").write_text(body, encoding="utf-8")
        index.append(f"| {it['code']} | `{it['source']}` | {len(it['weeks'])} | {len(it['problems'])} |")
        if a.llm:
            rep = [f"# Ревью: {it['code']} глазами «{persona['name']}»\n"]
            for title, md in it["weeks"]:
                rep += [f"\n## {title}\n", llm(system, md)]
                print(f"  {it['code']} · {title}")
            (out / f"{it['code']}.review.{a.persona}.md").write_text("\n".join(rep), encoding="utf-8")
    (out / "INDEX.md").write_text("\n".join(index) + "\n", encoding="utf-8")
    print("→", out / "INDEX.md")


if __name__ == "__main__":
    main()
