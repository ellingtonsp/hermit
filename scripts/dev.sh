#!/bin/zsh
# Builds Hermit Dev and puts it on the iPhone, beside the App Store or TestFlight copy.
#
#   scripts/dev.sh            build, install and open it (optimized, like a release)
#   scripts/dev.sh --debug    the same with a debug build, for breakpoints and launch settings
#   scripts/dev.sh stats      print the scrolling stats Hermit Dev has logged
#   scripts/dev.sh voice      print what dictation and local calls logged: levels, pauses, timings, errors
#   scripts/dev.sh logs       follow Hermit Dev's log output
#
# Hermit Dev has its own ID (com.ellington.hermit.dev), name and icon, so it keeps its own pairing and
# never replaces the real app. The phone has to be unlocked and on the same Wi-Fi, or plugged in.
set -e
cd "$(dirname "$0")/.."
[[ -f local.env ]] && source local.env
device=${HERMIT_DEVICE:?Set HERMIT_DEVICE in local.env to your iPhone identifier (xcrun devicectl list devices).}
id=com.ellington.hermit.dev

case "${1:-}" in
stats)
    out=$(mktemp -d)
    xcrun devicectl device copy from --device "$device" --domain-type appDataContainer --domain-identifier "$id" \
        --source Documents/scroll-stats.log --destination "$out/scroll-stats.log" >/dev/null 2>&1 ||
        { print "No stats yet. Open a chat in Hermit Dev, scroll, then go back to the inbox."; exit 1; }
    tail -${2:-20} "$out/scroll-stats.log"
    exit 0 ;;
voice)
    out=$(mktemp -d)
    xcrun devicectl device copy from --device "$device" --domain-type appDataContainer --domain-identifier "$id" \
        --source Documents/voice.log --destination "$out/voice.log" >/dev/null 2>&1 ||
        { print "Nothing yet. Dictate or call in Hermit Dev first."; exit 1; }
    tail -${2:-80} "$out/voice.log"
    exit 0 ;;
logs)
    exec xcrun devicectl device process launch --device "$device" --terminate-existing --console "$id" ;;
esac

configuration=Release
[[ "${1:-}" == --debug ]] && configuration=Debug
start=$SECONDS
scripts/fetch-webrtc.sh >/dev/null
# Its watch app goes along inside it, when this Mac can build that.
project=$(scripts/watch-project.sh)
xcodebuild -project $project -scheme Hermit -configuration $configuration -destination "id=$device" \
    -derivedDataPath build/dev -allowProvisioningUpdates \
    HERMIT_ID=$id HERMIT_NAME="Hermit Dev" HERMIT_ICON=AppIconDev build 2>&1 |
    grep -E ' error:|warning: .*[Pp]rovision|\*\* BUILD' | sort -u | cut -c1-220
[[ ${pipestatus[1]} == 0 ]] || exit 1
app=build/dev/Build/Products/$configuration-iphoneos/Hermit.app
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' $app/Info.plist)" == $id ]] ||
    { print "Built the wrong app ID, so not installing."; exit 1; }
xcrun devicectl device install app --device "$device" $app 2>&1 | grep -iE 'error|installed|bundleID' | cut -c1-160
[[ ${pipestatus[1]} == 0 ]] || { print "Built, but the phone couldn't be reached, so not installed. Wake it on the same Wi-Fi and run this again."; exit 1; }
xcrun devicectl device process launch --device "$device" --terminate-existing $id >/dev/null 2>&1 ||
    print "Installed. Unlock the phone to open Hermit Dev."
print "Hermit Dev build $(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' $app/Info.plist) ($(git rev-parse --short HEAD)$(git diff --quiet || print -n ' + local changes')) on the phone in $((SECONDS - start))s."
