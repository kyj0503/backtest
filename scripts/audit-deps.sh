#!/usr/bin/env sh
# Go 모듈의 취약한 함수 호출을 Docker에서 검사한다.
set -eu

case "${1:-go}" in
  be|go|all) ;;
  *) echo "Usage: $0 [go|be|all]" >&2; exit 2 ;;
esac

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
docker build --target audit --output=type=cacheonly "$REPO_ROOT/backtest_be_go"
