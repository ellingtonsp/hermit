#!/bin/bash
# Builds, signs and notarizes the Mac app from the current main, then publishes it where every copy of
# Hermit looks for updates: a release on the public hermit-bridge repo, plus mac.json at its root.
#
#   scripts/release-mac.sh ["What changed"]
#
# Run from a clean main with the build number already raised (the same number TestFlight gets), on a Mac
# signed in to Xcode with the team account. The build number is how the app knows an update is newer.
set -euo pipefail
cd "$(dirname "$0")/.."
notes=${1:-}
public=${HERMIT_BRIDGE_CLONE:-$HOME/Developer/hermit-bridge}
repo=ellingtonsp/hermit-bridge
[ "$(git branch --show-current)" = main ] && [ -z "$(git status --porcelain)" ] || { echo "Run this from a clean main." >&2; exit 1; }
[ -d "$public/.git" ] || { echo "Clone $repo to $public first." >&2; exit 1; }
version=$(grep -o 'MARKETING_VERSION = [0-9.]*' Hermit.xcodeproj/project.pbxproj | head -1 | awk '{print $3}')
build=$(grep -o 'CURRENT_PROJECT_VERSION = [0-9]*' Hermit.xcodeproj/project.pbxproj | head -1 | awk '{print $3}')
tag="mac-$build"
image="Hermit-$version-$build.dmg"
if gh release view "$tag" -R "$repo" >/dev/null 2>&1; then
    echo "Build $build is already published. Raise the build number first." >&2
    exit 1
fi

scripts/check-bridge-published.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/upload.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>625KS7SUF9</string>
  <key>signingStyle</key><string>automatic</string>
  <key>destination</key><string>upload</string>
</dict></plist>
PLIST
echo "== Archiving $version ($build)"
xcodebuild -project Hermit.xcodeproj -scheme Hermit -configuration Release \
    -destination 'generic/platform=macOS,variant=Mac Catalyst' -archivePath "$work/Hermit.xcarchive" \
    -onlyUsePackageVersionsFromResolvedFile -allowProvisioningUpdates archive -quiet
echo "== Sending to Apple's notary service"
xcodebuild -exportArchive -archivePath "$work/Hermit.xcarchive" -exportOptionsPlist "$work/upload.plist" \
    -exportPath "$work/upload" -allowProvisioningUpdates -quiet
for attempt in $(seq 1 40); do
    if xcodebuild -exportNotarizedApp -archivePath "$work/Hermit.xcarchive" -exportPath "$work/notarized" >/dev/null 2>&1; then break; fi
    [ "$attempt" = 40 ] && { echo "Notarization didn't finish in time." >&2; exit 1; }
    sleep 20
done
spctl -a -t exec "$work/notarized/Hermit.app"
[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$work/notarized/Hermit.app/Contents/Info.plist")" = com.ellington.hermit ] ||
    { echo "The archive has the wrong app ID, so not publishing." >&2; exit 1; }

scripts/keep-symbols.sh "$work/Hermit.xcarchive" "$build-mac" || echo "The symbols weren't kept, so crashes in this build can't be read." >&2

echo "== Packaging"
mkdir -p "$work/image"
cp -R "$work/notarized/Hermit.app" "$work/image/"
ln -s /Applications "$work/image/Applications"
hdiutil create -volname "Hermit $version" -srcfolder "$work/image" -ov -format UDZO "$work/$image" -quiet
sha=$(shasum -a 256 "$work/$image" | cut -d' ' -f1)
size=$(stat -f %z "$work/$image")
url="https://github.com/$repo/releases/download/$tag/$image"
python3 - "$work/mac.json" "$version" "$build" "$image" "$sha" "$notes" "$size" "$url" <<'PY'
import json, sys
path, version, build, image, sha, notes, size, url = sys.argv[1:]
json.dump({"version": version, "build": int(build), "file": image, "sha256": sha, "notes": notes, "size": int(size), "url": url},
          open(path, "w"), indent=1)
PY

echo "== Publishing"
# The download goes up before the manifest points at it, so no app is ever sent to a missing file.
gh release create "$tag" "$work/$image" -R "$repo" --title "Hermit $version ($build) for Mac" \
    --notes "${notes:-Hermit $version for Mac.}"$'\n\n'"SHA-256 of $image: \`$sha\`" >/dev/null
git -C "$public" pull -q --ff-only
cp "$work/mac.json" "$public/mac.json"
git -C "$public" add mac.json
git -C "$public" commit -q -m "Mac build $build"
git -C "$public" push -q

# Mac apps older than build 11 ask the owner's own bridge instead, so it keeps a copy too.
updates=~/.hermes/app-bridge/updates
if [ -d ~/.hermes/app-bridge ]; then
    mkdir -p "$updates"
    cp "$work/$image" "$updates/"
    cp "$work/mac.json" "$updates/mac.json"
    find "$updates" -name 'Hermit-*.dmg' ! -name "$image" -delete
fi
echo "Published Mac build $build. Running Mac apps will offer it."
