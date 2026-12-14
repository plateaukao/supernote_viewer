#!/bin/sh
set -eu
cd "$(dirname "$0")"

: "${SIGNING_IDENTITY:?Set SIGNING_IDENTITY to your Developer ID Application certificate name or hash}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool Keychain profile}"

./build.sh
app="build/Supernote Viewer.app"
workdir=$(mktemp -d "$PWD/build/notarize.XXXXXX")
trap 'rm -rf "$workdir"' EXIT
trap 'exit 1' HUP INT TERM

ditto -c -k --keepParent "$app" "$workdir/submission.zip"
xcrun notarytool submit "$workdir/submission.zip" --keychain-profile "$NOTARY_PROFILE" \
    --wait --output-format json > "$workdir/result.json"
cat "$workdir/result.json"

if [ "$(plutil -extract status raw -o - "$workdir/result.json")" != Accepted ]; then
    submission=$(plutil -extract id raw -o - "$workdir/result.json")
    xcrun notarytool log "$submission" --keychain-profile "$NOTARY_PROFILE"
    exit 1
fi

xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw -o - Info.plist)
archive="build/Supernote-Viewer-${version}-$(uname -m).zip"
ditto -c -k --keepParent "$app" "$workdir/release.zip"
mv "$workdir/release.zip" "$archive"
printf '%s\n' "$archive"
