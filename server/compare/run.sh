#!/bin/sh
# Compares the report of one model with the report of two (see README.md).
# ANTHROPIC_API_KEY=... server/compare/run.sh [output folder]
# FAKE=1 server/compare/run.sh   tries the tools without Claude or a key.
# SWITCH=report_translate REPORT_LANG=both compares a second language written
# by the main model ("one") with one translated by the light model ("mix").
# ONLY="m1 m4" takes some of the meetings; REPORT_LANG=vi the report language.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
export OUT="${1:-$here/out}" MEETINGS="${MEETINGS:-$here/meetings}" PORT="${PORT:-8799}"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
cd "$here/.."
npx esbuild compare/gateway.ts --bundle --platform=node --format=esm --packages=external \
  --outfile=node_modules/.compare/gateway.mjs --log-level=warning
log="$OUT/gateway.log"
node node_modules/.compare/gateway.mjs >"$log" 2>&1 &
gateway=$!
trap 'kill $gateway 2>/dev/null || true' EXIT
i=0
until grep -q '^ready' "$log"; do
  i=$((i + 1))
  if ! kill -0 $gateway 2>/dev/null || [ $i -gt 60 ]; then cat "$log"; exit 1; fi
  sleep 0.5
done
cd "$here/../.."
# The key stays with the server: the app side never sees it.
env -u ANTHROPIC_API_KEY flutter test --dart-define=MEETNOTE_PLAY=true \
  --dart-define=MEETNOTE_API="http://127.0.0.1:$PORT" server/compare/reports_test.dart
python3 "$here/page.py" "$OUT" "$MEETINGS"
