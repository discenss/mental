#!/usr/bin/env bash
# Галерея экранов iOS для ревью дизайна (#54). Только macOS + Xcode.
#
#   PY=/path/to/venv/bin/python qa/run_gallery.sh            # все сценарии
#   VERGE_QA_ONLY=v2_w1d1_morning,v2_w1d7_morning qa/run_gallery.sh
#
# Что делает: свежая SQLite → alembic → контент → QA-пользователи (qa/qa_seed.py) →
# локальный API на :8765 → UI-тест VergeScreens на симуляторе → скриншоты из xcresult →
# HTML-галерея в $OUT/gallery/index.html. С боевым сервером не работает и его не трогает.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/verge-qa}"
PY="${PY:-python3}"
PORT="${PORT:-8765}"
SIM="${SIM:-iPhone 17}"
export DATABASE_URL="sqlite:///$OUT/qa.db"
export JWT_SECRET="${JWT_SECRET:-qa-local-secret-0123456789abcdef-xyz}"
export LLM_PROVIDER="${LLM_PROVIDER:-none}"

mkdir -p "$OUT"
rm -rf "$OUT/qa.db" "$OUT/ui.xcresult" "$OUT/shots" "$OUT/gallery"

echo "▸ база и контент"
( cd "$ROOT/backend" && "$PY" -m alembic upgrade head >/dev/null && "$PY" -m scripts.load_content >/dev/null \
  && "$PY" "$ROOT/qa/qa_seed.py" --out "$OUT/scenarios.json" )

echo "▸ API на 127.0.0.1:$PORT"
if curl -sf "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
  echo "✗ порт $PORT уже занят (остался сервер от прошлого прогона?) — остановите его или задайте PORT"; exit 1
fi
# exec — чтобы $! был PID самого uvicorn, а не subshell: иначе trap не гасит сервер
( cd "$ROOT/backend" && exec "$PY" -m uvicorn app.main:app --host 127.0.0.1 --port "$PORT" >"$OUT/api.log" 2>&1 ) &
API_PID=$!
trap 'kill $API_PID 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do curl -sf "http://127.0.0.1:$PORT/health" >/dev/null && break; sleep 0.5; done

echo "▸ симулятор $SIM"
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 || true

echo "▸ UI-тест (снимки экранов)"
cd "$ROOT/ios/Verge"
xcodegen generate >/dev/null
TEST_RUNNER_VERGE_QA_SCENARIOS="$OUT/scenarios.json" \
TEST_RUNNER_VERGE_QA_BASE_URL="http://127.0.0.1:$PORT" \
TEST_RUNNER_VERGE_QA_ONLY="${VERGE_QA_ONLY:-}" \
xcodebuild test -project Verge.xcodeproj -scheme VergeScreens \
  -destination "platform=iOS Simulator,name=$SIM" -resultBundlePath "$OUT/ui.xcresult" \
  -quiet 2>&1 | tail -20 || echo "⚠︎ xcodebuild завершился с ошибкой — смотрим, что успело сняться"

echo "▸ экспорт скриншотов"
mkdir -p "$OUT/shots"
xcrun xcresulttool export attachments --path "$OUT/ui.xcresult" --output-path "$OUT/shots" >/dev/null
"$PY" "$ROOT/qa/build_gallery.py" --shots "$OUT/shots" --scenarios "$OUT/scenarios.json" \
  --brief "$ROOT/qa/REVIEW_BRIEF.md" --out "$OUT/gallery"
# облегчённая копия для отправки модели/в чат: JPEG, высота до 1400 px (~в 4 раза меньше)
LITE="$OUT/gallery-lite"; rm -rf "$LITE" "$OUT/gallery-lite.zip"; cp -R "$OUT/gallery" "$LITE"
for f in "$LITE"/img/*.png; do
  sips -s format jpeg -s formatOptions 80 -Z 1400 "$f" --out "${f%.png}.jpg" >/dev/null && rm "$f"
done
sed -i '' 's/\.png"/.jpg"/g; s/\.png</.jpg</g' "$LITE/index.html"
( cd "$OUT" && zip -qr gallery-lite.zip gallery-lite )
echo "✓ $OUT/gallery/index.html  (+ $OUT/gallery-lite.zip для отправки)"
