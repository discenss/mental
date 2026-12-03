"""Собрать HTML-галерею из скриншотов UI-теста (#54).

Вход: папка `xcresulttool export attachments` (manifest.json + PNG) и scenarios.json.
Выход: gallery/index.html, gallery/img/*.png, gallery/REVIEW_BRIEF.md и gallery.zip рядом —
архив можно целиком отдать другой модели на ревью.
"""
from __future__ import annotations

import argparse
import html
import json
import re
import shutil
from pathlib import Path

NAME = re.compile(r"^(?P<key>[a-z0-9_]+?)__(?P<n>\d{2})_(?P<what>.+?)(?:_\d+_[0-9A-Fa-f-]{36})?\.png$")


def collect(shots: Path) -> list[tuple[str, int, str, Path]]:
    out = []
    manifest = shots / "manifest.json"
    items = []
    if manifest.exists():
        for test in json.loads(manifest.read_text()):
            for a in test.get("attachments", []):
                items.append((a.get("suggestedHumanReadableName") or a["exportedFileName"],
                              shots / a["exportedFileName"]))
    else:
        items = [(p.name, p) for p in shots.glob("*.png")]
    for name, path in items:
        m = NAME.match(name)
        if m and path.exists():
            out.append((m["key"], int(m["n"]), m["what"], path))
    return sorted(out, key=lambda x: (x[0], x[1]))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--shots", required=True, nargs="+",
                    help="папки экспорта; сценарий из более поздней папки заменяет ранний")
    ap.add_argument("--scenarios", required=True)
    ap.add_argument("--brief", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()

    out = Path(a.out)
    if (out / "img").exists():
        shutil.rmtree(out / "img")
    (out / "img").mkdir(parents=True, exist_ok=True)
    meta = {s["key"]: s for s in json.loads(Path(a.scenarios).read_text())["scenarios"]}
    meta.setdefault("welcome", {"title": "Первый запуск: welcome без сессии", "state": "—"})
    order = ["welcome"] + [k for k in meta if k != "welcome"]

    shots: list = []
    for d in a.shots:
        more = collect(Path(d))
        keys = {k for k, *_ in more}
        shots = [x for x in shots if x[0] not in keys] + more
    shots.sort(key=lambda x: (x[0], x[1]))
    by_key: dict[str, list] = {}
    for key, n, what, path in shots:
        fname = f"{key}__{n:02d}_{what}.png"
        shutil.copy(path, out / "img" / fname)
        by_key.setdefault(key, []).append((n, what, fname))

    sections, toc = [], []
    for key in order:
        if key not in by_key:
            continue
        m = meta.get(key, {"title": key, "state": ""})
        toc.append(f'<li><a href="#{key}">{html.escape(m["title"])}</a> '
                   f'<span class="n">{len(by_key[key])}</span></li>')
        figs = "".join(
            f'<figure><img loading="lazy" src="img/{f}" alt="{html.escape(what)}">'
            f'<figcaption>{n:02d} · {html.escape(what)}<br><code>{f}</code></figcaption></figure>'
            for n, what, f in by_key[key])
        sections.append(f'<section id="{key}"><h2>{html.escape(m["title"])}</h2>'
                        f'<p class="meta">сценарий <code>{key}</code> · состояние: {html.escape(m.get("state", ""))}</p>'
                        f'<div class="row">{figs}</div></section>')

    page = f"""<!DOCTYPE html><html lang="ru"><head><meta charset="utf-8">
<title>Verge — экраны для ревью</title><meta name="viewport" content="width=device-width,initial-scale=1">
<style>
body{{font:15px/1.45 -apple-system,system-ui,sans-serif;background:#f4efe6;color:#2b2622;margin:0;padding:24px 32px}}
h1{{font-size:24px;margin:0 0 4px}} h2{{font-size:18px;margin:32px 0 2px}}
.meta{{color:#7a716a;margin:0 0 10px}} code{{font-size:12px;color:#8a5a44}}
.row{{display:flex;gap:16px;overflow-x:auto;padding-bottom:12px}}
figure{{margin:0;flex:0 0 260px}} img{{width:260px;border-radius:22px;box-shadow:0 2px 10px #0002;background:#fff}}
figcaption{{font-size:12px;color:#5d5550;margin-top:6px}} .n{{color:#a39a93;font-size:12px}}
ul{{columns:2;padding-left:18px}}
</style></head><body>
<h1>Verge — экраны iOS для ревью дизайна</h1>
<p class="meta">Debug-сборка на локальном API, данные синтетические. Бриф для ревьюера — REVIEW_BRIEF.md в архиве.
Всего снимков: {len(shots)}.</p>
<ul>{''.join(toc)}</ul>
{''.join(sections)}
</body></html>"""
    (out / "index.html").write_text(page, encoding="utf-8")
    shutil.copy(a.brief, out / "REVIEW_BRIEF.md")
    shutil.make_archive(str(out), "zip", out)
    print(f"{len(shots)} снимков, {len(by_key)} сценариев → {out}/index.html, {out}.zip")


if __name__ == "__main__":
    main()
