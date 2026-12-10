#!/bin/bash
# Fails if a tracked file looks like a credential. Scans what git would publish, not ignored files.
set -u
cd "$(dirname "$0")/.."
failed=0
if git ls-files | grep -E '(^|/)\.env$|\.p8$|\.key$|\.pem$'; then
    echo "Credential files are tracked." >&2
    failed=1
fi
pattern='-----BEGIN [A-Z ]*PRIVATE KEY-----|\bsk-[A-Za-z0-9_-]{20,}|\bgh[pousr]_[A-Za-z0-9]{30,}|\bops_[A-Za-z0-9]{30,}|API_SERVER_KEY=[A-Za-z0-9_-]{16,}|OP_SERVICE_ACCOUNT_TOKEN=[A-Za-z0-9_-]{16,}'
if git ls-files -z | grep -zv '^scripts/check-secrets.sh$' | xargs -0 grep -lIE -- "$pattern" 2>/dev/null; then
    echo "These tracked files look like they hold a secret." >&2
    failed=1
fi
[ "$failed" = 0 ] && echo "No secrets found."
exit "$failed"
