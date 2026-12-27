#!/bin/sh
# Boots a simulator and makes sure UI tests can switch it to dark mode.
# On new simulators XCUIDevice.appearance may have no visible effect until simctl has changed it.
# Usage: Scripts/prepare-simulator.sh <device id>
set -eu
device="${1:?Usage: $0 <device id>}"
xcrun simctl bootstatus "$device" -b >/dev/null
original=$(xcrun simctl ui "$device" appearance)
for appearance in dark light dark light; do
    xcrun simctl ui "$device" appearance "$appearance"
    sleep 2
done
[ "$original" != dark ] || xcrun simctl ui "$device" appearance dark
echo "Simulator $device is ready"
