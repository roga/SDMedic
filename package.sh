#!/bin/bash
# Package an existing signed build without Finder metadata or local developer files.
set -euo pipefail
cd "$(dirname "$0")"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
app="build/SDMedic-$version/SDMedic.app"
codesign --verify --strict --deep "$app"
cmp Info.plist "$app/Contents/Info.plist"
arch=$(lipo -archs "$app/Contents/MacOS/SDMedic")
[[ "$arch" == "arm64" ]] || { echo "Expected an arm64 build" >&2; exit 1; }
name="SDMedic-$version-macOS-$arch.zip"
mkdir -p downloads
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/SDMedic" "$tmp/check"
ditto --norsrc --noextattr "$app" "$tmp/SDMedic/SDMedic.app"
cp docs/guide.md "$tmp/SDMedic/README.md"
ditto -c -k --norsrc --noextattr --keepParent "$tmp/SDMedic" "$tmp/$name"
ditto -x -k "$tmp/$name" "$tmp/check"
codesign --verify --strict --deep "$tmp/check/SDMedic/SDMedic.app"
mv "$tmp/$name" downloads/
(cd downloads && shasum -a 256 "$name" > "$name.sha256")
