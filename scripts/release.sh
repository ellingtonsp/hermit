#!/bin/zsh
# One release: iPhone and iPad to TestFlight, then the Mac app, from the same main and build number.
#
#   scripts/release.sh ["What changed"]
set -e
cd "$(dirname "$0")/.."
scripts/release-ios.sh
scripts/release-mac.sh "${1:-}"
