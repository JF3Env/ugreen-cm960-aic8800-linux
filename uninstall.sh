#!/usr/bin/env bash
set -euo pipefail
umask 022

PKG_NAME="aic8800d80x2"
PKG_VER="5.0.0"

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Please run with sudo: sudo $0" >&2
  exit 1
fi

echo "Unloading running kernel modules..."
modprobe -r aic_btusb 2>/dev/null || true
modprobe -r aic8800D80_fdrv 2>/dev/null || true

echo "Removing DKMS module ${PKG_NAME}/${PKG_VER}..."
dkms remove "${PKG_NAME}/${PKG_VER}" --all 2>/dev/null || true
rm -rf "/usr/src/${PKG_NAME}-${PKG_VER}"

echo "Removing configuration files and firmwares..."
rm -f /etc/udev/rules.d/70-aic8800-ugreen-cm960.rules
rm -f /etc/modprobe.d/aic8800d80x2-btusb.conf
rm -f /etc/modules-load.d/aic8800d80x2.conf
rm -f /usr/lib/systemd/system-sleep/aic8800d80x2
rm -rf /lib/firmware/aic8800D80X2

udevadm control --reload-rules || true
for kdir in /lib/modules/*/build; do
  [[ -d "${kdir}" ]] || continue
  kver="$(basename "$(dirname "${kdir}")")"
  depmod -a "${kver}" || true
  chmod 644 /lib/modules/"${kver}"/modules.* 2>/dev/null || true
done

echo "Uninstallation complete."
