#!/bin/bash
set -eu
swiftc -module-cache-path build/cache -import-objc-header Sources/Bridge.h Sources/{AccessClient,AccessProtocol,Job,Disk,ImageRepair,Engine,Rescue}.swift Tests/Copy.swift build/Bridge.o -o build/Copy
dir=$(mktemp -d)
for format in msdos exfat; do
    file="$dir/$format.img"
    mkfile -n 128m "$file"
    if [[ "$format" == exfat ]]; then
        dev=$(hdiutil attach -nomount -imagekey diskimage-class=CRawDiskImage "$file" | awk 'NR==1{print $1}')
        [[ "$dev" =~ ^/dev/disk[0-9]+$ ]]
        diskutil info -plist "$dev" | plutil -extract BusProtocol raw - | grep -i '^Disk Image$'
        diskutil eraseVolume ExFAT TEST "$dev"
        hdiutil detach "$dev"
    else
        /sbin/newfs_msdos -F 16 -S 512 -s 262144 "$file"
    fi
    shasum "$file" > "$dir/hash"
    build/Copy "$file"
    shasum -c "$dir/hash"
done
