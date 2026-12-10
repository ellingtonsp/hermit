#!/bin/bash
# Run before opening a PR. --quick skips the iOS build and is what the pre-push hook uses.
set -euo pipefail
cd "$(dirname "$0")/.."
python=${HERMES_PYTHON:-$HOME/.hermes/hermes-agent/venv/bin/python3}
[ -x "$python" ] || python=python3

echo "== Secrets"
scripts/check-secrets.sh
echo "== Plugin"
python3 -I plugin/hermes-cards/test_cards.py 2>&1 | tail -3
echo "== Plugin install scan"
scripts/check-plugin-scan.sh
echo "== Bridge"
PYTHONDONTWRITEBYTECODE=1 "$python" bridge/test_bridge.py 2>&1 | tail -3
if [ "${1:-}" != "--quick" ]; then
    echo "== iOS"
    scripts/run-ios-tests.sh
fi
echo "Preflight passed."
