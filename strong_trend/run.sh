#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TDX_PY="${EASY_TDX_PYTHON:-$SCRIPT_DIR/../../easy_tdx/.venv/bin/python}"

if [[ ! -x "$TDX_PY" ]]; then
  echo "Error: easy_tdx python not found at $TDX_PY" >&2
  exit 1
fi

CMD="${1:-scan}"
shift || true

case "$CMD" in
  test)
    cd "$SCRIPT_DIR"
    exec "$TDX_PY" -m unittest -v test_strategy
    ;;
  research)
    exec "$TDX_PY" "$SCRIPT_DIR/research.py" "$@"
    ;;
  stress)
    exec "$TDX_PY" "$SCRIPT_DIR/stress.py" "$@"
    ;;
  verify)
    exec "$TDX_PY" "$SCRIPT_DIR/verify.py" "$@"
    ;;
  scan)
    exec "$TDX_PY" "$SCRIPT_DIR/scanner.py" "$@"
    ;;
  check)
    SYMBOLS="${1:-}"
    if [[ -z "$SYMBOLS" ]]; then
      echo "Usage: $0 check SZ002261,SH600410,SZ300308 [--min-mv 100]" >&2
      exit 1
    fi
    shift
    exec "$TDX_PY" "$SCRIPT_DIR/scanner.py" --symbols "$SYMBOLS" "$@"
    ;;
  backtest)
    exec "$TDX_PY" "$SCRIPT_DIR/backtest.py" "$@"
    ;;
  *)
    echo "Usage: $0 {scan|check <SYMBOLS>|backtest|test|verify|stress|research} [options]" >&2
    exit 1
    ;;
esac
