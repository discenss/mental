# QA-инструменты Verge

Всё здесь работает **только локально**: своя SQLite, свой сервер на `127.0.0.1`,
синтетические пользователи. Боевой сервер и боевая база не трогаются.

| Что | Задача | Команда |
|---|---|---|
| Галерея экранов iOS для ревью дизайна | #54 | `PY=<venv>/bin/python qa/run_gallery.sh` |
| Прогон программы персонами, ответы ИИ | #55 | `cd backend && python ../qa/persona_run.py [--llm]` |
| Контент программ «как видит пользователь» и ревью агентом | #56 | `python qa/content_review.py --dump [--llm]` |

## Галерея экранов (#54)

Нужны macOS, Xcode, XcodeGen и Python-окружение бэкенда (`pip install -r backend/requirements.txt`).

```bash
PY=/path/to/venv/bin/python qa/run_gallery.sh                      # все сценарии, ~15 мин
VERGE_QA_ONLY=v2_w1d1_morning,v2_w1d7_morning qa/run_gallery.sh   # выборочно
```

Результат — `/tmp/verge-qa/gallery/index.html` и архив `/tmp/verge-qa/gallery.zip`
(скриншоты + `REVIEW_BRIEF.md`). Архив целиком отдаётся другой модели на ревью.

Как устроено:

1. `qa/qa_seed.py` — чистая база, контент v1 + программа «Тревога» v2 прямо из RELEASE-файла
   (`qa/release_reader.py`), по пользователю на сценарий в нужной точке программы
   (`mode=test`), токены → `scenarios.json`.
2. Debug-сборка принимает токен из launch-аргумента (`Sources/App/QABootstrap.swift`,
   только `#if DEBUG`): `-verge_qa_token <JWT> -verge_qa_onboarded YES -verge_qa_reset YES`.
3. UI-тест `ios/Verge/UITests/ScreensGalleryUITests.swift` (схема `VergeScreens`, в обычный
   прогон тестов не входит) открывает приложение под каждым сценарием, нажимает кнопки,
   прокручивает и снимает экраны.
4. `qa/build_gallery.py` собирает скриншоты из `.xcresult` в HTML.

Добавить сценарий: строка в `SCENARIOS` (`qa_seed.py`) + ветка в `run(_:_:)` UI-теста.

Вручную открыть приложение под QA-пользователем (без UI-теста):

```bash
xcrun simctl launch booted day.verge.app.dev -verge_qa_reset YES \
  -verge_qa_token "$(jq -r '.scenarios[2].token' /tmp/verge-qa/scenarios.json)" \
  -verge_qa_onboarded YES -ridge_base_url_override http://127.0.0.1:8765
```

## Прогон персонами (#55)

Персоны — `qa/personas.yaml` (все вымышленные). Без `--llm` персоны отвечают заготовками,
ИИ продукта выключен — так проверяется сам прогон и отчёт. С `--llm`:

```bash
export LLM_PROVIDER=anthropic ANTHROPIC_API_KEY=…            # ИИ продукта — как на сервере
export ANALYTICS_ANTHROPIC_MODEL=…  EVERYDAY_ANTHROPIC_MODEL=…  # какую модель проверяем
export QA_PERSONA_PROVIDER=anthropic QA_PERSONA_MODEL=…      # кто играет персону
cd backend && python ../qa/persona_run.py --llm --weeks 2 --program QAANX
```

Отчёт: `/tmp/verge-qa/personas/<персона>.md` + `SUMMARY.md` (запрещённые слова в ответах ИИ,
упоминает ли ИИ помощь в ответ на тревожные сигналы у персоны `risk`).

## Ревью контента (#56)

```bash
python qa/content_review.py --dump                     # /tmp/verge-qa/content/*.md + INDEX.md
python qa/content_review.py --llm --persona risk --programs TREVOGA
```

`--dump` собирает программу по дням так, как её покажет приложение. RELEASE-файлы,
которые пока не разбираются автоматически (разный формат заголовков, см. ревью PR #42),
отдаются как есть. Промпт ревьюера — `qa/prompts/content_reviewer.md`.
