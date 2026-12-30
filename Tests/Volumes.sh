#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'if [[ -n "${dev:-}" ]]; then hdiutil detach "$dev"; fi' EXIT
hdiutil create -size 128m -layout NONE -ov "$tmp/Test.dmg" >/dev/null
dev=$(hdiutil attach -nomount "$tmp/Test.dmg" | awk 'NR==1 {print $1}')
[[ "$dev" =~ ^/dev/disk[0-9]+$ ]]
diskutil info -plist "$dev" | plutil -extract VirtualOrPhysical raw - | grep -i '^Virtual$'
diskutil info -plist "$dev" | plutil -extract BusProtocol raw - | grep -i '^Disk Image$'
for fmt in FAT32 ExFAT; do
    diskutil eraseDisk "$fmt" SDMEDIC MBRFormat "$dev"
    diskutil verifyVolume "${dev}s1"
    diskutil repairVolume "${dev}s1"
    diskutil verifyVolume "${dev}s1"
done
