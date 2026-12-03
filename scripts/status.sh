#!/usr/bin/env bash
set -euo pipefail

echo "=== USB Device ==="
lsusb | grep -i "0bda:b853" || echo "0bda:b853 not found"

echo "=== Firmware File ==="
ls -lh /lib/firmware/rtl_bt/rtl8852bd_eco4.bin 2>&1 || true

echo "=== Module Info ==="
modinfo btrtl | grep -E "^(filename|vermagic|firmware.*eco4)" || true

echo "=== Kernel Log (btrtl / eco4) ==="
dmesg | grep -iE "hci0: RTL:" | tail -n 10 || true

echo "=== RFKill ==="
rfkill list bluetooth || true

echo "=== BlueZ Controller ==="
bluetoothctl show | grep -E "Controller|Name:|Powered:|PowerState:|UUID: Audio" || true
