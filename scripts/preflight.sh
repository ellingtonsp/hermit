#!/bin/bash
# Run before opening a PR. --quick skips the iOS build and is what the pre-push hook uses.
set -euo pipefail
cd "$(dirname "$0")/.."
python=${HERMES_PYTHON:-$HOME/.hermes/hermes-agent/venv/bin/python3}
[ -x "$python" ] || python=python3

# Shows the last lines of a test run, and on a failure every failing test's name and traceback too, since the
# last lines alone don't say which test failed.
tests() {
    local out status
    out=$(mktemp)
    set +e
    "$@" > "$out" 2>&1
    status=$?
    set -e
    tail -3 "$out"
    if [ "$status" -ne 0 ]; then
        awk '/^(ERROR|FAIL): /{show=1} /^Ran [0-9]+ test/{show=0} show' "$out" | head -150
    fi
    rm -f "$out"
    return "$status"
}

echo "== Secrets"
scripts/check-secrets.sh
echo "== Runner access policy"
tests python3 -I scripts/test-ci-runner-job-check.py
echo "== Plugin"
tests python3 -I plugin/hermes-cards/test_cards.py
echo "== Plugin install scan"
scripts/check-plugin-scan.sh
echo "== The plugin the app asks for"
needed=$(sed -n 's/.*neededPlugin = "\([0-9.]*\)".*/\1/p' Hermit/Core/HomeNotices.swift)
ours=$(sed -n 's/^version: *"\{0,1\}\([0-9.]*\).*/\1/p' plugin/hermes-cards/plugin.yaml)
[ -n "$needed" ] && [ "$(printf '%s\n%s\n' "$needed" "$ours" | sort -V | tail -1)" = "$ours" ] ||
    { echo "The app asks for plugin ${needed:-unknown}, newer than the $ours here."; exit 1; }
echo "== Relay"
if command -v node >/dev/null; then (cd relay && tests node --test); else echo "No Node here, so the relay's tests were skipped."; fi
echo "== Reading crashes"
tests python3 -I scripts/read-crash.py --test
echo "== Durable decisions"
PYTHONDONTWRITEBYTECODE=1 tests "$python" bridge/test_decisions.py
echo "== Bridge"
PYTHONDONTWRITEBYTECODE=1 tests "$python" bridge/test_bridge.py
if [ "${1:-}" != "--quick" ]; then
    echo "== iOS"
    scripts/run-ios-tests.sh
fi
echo "Preflight passed."
