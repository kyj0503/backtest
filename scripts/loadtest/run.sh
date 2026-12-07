#!/usr/bin/env bash
# compose.loadtest.yaml의 Go API를 Docker에서 측정한다.
# 단계마다 docker stats로 CPU·메모리를 표본 추출한다. 결과: ${LOAD_RESULTS:-.comparison/load-results/<시각>}
set -euo pipefail
export MSYS_NO_PATHCONV=1

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && (pwd -W 2>/dev/null || pwd))"
INPUTS="${BENCH_INPUTS:-$ROOT/.comparison/bench-3way/inputs}"
OUT="${LOAD_RESULTS:-$ROOT/.comparison/load-results/$(date +%Y%m%d-%H%M%S)}"
if [[ $# -gt 1 || "${1:-go}" != go ]]; then echo "Usage: $0 [go]" >&2; exit 2; fi
POST_LEVELS="${POST_LEVELS:-1 2 4 8 16 32 64}"
GET_LEVELS="${GET_LEVELS:-1 4 16}"
DURATION="${DURATION:-30s}"
NET=backtest-load_default
K6=grafana/k6:1.0.0
[ -f "$INPUTS/prices.json" ] || { echo "inputs not found: $INPUTS" >&2; exit 2; }
mkdir -p "$OUT"

compose() { docker compose -f "$ROOT/compose.loadtest.yaml" "$@"; }
k6() { # mode vus duration out
  docker run --rm --network "$NET" -v "$ROOT/scripts/loadtest:/scripts:ro" -v "$INPUTS:/inputs:ro" -v "$OUT:/reports" \
    "$K6" run -q --no-color -e BASE="http://load-go-api:8000" -e MODE="$1" -e VUS="$2" -e DURATION="$3" -e OUT="/reports/$4" \
    /scripts/load.js >/dev/null
}
sample() { # container file — 1초 남짓 간격으로 CPU%;메모리 사용량을 기록
  while :; do docker stats --no-stream --format '{{.CPUPerc}};{{.MemUsage}}' "$1" >> "$2" 2>/dev/null || true; done
}

c="backtest-load-go-api"
compose up -d --build --force-recreate load-go-api
docker run --rm --network "$NET" curlimages/curl:8.11.1 -sf --retry 120 --retry-delay 1 --retry-all-errors \
  -o /dev/null "http://load-go-api:8000/health/ready"
docker stats --no-stream --format '{{.MemUsage}}' "$c" > "$OUT/go-idle.mem"
k6 post 4 20s "go-warmup.json"
docker stats --no-stream --format '{{.MemUsage}}' "$c" > "$OUT/go-warm.mem"
for mode in post get; do
  levels=$POST_LEVELS; [ "$mode" = get ] && levels=$GET_LEVELS
  for v in $levels; do
    sample "$c" "$OUT/go-$mode-$v.stats" & sp=$!
    k6 "$mode" "$v" "$DURATION" "go-$mode-$v.json"
    kill "$sp" 2>/dev/null || true; wait "$sp" 2>/dev/null || true
    echo "go $mode vus=$v done"
    sleep 3
  done
done
docker run --rm --network none -v "$ROOT/scripts/loadtest:/scripts:ro" -v "$OUT:/reports" \
  python:3.13-slim python /scripts/summarize.py /reports | tee "$OUT/summary.md"
echo "results: $OUT"
