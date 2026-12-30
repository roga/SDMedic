#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
clang -Wall -Werror -c Sources/Bridge.c -o build/Bridge.o
swiftc -module-cache-path build/cache -import-objc-header Sources/Bridge.h Sources/{Privacy,AccessClient,AccessProtocol,Job,Disk,ImageRepair,Engine,Rescue,Reports,Model,Views,Permissions}.swift Tests/Render.swift build/Bridge.o -o build/Render
build/Render -english NO
