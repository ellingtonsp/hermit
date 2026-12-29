#!/bin/bash
# Keeps a release's symbol files, which turn a crash report's numbers into lines of code. The archive they come in is
# replaced by the next release. The release scripts call this: scripts/keep-symbols.sh <archive> <build>-<ios|mac>
set -euo pipefail
folder="${HERMIT_SYMBOLS:-$HOME/Library/Application Support/Hermit Symbols}/$2"
[ -d "$1/dSYMs/Hermit.app.dSYM" ] || { echo "No symbols in $1" >&2; exit 1; }
mkdir -p "$folder"
cp -R "$1/dSYMs/." "$folder/"
echo "Kept the symbols for $2."
