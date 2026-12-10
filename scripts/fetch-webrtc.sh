#!/bin/zsh
# Downloads the WebRTC framework into Vendor/ and checks it against the published checksum.
# It's too large for git, so run this once after cloning.
set -e
cd "$(dirname "$0")/.."
version=156.0.0
checksum=43c2a6f7a650185bbc911d7605a979589671886e8fc0ac283f54fdf3f511dc46
[ -d Vendor/WebRTC.xcframework ] && exit 0
mkdir -p Vendor
zip=$(mktemp -t webrtc).zip
curl -fL --retry 3 -o "$zip" "https://github.com/stasel/WebRTC/releases/download/$version/WebRTC-M156.xcframework.zip"
echo "$checksum  $zip" | shasum -a 256 -c -
unzip -q "$zip" -d Vendor
rm -f "$zip"
