# Technical Notes & Engineering Recipe

This document records the complete investigation, reverse-engineering steps, root-cause analyses, and kernel driver fixes required to get **both** PCIe Wi-Fi 6 (`a69c:8d90`) and USB Bluetooth 5.4 (`368b:5731` → `368b:8da1`) on the **UGREEN AX1800 CM960 (P/N 75617 / AICSemi AIC8800D80X2P)** working reliably on Linux 6.8+.

- **Upstream driver source base:** [`radxa-pkg/aic8800`](https://github.com/radxa-pkg/aic8800) commit [`5562c254b0231be34588dc608ec28c4f1d613285`](https://github.com/radxa-pkg/aic8800/commit/5562c254b0231be34588dc608ec28c4f1d613285) (`src/PCIE/driver_fw/driver/aic8800d80x2/aic8800_fdrv` and `src/USB/driver_fw/drivers/aic_btusb`)
- **Complete source diff vs. upstream:** [`patches/changes-vs-radxa-aic8800-5562c254.patch`](../patches/changes-vs-radxa-aic8800-5562c254.patch)
- **Upstream pull request:** [`radxa-pkg/aic8800#126`](https://github.com/radxa-pkg/aic8800/pull/126)

---

## 1. Hardware Architecture & Boot Flow

The UGREEN CM960 PCIe adapter exposes two physical host interfaces on a single AIC8800D80X2P SoC:

1. **PCIe x1 (`a69c:8d90`, subsystem `0002:0001`):**
   - Hosts the Wi-Fi 6 MAC/PHY and also serves as the **firmware loader** for the on-chip Bluetooth subsystem.
2. **USB 2.0 via the internal 9-pin motherboard cable (`368b:5731` → `368b:8da1`):**
   - At cold power-on, the USB side enumerates as **`368b:5731`** (a "Zero-CD" USB mass-storage device containing the Windows driver installer).
   - Unlike older USB Wi-Fi dongles that use `usb_modeswitch` or `eject` to switch modes, on the AIC8800D80X2P PCIe+USB combo card **the PCIe Wi-Fi driver (`aic8800D80_fdrv`) is responsible for uploading the BT patches + combined Wi-Fi/USB-BT firmware (`fmacfwbt_8800D80X2_pcie.bin`) over PCIe**.
   - Once the BT subsystem boots (`BT_INIT_DONE_BIT` = bit 16 at `0x40500150` goes high, typically in ~2.5 ms) and the combined firmware starts, the chip drops `368b:5731` and re-enumerates on USB as **`368b:8da1`** (`AicSemi AIC8800D80X2`), a Bluetooth 5.4 HCI USB controller driven by `aic_btusb`.

---

## 2. Extracting Bit-Exact Firmwares from the Official UGREEN Windows Installer

### Why stock Linux SDK firmwares were not enough
Upstream generic AIC8800D80X2 Linux SDK packages often omit `fmacfwbt_8800D80X2_pcie.bin` or ship U03/non-USB-BT firmwares, whereas the UGREEN CM960 requires the **U05** BT patch set plus the combined **`fmacfwbt_8800D80X2_pcie.bin`** firmware embedded inside UGREEN's official Windows driver (`aicpciewifix_x64.sys`).

### The Inno Setup 5.3.9+ x86 CALL/JMP Filter Trap
The UGREEN Windows installer is an **Inno Setup 5.3.9+** archive. If you decompress the raw LZMA stream (`payload.bin`) without reversing Inno Setup's x86 executable pre-filter (`inno_exe_decoder_5200` with `flip_high_byte=true`), any `0xE8` (`CALL`) or `0xE9` (`JMP`) byte sequence inside the embedded PE binary — including inside its `.rdata` firmware blobs — remains filter-transformed!

In our extraction, skipping the Inno Setup x86 filter silently corrupted:
- **162 bytes** of `fmacfwbt_8800D80X2_pcie.bin` (causing `fw run err: 801` when the chip tried to boot)
- **3 bytes** of `fw_patch_8800d80x2_u05.bin`
- **6 bytes** of `fw_patch_8800d80x2_u05_ext1.bin`

### Reversing `inno_exe_decoder_5200` (`flip_high_byte=True`)
Applying the exact Inno Setup 5.3.9+ decoder (block size 64 KB) to the `aicpciewifix_x64.sys` slice inside the decompressed Inno payload restores a **100% bit-exact** Windows kernel driver:

```python
def decode_inno_exe_5200(data: bytes, flip_high_byte: bool = True) -> bytes:
    """Reverse Inno Setup 5.3.9+ x86 CALL/JMP filter (inno_exe_decoder_5200)."""
    out = bytearray(data)
    n = len(out)
    addr = 0
    block_size = 0x10000
    for block_start in range(0, n, block_size):
        block_end = min(block_start + block_size, n)
        i = block_start
        while i + 5 <= block_end:
            op = out[i]
            if op in (0xE8, 0xE9):
                rel = int.from_bytes(out[i + 1 : i + 5], "little")
                # Inno Setup encodes target as (abs_addr) when high byte matches 0x00 or 0xFF
                if (rel & 0xFF000000) in (0x00000000, 0xFF000000):
                    val = (rel - (addr + (i - block_start) + 5)) & 0xFFFFFFFF
                    if flip_high_byte:
                        # High byte sign-extension normalization used by Inno 5.3.9+
                        if val & 0x00800000:
                            val |= 0xFF000000
                        else:
                            val &= 0x00FFFFFF
                    out[i + 1 : i + 5] = val.to_bytes(4, "little")
                i += 5
            else:
                i += 1
        addr += block_end - block_start
    return bytes(out)
```

*(Note: tools like `innoextract` apply this filter automatically when extracting Inno Setup archives directly.)*

### Cryptographic Verification of Extracted Driver
After decoding `aicpciewifix_x64.sys`, integrity was confirmed with **two independent cryptographic checks**:
- **PE Header Checksum:** `0x0030a5fd` == `0x0030a5fd` (exact match)
- **Microsoft Authenticode PE SHA-256:** `558a289635fa0ad88bce4a6f9a0491f0f286778932abe5ac484db835ca384657` (exact match to the embedded Authenticode PKCS#7 signature)

All 6 binaries were then carved directly from the verified `.rdata` tables into `firmware/aic8800D80X2/`:
- `fmacfwbt_8800D80X2_pcie.bin` (453,224 B, MD5 `eeaa181d3ac2960b31bb7babc43e429a`)
- `fw_adid_8800d80x2_u05.bin` (1,816 B, MD5 `cdf8e2a582a88c765a47ca0538711390`)
- `fw_patch_8800d80x2_u05.bin` (7,696 B, MD5 `ff83e5d0db1b667110905f01385954b9`)
- `fw_patch_8800d80x2_u05_ext0.bin` (10,352 B, MD5 `865b2b84cb28fb8afb407607f6d875c4`)
- `fw_patch_8800d80x2_u05_ext1.bin` (18,864 B, MD5 `e85a8b3216f374dc2035ac37ca3f316a`)
- `fw_patch_table_8800d80x2_u05.bin` (1,088 B, MD5 `6c0797eef4cea89af7c062f9d9e492a3`)

---

## 3. Dual Wi-Fi + Bluetooth Bring-Up Fixes

Comparing `aicpciewifix_x64.sys` against the Linux SDK revealed several missing steps needed for reliable cold boot **and** hot-reload / resume on `PRODUCT_ID_AIC8800D80X2`:

1. **Enable USB-BT firmware path (`src/aic8800_fdrv/Makefile`, `rwnx_platform.c`, `aicwf_pcie.c`):**
   - Set `CONFIG_USB_BT = y` and `CONFIG_USE_BT = y` in `src/aic8800_fdrv/Makefile`.
   - Select `RWNX_8800D80X2_PCIE_FW_BT_NAME` (`fmacfwbt_8800D80X2_pcie.bin`) under `#ifdef CONFIG_USB_BT` in both `rwnx_platform_on()` (`rwnx_platform.c`) and `aicwf_resume_access()` (`aicwf_pcie.c`).
2. **Pre-init BT + Wi-Fi reset, mailbox clear, and shared-RAM tail zeroing (`rwnx_platform.c`, `aicwf_pcie.c`):**
   - Before calling `aicwf_bt_init()` on `PRODUCT_ID_AIC8800D80X2`, assert reset and clear pending mailbox interrupts:
     ```c
     writel(0xc0, rwnx_hw->pcidev->emb_sctl + 0x128);
     writel(0x20, rwnx_hw->pcidev->emb_sctl + 0x128);
     writel(0x07ff0000, rwnx_hw->pcidev->emb_mbox + 0x110);
     writel(0x07ff0000, rwnx_hw->pcidev->emb_mbox + 0x108);
     writel(0x0fff0000, rwnx_hw->pcidev->emb_mbox + 0x010);
     writel(0x0fff0000, rwnx_hw->pcidev->emb_mbox + 0x008);
     writel(0x0000003f, rwnx_hw->pcidev->emb_mbox + 0x210);
     writel(0x0000003f, rwnx_hw->pcidev->emb_mbox + 0x208);
     mdelay(2);
     ```
   - Zero the `emb_shrm` tail from `sizeof(struct ipc_shared_env_tag)` up to `0x57b8` after `patch_config_d80x2()`.
   - In `pcie_reset_firmware()`, zero `ipc_env->shared->fw_init_done` before pulsing reset and add `mdelay(2)` between `emb_sctl + 0x128` and `emb_sctl + 0x12c`.
3. **Cache bypass & reliable BT patch reload (`src/aic8800_fdrv/aicwf_bt_init.c`):**
   - Write `0x3` to `0x40100020` (cache bypass) immediately before uploading `fw_patch_8800d80x2_u05.bin` on `PRODUCT_ID_AIC8800D80X2` (matching Windows).
   - Unconditionally reload BT patches on `PRODUCT_ID_AIC8800D80X2` and reset local `bt_init_st = 0` before polling `BT_INIT_DONE_ADDR` (`0x40500150`) for `BT_INIT_DONE_BIT` (`1 << 16`).
4. **BlueZ USB driver (`src/aic_btusb/`):**
   - Configured for BlueZ (`CONFIG_BLUEDROID=0`, `MODULE_DEVICE_TABLE(usb, btusb_table)` matching `368b:8da1`).
   - Added `/etc/modprobe.d/aic8800d80x2-btusb.conf` (`softdep btusb pre: aic_btusb`) so `aic_btusb` binds before generic `btusb`.
5. **Log hygiene (`src/aic8800_fdrv/aicwf_pcie_api.c`):**
   - Downgraded noisy per-1 KB DMA transfer logging (`aic dma set`) to `LOGDEBUG`.

---

## 4. Root Cause & Fix of the Linux 6.8 A-MSDU RX Kernel Panic

### Symptom (captured from `/var/lib/systemd/pstore/`)
With the upstream default `CONFIG_RX_SKBLIST=y`, connecting to a 5 GHz Wi-Fi 6 AP worked briefly until the first aggregated A-MSDU RX frame arrived, causing an immediate kernel panic:

```text
amsdu but cnt=b,a8,0
UBSAN: array-index-out-of-bounds in net/core/skbuff.c
index 113 is out of range for type 'skb_frag_t [17]'
general protection fault in skb_release_data
```

### Root Cause
- The official Windows `fmacfwbt_8800D80X2_pcie.bin` firmware does **not** fragment RX A-MSDU frames across 2048-byte `sk_buff` chains (`hwvect.reserved = 0`, `mpdu_len = 0x0ba8 + 60 = 3044` bytes).
- When `CONFIG_RX_SKBLIST=y`, `rwnx_ipc_rxbuf_init(rwnx_hw, 2048)` only allocated 2048-byte RX buffers, so the PCIe DMA engine wrote 3044 bytes straight past `skb->end` into `skb_shared_info` (corrupting `nr_frags = 113` and crashing inside `skb_release_data()`!).

### Fix
1. **`src/aic8800_fdrv/Makefile`:** Disabled `CONFIG_RX_SKBLIST = n` and `CONFIG_RX_TASKLET = n`.
2. **`src/aic8800_fdrv/rwnx_mod_params.c`:** Fixed upstream parameter typo and allocated contiguous RX buffers sized to at least **12 KB**:
   ```c
   ret = rwnx_ipc_rxbuf_init(rwnx_hw, max_t(u32, (4 * (rwnx_hw->mod_params->amsdu_rx_max + 1) + 1) * 1024, 12288));
   ```
3. **`src/aic8800_fdrv/rwnx_irqs.c`:** Added `dma_sync_single_for_cpu(..., ipc_buf->size, ...)` and a strict bounds guard before `skb_put()`:
   ```c
   u32 rx_len = ((skb->data[1] << 8) | skb->data[0]) + 60;
   if (unlikely(rx_len > skb_tailroom(skb))) {
       AICWFDBG(LOGERROR, "rx_len %u > tailroom %u, dropping\n", rx_len, skb_tailroom(skb));
       dev_kfree_skb_any(skb);
   } else {
       skb_put(skb, rx_len);
       rwnx_rxdataind_aicwf(rwnx_hw, skb, (void *)rwnx_hw->pcidev->rx_priv);
   }
   ```
4. **`src/aic8800_fdrv/rwnx_rx.c`:** In the `#ifndef CONFIG_RX_SKBLIST` path of `rwnx_rxdata_process_amsdu()`:
   - Validated `sublen < 6 || skb->len < (sublen + 14)` and clamped `len_alligned <= skb->len`.
   - Added `if (unlikely(skb->len < pull_len))` guard before `is_amsdu` parsing.
   - Fixed `sub_skb` memory leak on `!rwnx_vif` and fixed the parent `skb` leak by calling `dev_kfree_skb_any(skb)` at the end of `rwnx_rxdata_process_amsdu()`.

---

## 5. Eliminating `Unexpected gfp: 0x4 (GFP_DMA32)` Warnings

### Symptom
Once RX `sk_buff`s were increased to 12 KB (> 2 pages), Linux 6.8's `__kmalloc_large_node()` logged repeated warnings:

```text
Unexpected gfp: 0x4 (GFP_DMA32). Fixing up to gfp: 0x82820 (GFP_ATOMIC|__GFP_NOWARN|__GFP_NOMEMALLOC). Fix your code!
Call Trace: kmalloc_fix_flags -> __kmalloc_large_node -> __netdev_alloc_skb -> rwnx_ipc_rxskb_alloc [aic8800D80_fdrv]
```

### Fix (`src/aic8800_fdrv/rwnx_utils.c`)
Changed `__dev_alloc_skb(skb_size, GFP_DMA32 | GFP_ATOMIC)` to `__dev_alloc_skb(skb_size, GFP_ATOMIC)`. The subsequent `dma_map_single()` call already bounces pages above 4 GB through SWIOTLB when required, and the existing check `if (buf->dma_addr > DMA_BIT_MASK(32))` enforces the 32-bit DMA constraint safely.

---

## 6. Linux Packaging, udev, Secure Boot & Permissions

- **Zero-CD udev rule (`config/70-aic8800-ugreen-cm960.rules`):**
  Uses `ENV{UDISKS_IGNORE}="1"` on `368b:5731` instead of invoking `eject` (which is unnecessary once `aic8800D80_fdrv` boots the BT firmware and can race with USB re-enumeration).
- **DKMS (`src/dkms.conf`):**
  Removed deprecated `REMAKE_INITRD="no"` directive; builds both `aic8800D80_fdrv` and `aic_btusb` cleanly for every installed kernel with headers (`/lib/modules/*/build`).
- **Secure Boot & restrictive umask (`install.sh`, `uninstall.sh`):**
  - Enforces `umask 022` and `chmod 644` on `/lib/modules/<kver>/modules.*` and `/lib/modules/<kver>/updates/dkms/aic*` so hardened systems (e.g., `umask 0007`) do not break non-root `modinfo`/`lspci`.
  - Handles `mokutil --test-key` returning exit code `1` when a key is already enrolled without tripping `set -euo pipefail`.
- **Suspend / Resume (`config/aic8800d80x2-sleep`):**
  Unloads `aic8800D80_fdrv` before sleep and reloads it on resume — verified live via hot-reload (`modprobe -r` → `modprobe`), which cleanly restores both `wlp3s0` and `hci0` (`368b:8da1`) in <3 ms.
