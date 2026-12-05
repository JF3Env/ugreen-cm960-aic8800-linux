#!/usr/bin/env bash
set -euo pipefail
umask 022

PKG_NAME="aic8800d80x2"
PKG_VER="5.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KVER="$(uname -r)"
MOK_PRIV="/var/lib/shim-signed/mok/MOK.priv"
MOK_DER="/var/lib/shim-signed/mok/MOK.der"

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Please run with sudo: sudo $0" >&2
  exit 1
fi

echo "============================================================"
echo " DKMS Installer: UGREEN AX1800 CM960 (AIC8800D80X2P)"
echo " Running kernel: ${KVER}"
echo "============================================================"

# 1. Check required build tools and kernel headers
for cmd in dkms make gcc depmod udevadm; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[ERROR] Required command not found: $cmd" >&2
    echo "Install dependencies with: sudo apt update && sudo apt install -y build-essential dkms linux-headers-${KVER}" >&2
    exit 1
  fi
done

if [[ ! -d "/lib/modules/${KVER}/build" ]]; then
  echo "[ERROR] Kernel headers for ${KVER} not found at /lib/modules/${KVER}/build" >&2
  echo "Install them with: sudo apt update && sudo apt install -y linux-headers-${KVER}" >&2
  exit 1
fi

# 2. Install AIC8800D80X2 firmwares
echo "[1/6] Installing firmwares to /lib/firmware/aic8800D80X2 ..."
install -d -m 755 /lib/firmware/aic8800D80X2
install -m 644 "${SCRIPT_DIR}/firmware/aic8800D80X2/"* /lib/firmware/aic8800D80X2/

# 3. Prepare DKMS source tree in /usr/src
echo "[2/6] Preparing DKMS source tree in /usr/src/${PKG_NAME}-${PKG_VER} ..."
if dkms status "${PKG_NAME}/${PKG_VER}" 2>/dev/null | grep -q "${PKG_NAME}"; then
  dkms remove "${PKG_NAME}/${PKG_VER}" --all || true
fi
rm -rf "/usr/src/${PKG_NAME}-${PKG_VER}"
install -d -m 755 "/usr/src/${PKG_NAME}-${PKG_VER}"
cp -a "${SCRIPT_DIR}/src/"* "/usr/src/${PKG_NAME}-${PKG_VER}/"

# 4. Build, install, and MOK-sign modules via DKMS for all installed kernels with headers
echo "[3/6] Building and installing DKMS modules ..."
dkms add -m "${PKG_NAME}" -v "${PKG_VER}"

SB_ENABLED=0
if command -v mokutil >/dev/null 2>&1 && mokutil --sb-state 2>/dev/null | grep -qi "SecureBoot enabled"; then
  SB_ENABLED=1
fi

install_for_kernel() {
  local target_kver="$1"
  echo "  -> Kernel ${target_kver} ..."
  dkms build -m "${PKG_NAME}" -v "${PKG_VER}" -k "${target_kver}"
  dkms install -m "${PKG_NAME}" -v "${PKG_VER}" -k "${target_kver}" --force
  chmod 644 /lib/modules/"${target_kver}"/updates/dkms/aic* 2>/dev/null || true
  depmod -a "${target_kver}"
  chmod 644 /lib/modules/"${target_kver}"/modules.* 2>/dev/null || true

  if [[ "${SB_ENABLED}" -eq 1 ]]; then
    local sign_file="/lib/modules/${target_kver}/build/scripts/sign-file"
    local signed_any=0
    for mod in aic8800D80_fdrv aic_btusb; do
      local mod_path
      mod_path="$(modinfo -k "${target_kver}" -n "${mod}" 2>/dev/null || true)"
      if [[ -n "${mod_path}" && -f "${mod_path}" ]]; then
        if ! modinfo "${mod_path}" 2>/dev/null | grep -q "^signer:"; then
          if [[ -x "${sign_file}" && -f "${MOK_PRIV}" && -f "${MOK_DER}" ]]; then
            echo "     Signing ${mod} (${target_kver}) with Ubuntu MOK..."
            case "${mod_path}" in
              *.zst)
                zstd -d -f "${mod_path}" -o "${mod_path%.zst}"
                "${sign_file}" sha512 "${MOK_PRIV}" "${MOK_DER}" "${mod_path%.zst}"
                zstd -f --rm "${mod_path%.zst}" -o "${mod_path}"
                ;;
              *.xz)
                xz -d -f "${mod_path}"
                "${sign_file}" sha512 "${MOK_PRIV}" "${MOK_DER}" "${mod_path%.xz}"
                xz -f "${mod_path%.xz}"
                ;;
              *.ko)
                "${sign_file}" sha512 "${MOK_PRIV}" "${MOK_DER}" "${mod_path}"
                ;;
            esac
            signed_any=1
          fi
        else
          echo "     Module ${mod} (${target_kver}) already signed: $(modinfo "${mod_path}" | awk -F': *' '/^signer:/{print $2}')"
        fi
      fi
    done
    if [[ "${signed_any}" -eq 1 ]]; then
      chmod 644 /lib/modules/"${target_kver}"/updates/dkms/aic* 2>/dev/null || true
      depmod -a "${target_kver}"
      chmod 644 /lib/modules/"${target_kver}"/modules.* 2>/dev/null || true
    fi
  fi
}

install_for_kernel "${KVER}"
for kdir in /lib/modules/*/build; do
  [[ -d "${kdir}" ]] || continue
  other_kver="$(basename "$(dirname "${kdir}")")"
  if [[ "${other_kver}" != "${KVER}" ]]; then
    install_for_kernel "${other_kver}"
  fi
done

# 5. Install udev rules, modprobe config, modules-load config, and suspend/resume hook
echo "[4/6] Installing udev, modprobe, autoload, and suspend/resume configs ..."
install -m 644 "${SCRIPT_DIR}/config/70-aic8800-ugreen-cm960.rules" /etc/udev/rules.d/70-aic8800-ugreen-cm960.rules
install -m 644 "${SCRIPT_DIR}/config/aic8800d80x2-btusb.conf" /etc/modprobe.d/aic8800d80x2-btusb.conf
install -m 644 "${SCRIPT_DIR}/config/aic8800d80x2.conf" /etc/modules-load.d/aic8800d80x2.conf
install -m 755 "${SCRIPT_DIR}/config/aic8800d80x2-sleep" /usr/lib/systemd/system-sleep/aic8800d80x2

udevadm control --reload-rules
systemctl enable bluetooth.service >/dev/null 2>&1 || true

# 6. Check Secure Boot MOK enrollment or load modules immediately
echo "[5/6] Checking Secure Boot / MOK status ..."
if [[ "${SB_ENABLED}" -eq 1 ]]; then
  if [[ -f "${MOK_DER}" ]]; then
    MOK_STATUS="$(LC_ALL=C mokutil --test-key "${MOK_DER}" 2>&1 || true)"
    if ! grep -qi "is already enrolled" <<< "${MOK_STATUS}"; then
      echo ""
      echo "============================================================"
      echo " NOTICE: UEFI Secure Boot is ENABLED!"
      echo " The Ubuntu DKMS MOK key (${MOK_DER}) is not enrolled in"
      echo " UEFI yet. Without enrolling it, the kernel will refuse to"
      echo " load out-of-tree DKMS modules."
      echo ""
      echo " 'mokutil' will now prompt you for a temporary one-time"
      echo " password (e.g. 12345678) to confirm on the blue"
      echo " 'Perform MOK management' screen on the next reboot."
      echo "============================================================"
      echo ""
      mokutil --import "${MOK_DER}"
      echo ""
      echo "============================================================"
      echo " INSTALLATION COMPLETE — REBOOT TO ENROLL THE MOK KEY:"
      echo "   1. Run: sudo reboot"
      echo "   2. On the blue UEFI screen ('Perform MOK management'):"
      echo "      Enroll MOK -> Continue -> Yes -> enter password -> Reboot"
      echo "   3. After booting into Linux, Wi-Fi 6 and Bluetooth 5.4"
      echo "      will come up automatically."
      echo "   4. Optional: run ${SCRIPT_DIR}/verify.sh to inspect status."
      echo "============================================================"
      exit 0
    fi
  fi
fi

echo "[6/6] Loading drivers now ..."
modprobe -r aic_btusb 2>/dev/null || true
modprobe -r aic8800D80_fdrv 2>/dev/null || true
modprobe aic8800D80_fdrv
modprobe aic_btusb || true
systemctl restart bluetooth.service || true

sleep 3
"${SCRIPT_DIR}/verify.sh" || true
