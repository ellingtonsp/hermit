#!/bin/bash
# Builds the app and runs its unit tests on the newest available iPhone simulator.
# --optimized builds it the way a release is, since the optimizer can break what a debug build gets right.
set -euo pipefail
cd "$(dirname "$0")/.."
build=()
# DEBUG stays on, because the tests use the demo and the other debug helpers.
if [ "${1:-}" = "--optimized" ]; then
    build=(-configuration Release ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES "SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG")
fi
scripts/fetch-webrtc.sh
# Without Xcode's watchOS platform, as on some CI machines, the tests still run, on a copy with no watch app.
project=$(scripts/watch-project.sh)
echo "Using $(xcodebuild -version | tr '\n' ' ')"
# A private simulator, so this can't collide with other projects' jobs on the same Mac.
read -r type runtime < <(xcrun simctl list devices available -j | python3 -c '
import json, sys
runtimes = json.load(sys.stdin)["devices"]
ios = sorted((r for r in runtimes if "iOS" in r), key=lambda r: [int(n) for n in r.rsplit("iOS-", 1)[1].split("-")])
print(*next((d["deviceTypeIdentifier"], r) for r in reversed(ios) for d in runtimes[r] if d["name"].startswith("iPhone")))')
device=$(xcrun simctl create "hermit-tests-$$" "$type" "$runtime")
echo "Booting test simulator ($runtime)"
trap 'xcrun simctl shutdown "$device" 2>/dev/null; xcrun simctl delete "$device"' EXIT
# A fresh simulator sometimes refuses to launch the app until it has finished booting.
xcrun simctl bootstatus "$device" -b >/dev/null
mkdir -p build/tests
set +e
# Keep full diagnostics and stream progress live instead of hiding results until Xcode exits.
xcodebuild test -project "$project" -scheme Hermit -destination "id=$device" -derivedDataPath build/tests \
    -onlyUsePackageVersionsFromResolvedFile \
    ${build[@]+"${build[@]}"} CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= 2>&1 |
    tee build/tests/xcodebuild.log |
    awk '/error:|failed|passed|Executed|recorded an issue|Test Suite|Test session results|\*\* (TEST|BUILD)/ { print; fflush() }' |
    tee build/tests/summary.log
status=${PIPESTATUS[0]}
set -e
# The tail can leave out which tests failed, so they're listed again here.
if [ "$status" -ne 0 ]; then
    echo "Failures:"
    grep -E 'error:|✘|recorded an issue|XCTAssert|Test Case .* failed' build/tests/summary.log | grep -v ' passed' | head -40 || true
fi
exit "$status"
