#!/bin/sh
BASE="/mnt/us/extensions/footnote-noflash"
TARGET="/etc/xdg/awesome/lab126_ligl.lua"
STATE="$BASE/current_mode"

if grep -q " $TARGET " /proc/mounts 2>/dev/null; then
    M="active"
    [ -f "$STATE" ] && M="$(cat "$STATE")"
    eips 0 38 "Footnote No-Flash: ACTIVE [$M]                 "
else
    eips 0 38 "Footnote No-Flash: STOCK (not mounted)         "
fi
