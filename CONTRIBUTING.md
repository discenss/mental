# Процесс разработки

(Авторам текстов и контента — см. [materials/CONTRIBUTING.md](materials/CONTRIBUTING.md).)

(ИИ-агентам — Claude, Codex и другим — см. [AGENTS.md](AGENTS.md): те же правила, сформулированные как обязательные. Главное — никаких изменений без задачи.)
## Ветки релиза

Текущая ветка разработки и сборки Verge Beta 1 — `release/beta-1`. GitHub предлагает её как базу для новых PR. В неё идут изменения приложения, бэкенда, бота и материалов для беты. `main` используется для проверенных релизов и срочных исправлений на проде.

Для следующей беты создайте новую ветку `release/beta-N` от актуального `main`, перенесите на неё базу новых PR в GitHub и обновите список веток сборки в `.github/workflows/ios-beta.yml`. Ветка активной беты должна быть защищена теми же правилами ревью и CI, что и `main`.

## Поток работы

1. **Задача** — каждая работа начинается с issue на борде [GitHub Project «Verge»](https://github.com/users/discenss/projects). Колонки: Backlog → Todo → In progress → In review → Done. Метки: область (`backend`, `bot`, `ios`, `content`, `infra`, `docs`) и приоритет (`P0`–`P3`; `P0` = блокер беты).
2. **Ветка** от свежей `release/beta-1`: `feat/<кратко>`, `fix/<кратко>`, `chore/<кратко>`.
3. **Коммиты и заголовок PR** — `type(scope): описание` (как в истории: `feat(backend): ...`, `fix(ios): ...`). Допустимые type: feat, fix, chore, docs, refactor, test, ci, perf.
4. **Pull request** в `release/beta-1` с заполненным шаблоном; в описании `Closes #N`.
5. **CI** должен быть зелёным: backend (pytest, миграции, `verify_engines`), bot, docker-сборка, поиск секретов, формат заголовка. Отдельный workflow `iOS Beta` проверяет, что PR в бету собирается.
6. **Ревью** — обязателен approve владельца (`@discenss`, см. CODEOWNERS). Новый коммит в PR сбрасывает approve; все обсуждения должны быть resolved.
7. **Merge** — только squash, ветка удаляется автоматически. `main` и активная релизная ветка принимают изменения через PR.

## Правила

- Секреты, `.env`, `.p8`, дампы БД с пользовательскими данными — никогда в git (secret scanning и gitleaks в CI это ловят).
- Менялись модели — добавьте миграцию Alembic.
- Менялось поведение или деплой — обновите `docs/RUNBOOK.md`.
- Для срочного исправления на проде создайте ветку от `main` и откройте PR в `main` с приоритетом `P0`. После мержа перенесите исправление отдельным PR в активную бету.

## Бета-тестирование

После каждого обновления `release/beta-1` workflow [iOS Beta](https://github.com/discenss/mental/actions/workflows/ios-beta.yml) собирает и сохраняет неподписанный `.xcarchive`. Для TestFlight соберите подписанный архив из проверенного коммита этой же ветки по [инструкции iOS](ios/Verge/README.md#testflight-beta-1).

Отзывы тестеров заводятся через шаблон «Отзыв бета-тестера» (метка `beta-feedback`), не содержат персональных данных и разбираются на борде с приоритетом.

## Локальная проверка перед PR

```bash
cd backend && python -m pytest tests -q && python -m scripts.verify_engines
```
