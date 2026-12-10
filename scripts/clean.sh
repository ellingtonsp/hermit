#!/bin/zsh
# Clears what Hermit's builds and simulator checks leave behind. Safe to run at any time.
#
#   scripts/clean.sh          stale build folders, Hermit's leftover simulators, orphaned simulator helpers
#   scripts/clean.sh --all    also the caches the next build would reuse (the next build is then slow)
#
# It only touches this repo's build folder, simulators named hermit-*, and idb helpers whose simulator is
# gone or shut down. Other projects' simulators are left alone.
set -e
cd "$(dirname "$0")/.."
before=$(du -sk build 2>/dev/null | cut -f1)

# Simulators made for one check and never deleted.
xcrun simctl list devices -j | python3 -c '
import json, sys
for devices in json.load(sys.stdin)["devices"].values():
    for device in devices:
        if device["name"].startswith("hermit-"):
            print(device["udid"])' | while read -r udid; do
    xcrun simctl shutdown "$udid" 2>/dev/null || true
    xcrun simctl delete "$udid" && print "Deleted simulator $udid."
done

# idb leaves a helper running for every simulator it has touched.
booted=$(xcrun simctl list devices | grep '(Booted)' || true)
ps -axo pid=,command= | grep '[i]db_companion --udid' | while read -r pid rest; do
    udid=${${rest##*--udid }%% *}
    [[ "$booted" == *$udid* ]] || { kill "$pid" 2>/dev/null && print "Stopped an idle simulator helper ($pid)."; }
done

# Kept: dev (Hermit Dev), tests (the test build) and release (the last archive). Everything else is from
# older ways of building and is rebuilt on demand.
keep=(dev tests release)
[[ "${1:-}" == --all ]] && keep=(release)
for folder in build/*(N); do
    [[ ${keep[(Ie)${folder:t}]} -gt 0 ]] || rm -rf "$folder"
done
rm -rf build/release/out build/release/*.log(N)

after=$(du -sk build 2>/dev/null | cut -f1)
print "Freed $(( (${before:-0} - ${after:-0}) / 1024 )) MB in build/."
