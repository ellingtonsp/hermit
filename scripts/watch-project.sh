#!/bin/bash
# Prints the project to build: Hermit.xcodeproj, or on a Mac without Xcode's watchOS platform a copy of it with the
# Apple Watch app left out, since Xcode refuses to build that part there and the iPhone app with it.
#
#   scripts/watch-project.sh               what this Mac can build
#   scripts/watch-project.sh --without     always the copy without the watch app
#   scripts/watch-project.sh --required    stops instead of leaving the watch app out, for a release
set -euo pipefail
cd "$(dirname "$0")/.."
# A release must never lose the watch app, so it asks for the platform instead.
missing="Xcode's watchOS platform isn't installed here. Install it with: xcodebuild -downloadPlatform watchOS"
if [ "${1:-}" != "--without" ] && xcrun simctl list runtimes available 2>/dev/null | grep -q '^watchOS'; then
    echo Hermit.xcodeproj
    exit 0
fi
[ "${1:-}" != "--required" ] || { echo "$missing" >&2; exit 1; }
[ "${1:-}" = "--without" ] || echo "$missing. Building without the Apple Watch app." >&2
copy=build/tests/without-watch/Hermit.xcodeproj
rm -rf "$copy"
mkdir -p "$(dirname "$copy")"
cp -R Hermit.xcodeproj "$copy"
rm -rf "$copy/xcuserdata" "$copy/project.xcworkspace/xcuserdata"
# Every object of the watch app's own has an ID starting 99 and a line to itself, so dropping those lines, and the IDs
# wherever they're listed, leaves the rest as it was.
id='99[0-9A-F]{22}'
sed -E -i '' -e "/^[[:space:]]*$id /d" -e "s/, $id//g" -e 's|projectDirPath = ""|projectDirPath = "../../.."|' "$copy/project.pbxproj"
# The scheme names its project from the top folder, where the copy still builds.
sed -i '' "s|container:Hermit.xcodeproj|container:$copy|" "$copy/xcshareddata/xcschemes/Hermit.xcscheme"
! grep -qE "$id" "$copy/project.pbxproj" || { echo "The watch app couldn't be left out. See scripts/watch-project.sh." >&2; exit 1; }
echo "$copy"
