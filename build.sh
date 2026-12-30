#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=13.0
export CLANG_MODULE_CACHE_PATH="$PWD/build/cache"
APP=${APP:-build/SDMedic-1.1.1/SDMedic.app}
D="$APP/Contents"
identity=${SIGN_IDENTITY:-"Apple Development"}
label=tw.roga.SDMedic.Access
mkdir -p "$D"/{MacOS,Resources,Library/LaunchDaemons}
cp "Daemon/$label.plist" "$D/Library/LaunchDaemons/"
plutil -lint "$D/Library/LaunchDaemons/$label.plist"
clang -Wall -Werror -O2 -c Sources/Bridge.c -o build/Bridge.o
flags=(-swift-version 5 -O -import-objc-header Sources/Bridge.h)
swiftc "${flags[@]}" -D DAEMON Sources/{AccessProtocol,Disk,Job}.swift Daemon/Service.swift build/Bridge.o -o "$D/MacOS/SDMedicService"
codesign --force --options runtime --identifier "$label" -s "$identity" "$D/MacOS/SDMedicService"
swiftc "${flags[@]}" Sources/*.swift build/Bridge.o -o "$D/MacOS/SDMedic"
cp Info.plist "$D/"
swift Icon.swift "$D/Resources/AppIcon.icns"
codesign --force --options runtime -s "$identity" "$APP"
codesign --verify --strict --deep "$APP"
