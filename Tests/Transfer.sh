#!/bin/bash
set -euo pipefail
mkdir -p build
clang -Wall -Werror -c Sources/Bridge.c -o build/Bridge.o
swiftc -module-cache-path build/cache -D DAEMON -import-objc-header Sources/Bridge.h Sources/{AccessProtocol,Disk,Job}.swift Tests/XPC.swift build/Bridge.o -o build/XPCTest
codesign --force --options runtime --identifier tw.roga.SDMedic.XPCTest -s "${SIGN_IDENTITY:-Apple Development}" build/XPCTest
build/XPCTest
