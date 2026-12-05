# UGREEN AX1800 CM960 (P/N 75617) — Linux DKMS Driver (Wi-Fi 6 PCIe + Bluetooth 5.4 USB)

Ready-to-use **DKMS** driver package, bit-exact verified firmwares, and Linux system configuration for the **UGREEN AX1800 Wi-Fi 6 + Bluetooth 5.4 PCIe Adapter** (Model **CM960**, P/N **75617**), based on the **AICSemi AIC8800D80X2P** chipset.

Tested on **Ubuntu 24.04.5 LTS** with **UEFI Secure Boot enabled** across kernels `6.8.0-78-generic` and `6.8.0-151-generic` — both **Wi-Fi 6 (2×2 MIMO 5 GHz / 2.4 GHz)** and **Bluetooth 5.4 (BlueZ)** work simultaneously with **zero kernel warnings or panics**, survive suspend/resume, and automatically rebuild & sign across kernel updates via DKMS.

> **Upstream Source & Contribution:** The driver source code in `src/` is derived from **[`radxa-pkg/aic8800`](https://github.com/radxa-pkg/aic8800)** (commit [`5562c254`](https://github.com/radxa-pkg/aic8800/commit/5562c254b0231be34588dc608ec28c4f1d613285), packaging the AICSemi AIC8800 Linux SDK V5.0). All pure C kernel-driver fixes have been submitted upstream as clean DEP-3 patches in **[`radxa-pkg/aic8800#126`](https://github.com/radxa-pkg/aic8800/pull/126)** (via fork [`JF3Env/aic8800`](https://github.com/JF3Env/aic8800)). This standalone repository exists to provide a lightweight (~4 MB) one-command Ubuntu/Debian DKMS installer along with the bit-exact UGREEN CM960 firmwares and Linux desktop/Secure Boot configuration.

---

## Supported Hardware

| Component | Bus | Vendor:Device ID | Kernel Module | Notes |
| --- | --- | --- | --- | --- |
| **Wi-Fi 6 (AX1800, 2×2 MIMO)** | PCIe | `a69c:8d90` (Subsys `0002:0001`) | `aic8800D80_fdrv` | Loads combined Wi-Fi + USB-BT firmware `fmacfwbt_8800D80X2_pcie.bin` |
| **Zero-CD Mass Storage (Boot state)** | USB (internal 9-pin header) | `368b:5731` | *(ignored by udev)* | Temporary pre-firmware state; transitions automatically once `aic8800D80_fdrv` boots the chip |
| **Bluetooth 5.4 Controller** | USB (internal 9-pin header) | `368b:8da1` | `aic_btusb` | HCI 5.4 / LMP 5.4, full BlueZ support (`CONFIG_BLUEDROID=0`) |

> **Hardware reminder:** Bluetooth on the UGREEN CM960 uses the **internal 9-pin USB motherboard header cable** included in the box. Make sure it is plugged in firmly — PCIe alone only provides Wi-Fi.

---

## Quick Start (Ubuntu / Debian)

### 1. Install build prerequisites

```bash
sudo apt update
sudo apt install -y build-essential dkms linux-headers-$(uname -r) git
```

### 2. Clone and run the installer

```bash
git clone https://github.com/JF3Env/ugreen-cm960-aic8800-linux.git
cd ugreen-cm960-aic8800-linux
sudo ./install.sh
```

### 3. Secure Boot (MOK Enrollment — first time only)

If **UEFI Secure Boot** is enabled, `install.sh` automatically signs `aic8800D80_fdrv` and `aic_btusb` with Ubuntu's DKMS Machine Owner Key (`/var/lib/shim-signed/mok/MOK.priv` / `MOK.der`):

- If your MOK key is **already enrolled**, the modules load immediately and both Wi-Fi 6 and Bluetooth 5.4 come online right away.
- If your MOK key is **not yet enrolled**, `install.sh` runs `mokutil --import /var/lib/shim-signed/mok/MOK.der` and prompts you to choose a simple one-time password. Reboot (`sudo reboot`), and on the blue **Perform MOK management** UEFI screen select:
  `Enroll MOK` → `Continue` → `Yes` → *enter your password* → `Reboot`.

### 4. Verify installation

```bash
./verify.sh
```

Expected highlights:
- `dkms status aic8800d80x2` shows `installed` for every kernel with headers.
- `lspci -nnk -d a69c:8d90` shows `Kernel driver in use: aic8800D80_fdrv`.
- `lsusb` shows `368b:8da1 AicSemi AIC8800D80X2` (no longer stuck at `368b:5731`).
- `hciconfig -a` shows `hci0` `UP RUNNING`, `HCI Version: 5.4`, `LMP Version: 5.4`, `errors: 0`.
- `journalctl -k -b` shows zero `Unexpected gfp`, zero `UBSAN`, and zero `fw run err` messages.

### Uninstall

```bash
sudo ./uninstall.sh
```

---

## What `install.sh` Configures

| Path | Purpose |
| --- | --- |
| `/lib/firmware/aic8800D80X2/` | Installs bit-exact official UGREEN CM960 Wi-Fi + BT firmwares and RF/BT config files |
| `/usr/src/aic8800d80x2-5.0.0/` | DKMS source tree (`AUTOINSTALL="yes"`) — auto-rebuilds & signs on future kernel updates |
| `/lib/modules/<kver>/updates/dkms/` | MOK-signed `aic8800D80_fdrv.ko*` and `aic_btusb.ko*` for every installed kernel with headers |
| `/etc/udev/rules.d/70-aic8800-ugreen-cm960.rules` | Sets `ENV{UDISKS_IGNORE}="1"` on `368b:5731` so desktop automounters do not interfere while firmware re-enumerates USB to `368b:8da1` |
| `/etc/modprobe.d/aic8800d80x2-btusb.conf` | Sets `softdep btusb pre: aic_btusb` and conservative `btusb` options (`enable_autosuspend=0 reset=0`) |
| `/etc/modules-load.d/aic8800d80x2.conf` | Autoloads `aic8800D80_fdrv` and `aic_btusb` at boot |
| `/usr/lib/systemd/system-sleep/aic8800d80x2` | Cleanly unloads and reloads `aic8800D80_fdrv` across suspend/resume |

---

## Upstream Provenance & Exact Changes vs. `radxa-pkg/aic8800`

### Original Upstream Sources
- **Driver source base:** **[`radxa-pkg/aic8800`](https://github.com/radxa-pkg/aic8800)** (Radxa Computer Co., Ltd & contributors), commit [`5562c254b0231be34588dc608ec28c4f1d613285`](https://github.com/radxa-pkg/aic8800/commit/5562c254b0231be34588dc608ec28c4f1d613285) (`2026-11-10`), based on the **AICSemi / RivieraWaves RWNX** AIC8800 Linux SDK V5.0:
  - `src/aic8800_fdrv/` ← `src/PCIE/driver_fw/driver/aic8800d80x2/aic8800_fdrv/`
  - `src/aic_btusb/` ← `src/USB/driver_fw/drivers/aic_btusb/`
  - Fallback firmwares & RF/BT config templates ← `src/PCIE/driver_fw/fw/aic8800D80X2/` and `src/USB/driver_fw/fw/aic8800D80X2/`
  - Linux 6.13–6.19 compatibility & BlueZ default (`CONFIG_BLUEDROID=0`) patterns adapted from `radxa-pkg/aic8800/debian/patches/`
- **Official UGREEN CM960 firmwares (6 files):** Extracted bit-for-bit from UGREEN's official Windows driver (`aicpciewifix_x64.sys`) and verified via PE Checksum and Authenticode SHA-256.
- **Upstream PR:** **[`radxa-pkg/aic8800#126`](https://github.com/radxa-pkg/aic8800/pull/126)** (clean DEP-3 quilt patches for `src/PCIE/driver_fw/driver/aic8800d80x2/aic8800_fdrv/`, without third-party firmware blobs).

### File-by-File Changes vs. Upstream (`17` modified source files)

The complete unified diff against `radxa-pkg/aic8800@5562c254` is included in **[`patches/changes-vs-radxa-aic8800-5562c254.patch`](patches/changes-vs-radxa-aic8800-5562c254.patch)**.

| File | Changes Made |
| --- | --- |
| `src/aic8800_fdrv/Makefile` | Enable `CONFIG_USB_BT = y`; disable `CONFIG_RX_SKBLIST` & `CONFIG_RX_TASKLET` (fixes A-MSDU panic); add modern GCC `-Wno-*` flags |
| `src/aic8800_fdrv/aicwf_pcie.c` | Add `{ }` null terminator + `MODULE_DEVICE_TABLE(pci, aic8820_pci_ids)`; add D80X2 pre-init reset/mailbox clear & `CONFIG_USB_BT` firmware selection on resume; include `rwnx_compat.h` |
| `src/aic8800_fdrv/rwnx_platform.c` | Restore `MODULE_IMPORT_NS(VFS_internal_...)` for kernels 5.4–6.12; add D80X2 pre-init reset/mailbox clear, `emb_shrm` tail zeroing, `CONFIG_USB_BT` firmware selection (`fmacfwbt_8800D80X2_pcie.bin`), and `fw_init_done = 0` + `mdelay(2)` in `pcie_reset_firmware()` |
| `src/aic8800_fdrv/aicwf_bt_init.c` | Write `0x40100020 = 0x3` (cache bypass) before uploading `fw_patch` on D80X2; unconditionally reload BT patches on D80X2; reset local `bt_init_st = 0` before polling `BT_INIT_DONE_BIT` |
| `src/aic8800_fdrv/aicwf_pcie_api.c` | Downgrade noisy per-1 KB `aic dma set` print to `LOGDEBUG` |
| `src/aic8800_fdrv/rwnx_mod_params.c` | Fix comma-expression typo `(rwnx_hw, ...)` and allocate `>= 12288`-byte contiguous RX buffers when `!CONFIG_RX_SKBLIST` |
| `src/aic8800_fdrv/rwnx_irqs.c` | Sync full `ipc_buf->size` (`dma_sync_single_for_cpu`) and drop malformed frames where `rx_len > skb_tailroom(skb)` before `skb_put()` |
| `src/aic8800_fdrv/rwnx_rx.c` | Bounds-check A-MSDU sub-frames (`sublen < 6 \|\| skb->len < sublen + 14`) & `pull_len`, fix `sub_skb` and parent `skb` leaks; add Linux 6.17 `link_id` guards; include `rwnx_compat.h` |
| `src/aic8800_fdrv/rwnx_utils.c` | Remove `GFP_DMA32` from `__dev_alloc_skb()` in `rwnx_ipc_rxskb_alloc()` (eliminates Linux 6.8+ `Unexpected gfp` warnings on >8 KB allocations) |
| `src/aic8800_fdrv/rwnx_main.c` | Include `<generated/utsrelease.h>`; extend `set_monitor_channel` version guards for Linux 6.12.101+ and Ubuntu 6.8 backports (`UTS_UBUNTU_RELEASE_ABI >= 100`); add Linux 6.14–6.17 `cfg80211` callback signature guards |
| `src/aic8800_fdrv/rwnx_gki.c`, `rwnx_gki.h` | Add Linux 6.17 `link_id` parameter to `rwnx_cfg80211_rx_spurious_frame` and `rwnx_cfg80211_rx_unexpected_4addr_frame` |
| `src/aic8800_fdrv/rwnx_compat.h`, `aic_priv_cmd.c`, `aicwf_tcp_ack.c` | Add Linux 6.15–6.19 compat macros (`timer_delete`, `timer_delete_sync`, `timer_container_of`, `in_hardirq`) and include `rwnx_compat.h` |
| `src/aic_btusb/aic_btusb.h`, `src/aic_btusb/Makefile` | Set `CONFIG_BLUEDROID 0` (standard Linux BlueZ) and add `-Wno-unused-*` flags; clean CRLF line endings |

**New packaging/config files added in this repo:** `install.sh`, `verify.sh`, `uninstall.sh`, `src/Makefile`, `src/dkms.conf`, `config/*`, `docs/TECHNICAL_NOTES.md`, `patches/changes-vs-radxa-aic8800-5562c254.patch`.

---

## Summary of Fixes Included in This Repository

Stock AICSemi Linux SDK drops fail on the UGREEN CM960 under modern Linux kernels (6.8+) for **five distinct reasons**, all resolved here. See **[`docs/TECHNICAL_NOTES.md`](docs/TECHNICAL_NOTES.md)** for the full engineering write-up, register sequences, crash post-mortem, and Inno Setup firmware extraction details.

1. **Bit-exact UGREEN CM960 firmwares (`firmware/aic8800D80X2/`):**
   - Official UGREEN CM960 Windows installers bundle `aicpciewifix_x64.sys` inside an Inno Setup 5.3.9+ archive using the `inno_exe_decoder_5200` (`flip_high_byte=true`) x86 CALL/JMP filter. Naive payload extraction corrupts 162 bytes of `fmacfwbt_8800D80X2_pcie.bin` and causes `fw run err: 801`.
   - All 6 active firmwares were extracted after reversing the exact Inno Setup x86 filter and cryptographically verified against the driver's **PE Checksum (`0x0030a5fd`)** and **Microsoft Authenticode SHA-256 (`558a289635fa0ad88bce4a6f9a0491f0f286778932abe5ac484db835ca384657`)**.
2. **Simultaneous Wi-Fi 6 + Bluetooth 5.4 bring-up:**
   - Enabled `CONFIG_USB_BT=y` and `CONFIG_USE_BT=y` in `src/aic8800_fdrv/Makefile` and selected `fmacfwbt_8800D80X2_pcie.bin` in `rwnx_platform.c` and `aicwf_pcie.c`.
   - Added pre-init BT+Wi-Fi reset + mailbox clear + `emb_shrm` tail zeroing (`rwnx_platform.c`, `aicwf_pcie.c`) and cache-bypass write `0x40100020 = 0x3` + unconditional D80X2 BT patch reload (`aicwf_bt_init.c`) matching the Windows driver.
   - Configured `aic_btusb` for standard Linux BlueZ (`CONFIG_BLUEDROID=0`) with `MODULE_DEVICE_TABLE` for `368b:8da1`.
3. **Fixed Linux 6.8+ Wi-Fi 6 A-MSDU RX kernel panic (`UBSAN` / GPF in `skb_release_data`):**
   - The official `fmacfwbt_8800D80X2_pcie.bin` DMAs complete A-MSDU frames (3 KB–11 KB) into a single contiguous RX buffer rather than splitting across 2 KB `CONFIG_RX_SKBLIST` chains.
   - Disabled `CONFIG_RX_SKBLIST` and `CONFIG_RX_TASKLET` (`src/aic8800_fdrv/Makefile`), allocated 12 KB contiguous RX `sk_buff`s (`rwnx_mod_params.c`), added `dma_sync_single_for_cpu` + strict `rx_len > skb_tailroom(skb)` drop guard (`rwnx_irqs.c`), and added A-MSDU sub-frame bounds checks + `sk_buff` leak fixes (`rwnx_rx.c`).
4. **Eliminated `Unexpected gfp: 0x4 (GFP_DMA32)` kernel warnings:**
   - Linux 6.8 `__kmalloc_large_node` (>8 KB) rejects `GFP_DMA32`. Changed `rwnx_ipc_rxskb_alloc()` in `rwnx_utils.c` to use `GFP_ATOMIC` (while `dma_map_single()` + 32-bit DMA mask validation handle SWIOTLB cleanly).
5. **Clean Zero-CD & multi-kernel DKMS/MOK packaging:**
   - Replaced destructive `eject` udev rules with `ENV{UDISKS_IGNORE}="1"` on `368b:5731`.
   - Enforced `umask 022` and `chmod 644` on `modules.dep*` / `updates/dkms/aic*` so non-root `modinfo`/`lspci` work properly, and handled `mokutil --test-key` exit codes cleanly under `set -euo pipefail`.

---

## Firmware Checksums (`firmware/aic8800D80X2/`)

The 6 core binaries extracted and cryptographically verified from the official UGREEN CM960 driver (`aicpciewifix_x64.sys`):

| File | Size (bytes) | MD5 |
| --- | ---: | --- |
| `fmacfwbt_8800D80X2_pcie.bin` | 453,224 | `eeaa181d3ac2960b31bb7babc43e429a` |
| `fw_adid_8800d80x2_u05.bin` | 1,816 | `cdf8e2a582a88c765a47ca0538711390` |
| `fw_patch_8800d80x2_u05.bin` | 7,696 | `ff83e5d0db1b667110905f01385954b9` |
| `fw_patch_8800d80x2_u05_ext0.bin` | 10,352 | `865b2b84cb28fb8afb407607f6d875c4` |
| `fw_patch_8800d80x2_u05_ext1.bin` | 18,864 | `e85a8b3216f374dc2035ac37ca3f316a` |
| `fw_patch_table_8800d80x2_u05.bin` | 1,088 | `6c0797eef4cea89af7c062f9d9e492a3` |

---

## Verified Test Results

Tested on **Ubuntu 24.04.5 LTS** (`x86_64`), Secure Boot **enabled**, kernels **`6.8.0-78-generic`** and **`6.8.0-151-generic`**:

- **Wi-Fi 6 (5 GHz, `wlp3s0`):**
  - Ping (`1.1.1.1`): 0% packet loss, ~18.6 ms average RTT.
  - Sustained HTTP downloads: 20 MB @ **18.2 MB/s (~146 Mbps)**, 50 MB @ **15.5 MB/s (~124 Mbps)**; 5 MB upload @ **5.4 MB/s (~44 Mbps)**; **0 RX/TX errors**.
- **Bluetooth 5.4 (`hci0`, `368b:8da1`):**
  - `UP RUNNING`, **HCI 5.4 / LMP 5.4**, `bluetooth.service active`, active scan discovers 20+ nearby BLE/classic devices with **0 HCI errors**.
- **Hot-reload & Cold Boot:**
  - `modprobe -r` / `modprobe` cleanly resets and brings both Wi-Fi 6 and Bluetooth 5.4 back online in <3 ms (`bt init done: err = 0, st = 10001`).
  - **0** kernel warnings (`Unexpected gfp`, `UBSAN`, `BUG`, `Call Trace`, `fw run err`) in `dmesg` / `journalctl -k`.

---

## Troubleshooting

- **`modprobe: ERROR: could not insert 'aic8800D80_fdrv': Key was rejected by service`**
  UEFI Secure Boot is enabled and the Ubuntu MOK key is not yet enrolled. Run:
  ```bash
  sudo mokutil --import /var/lib/shim-signed/mok/MOK.der
  sudo reboot
  ```
  Then enroll the key in the blue UEFI MOK Manager screen.
- **Wi-Fi works, but `lsusb` shows neither `368b:5731` nor `368b:8da1`**
  Check the internal 9-pin USB cable connecting the PCIe card to the motherboard's USB 2.0 header.
- **Bluetooth stuck on `368b:5731` (USB Mass Storage)**
  Verify `aic8800D80_fdrv` is loaded (`lsmod | grep aic8800`) and check `journalctl -k -b | grep -iE 'bt init|fw init|fmacfwbt'`. Make sure `/lib/firmware/aic8800D80X2/fmacfwbt_8800D80X2_pcie.bin` matches the MD5 checksum above.
- **After a future Ubuntu kernel update**
  DKMS (`AUTOINSTALL="yes"`) rebuilds and signs the modules automatically during `apt upgrade`. If headers were installed after the kernel, run `sudo dkms autoinstall` or re-run `sudo ./install.sh`.

---

## Credits, License & Disclaimer

- **Upstream Credits:**
  - **[`radxa-pkg/aic8800`](https://github.com/radxa-pkg/aic8800)** (Radxa Computer Co., Ltd & community contributors) for maintaining the upstream AIC8800 Linux driver packaging and kernel compatibility patches.
  - **AICSemi / RivieraWaves RWNX** for the underlying Linux driver SDK.
- **Kernel driver source (`src/`), patches, scripts, and configs:** GNU General Public License v2.0 (`GPL-2.0-only`), matching `MODULE_LICENSE("GPL")` and `radxa-pkg/aic8800`'s `debian/copyright` (`Files: src/* License: GPL-2`). See [`LICENSE`](LICENSE).
- **Binary firmwares (`firmware/aic8800D80X2/`):** Proprietary firmware binaries authored by AICSemi / distributed by UGREEN for the AIC8800D80X2P hardware, included solely to enable this device on Linux.
- This is an independent community-maintained package and is not officially affiliated with Radxa, UGREEN, or AICSemi.
