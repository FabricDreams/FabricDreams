#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
working_dir="$(mktemp -d)"
trap 'rm -rf "$working_dir"' EXIT
xcodebuild -version
xcodebuild -project Allogram.xcodeproj -scheme Allogram -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$working_dir/build" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  ONLY_ACTIVE_ARCH=NO ARCHS=arm64 build
app="$working_dir/build/Build/Products/Release-iphoneos/Allogram.app"
test -f "$app/Info.plist"
test -x "$app/Allogram"
plutil -lint "$app/Info.plist"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")" = ru.allogram.mobile
xcrun lipo -archs "$app/Allogram" | grep -qw arm64
mkdir -p "$working_dir/Payload" dist
ditto "$app" "$working_dir/Payload/Allogram.app"
repo_path="$PWD"
(
  cd "$working_dir"
  /usr/bin/zip -q -r -X "$repo_path/dist/Allogram.ipa" Payload
)
unzip -tq dist/Allogram.ipa
(
  cd dist
  shasum -a 256 Allogram.ipa > Allogram.ipa.sha256
)
echo 'Unsigned iPhone IPA; device signing is still required.'
