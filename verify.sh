#!/usr/bin/env bash
set -u

echo "=== 1. DKMS STATUS ==="
dkms status aic8800d80x2 || true

echo "=== 2. LOADED KERNEL MODULES ==="
lsmod | grep -iE 'aic8800|aic_btusb|btusb' || echo "(no aic modules loaded)"

echo "=== 3. PCIe WI-FI (a69c:8d90) ==="
lspci -nnk -d a69c:8d90 || true

echo "=== 4. WI-FI INTERFACES ==="
ip -brief link || true
iw dev 2>/dev/null || true
nmcli device status 2>/dev/null || true

echo "=== 5. USB & BLUETOOTH ==="
lsusb | grep -iE '368b|a69c|aic|bluetooth' || lsusb
rfkill list 2>/dev/null || true
hciconfig -a 2>/dev/null || true
timeout 3 bluetoothctl list 2>/dev/null || true
timeout 3 bluetoothctl show 2>/dev/null || true
systemctl is-active bluetooth.service || true

echo "=== 6. RECENT KERNEL LOGS (AIC/BT/WIFI) ==="
journalctl -k -b --no-pager 2>/dev/null | grep -iE 'aic|8800|rwnx|btusb|hci0|368b|a69c' | tail -n 50 || true
