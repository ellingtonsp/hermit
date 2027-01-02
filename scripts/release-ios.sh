#!/bin/zsh
# Sends the current main to TestFlight. Run it from a clean main after the build number has been raised.
#
#   scripts/release-ios.sh
#
# People in the internal Team group get the build as soon as Apple finishes processing it, with no review.
# It reads the App Store Connect key from ~/.appstoreconnect/hermit.env, which holds three lines and stays
# out of the repo:
#   ASC_KEY_ID=...        ASC_ISSUER_ID=...        ASC_KEY_PATH=/path/to/AuthKey_....p8
set -e
cd "$(dirname "$0")/.."
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] ||
    { print "Run this from a clean main."; exit 1; }
git pull -q --ff-only
config=~/.appstoreconnect/hermit.env
[[ -r $config ]] || { print "Missing $config. See the top of this script."; exit 1; }
source $config
[[ -n "$ASC_KEY_ID" && -n "$ASC_ISSUER_ID" && -r "$ASC_KEY_PATH" ]] || { print "$config is incomplete."; exit 1; }
build=$(grep -o 'CURRENT_PROJECT_VERSION = [0-9]*' Hermit.xcodeproj/project.pbxproj | sort -u | awk '{print $3}')
[[ $(print $build | wc -l) -eq 1 ]] || { print "Targets disagree on the build number."; exit 1; }
# Each build says what it added, on the What's New screen people see after updating.
grep -q 'supportEmail = "support@example.com"' Hermit/Core/Diagnostics.swift &&
    { print "Set the real support address in Hermit/Core/Diagnostics.swift first."; exit 1; }
grep -q "Release(build: $build," Hermit/Core/WhatsNew.swift ||
    { print "Add what build $build adds to Hermit/Core/WhatsNew.swift first."; exit 1; }
scripts/watch-project.sh --required >/dev/null
scripts/check-bridge-published.sh
scripts/fetch-webrtc.sh >/dev/null
out=build/release
mkdir -p $out
cat > $out/ios.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>method</key><string>app-store-connect</string><key>teamID</key><string>625KS7SUF9</string><key>destination</key><string>upload</string><key>signingStyle</key><string>automatic</string></dict></plist>
P
auth=(-allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
rm -rf $out/Hermit.xcarchive
print "Archiving build $build ($(git rev-parse --short HEAD))."
xcodebuild -project Hermit.xcodeproj -scheme Hermit -configuration Release -destination 'generic/platform=iOS' \
    -onlyUsePackageVersionsFromResolvedFile -archivePath $out/Hermit.xcarchive $auth archive -quiet 2>&1 | grep -E ' error:' | sort -u | cut -c1-200 || true
plist=$out/Hermit.xcarchive/Products/Applications/Hermit.app/Info.plist
[[ -r $plist ]] || { print "The archive failed."; exit 1; }
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' $plist)" == com.ellington.hermit ]] ||
    { print "The archive has the wrong app ID, so not uploading."; exit 1; }
[[ "$(/usr/libexec/PlistBuddy -c 'Print WKCompanionAppBundleIdentifier' ${plist:h}/Watch/HermitWatch.app/Info.plist)" == com.ellington.hermit ]] ||
    { print "The archive has no watch app for this app ID, so not uploading."; exit 1; }
xcodebuild -exportArchive -archivePath $out/Hermit.xcarchive -exportOptionsPlist $out/ios.plist -exportPath $out/out $auth 2>&1 |
    grep -E ' error:|EXPORT|Upload succeeded' | sort -u | cut -c1-200
[[ ${pipestatus[1]} == 0 ]] || { print "The upload failed."; exit 1; }
scripts/keep-symbols.sh $out/Hermit.xcarchive $build-ios || print "The symbols weren't kept, so crashes in this build can't be read."
print "Build $build uploaded. Apple takes a few minutes to process it before it shows in TestFlight."
