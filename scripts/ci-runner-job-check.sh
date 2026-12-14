#!/bin/bash
# Installed on the Mac, outside the checkout. Workflow YAML is contributor-controlled; this copy isn't.
# Default GITHUB_* variables come from the runner and cannot be replaced by workflow env entries.
set -euo pipefail
deny() { echo "Private runner: only an explicit dispatch by the repository owner is allowed." >&2; exit 1; }
owner=${GITHUB_REPOSITORY_OWNER:-}
[[ -n "$owner" && "${GITHUB_ACTOR:-}" == "$owner" && "${GITHUB_TRIGGERING_ACTOR:-}" == "$owner" ]] || deny
[[ "${GITHUB_EVENT_NAME:-}" == workflow_dispatch && "${GITHUB_REF:-}" == refs/heads/* ]] || deny
[[ -n "${GITHUB_ACTOR_ID:-}" && "$GITHUB_ACTOR_ID" == "${GITHUB_REPOSITORY_OWNER_ID:-}" ]] || deny
# Check the server-provided event too, failing closed for missing, malformed or unexpected input.
/usr/bin/python3 -I - "${GITHUB_EVENT_PATH:-}" "${GITHUB_REPOSITORY:-}" "$owner" <<'PY' || deny
import json, sys
try:
    with open(sys.argv[1]) as source:
        event = json.load(source)
    repo = event["repository"]
    assert repo["full_name"] == sys.argv[2]
    assert repo["owner"]["login"] == sys.argv[3] and repo["owner"]["type"] == "User"
    requested = event["inputs"]["private_runner"]
    assert requested is True or requested == "true"
except (OSError, ValueError, KeyError, TypeError, AssertionError):
    sys.exit(1)
PY
echo "Private runner: owner dispatch verified."
