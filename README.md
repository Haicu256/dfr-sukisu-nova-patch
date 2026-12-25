# dfr-sukisu-nova-patch

**Language / Ngôn ngữ:** **English** | [Tiếng Việt](README.vi.md)

Community patch (`v7`) for **`淡漠临时root` (`v13.01-suki`)** that fixes temporary root activation with **SukiSU Nova** and eliminates background CPU/RAM/flash overhead on **iQOO Z9 CN (`V2361A`, Kernel `5.15.178`, OriginOS 5)**.

> [!IMPORTANT]
> **Original Author & DMCA Notice**
> - This is an **unofficial community patch** based on `淡漠临时root` (`v13.01-suki`) by **`淡漠QWQ`** (CoolApk: https://www.coolapk.com/u/40384741 · GitHub: https://github.com/danmo1857/danmo-Z9-178-root).
> - This Git repository contains **100% open-source patch scripts and documentation only** — no closed-source APK or compiled binary is stored in Git.
> - Self-patching the official APK downloaded directly from `淡漠QWQ` on CoolApk via `patch_dfr.py` is strongly recommended.
> - Any optional prebuilt APK attached under **GitHub Releases** (for users without a PC) **will be removed immediately upon request from the original author (`淡漠QWQ`)**.

---

## Problems Fixed (vs. Stock `v13.01-suki`)

1. **SELinux `Enforcing` cut-off immediately after `insmod ksu.ko`:**
   - Inside `kernelsu_init()`, `ksu.ko` flips SELinux back to `Enforcing`, causing the running `u:r:kernel:s0` process to lose permission to execute helpers or write `ksu_ok` (the UI hangs waiting for root).
   - **Fix:** Spawns a **zero-toybox** relay before `insmod` (`setsid busybox setuidgid 2000 /system/bin/runcon u:r:shell:s0 /system/bin/sh` using pure `mksh` coprocess `read -t 1` + statically linked `/system/bin/su`), re-executing `dsh` in `u:r:ksu:s0` (~2 seconds end-to-end).
2. **Auto-launching SukiSU Nova after root succeeds:**
   - Standard descriptors (`0/1/2`) inherited the `u:r:kernel:s0` context, causing `system_server` to reject `am start` with `avc: denied { use }`.
   - **Fix:** Re-opens clean `u:r:ksu:s0` descriptors via `exec </dev/null >/dev/null 2>&1` at entry of `DFR_POST_INSMOD=1` and launches SukiSU Nova with `am start --user 0 -f 0x10000000`.
3. **3-gate validated `ksud` selection (`select_nova_ksud`) — prevents downgrading future SukiSU Nova updates:**
   - Priority order: `(1) /data/app/*/com.sukisu.nova-*/lib/arm64/lib*.so` (>1 MB) → `(2) /data/adb/ksud` → `(3) fallback assets/ksud_nova`.
   - Every on-device candidate must pass 3 live checks: valid ELF matching the kernel's `uapi` (`uapi: 6`), `extension` + `manager` subcommands supported, and live kernel call `feature get su_compat` returning `0`.
   - Syncs `/data/adb/ksud` and `/data/adb/ksu/bin/ksud` byte-for-byte via `cmp -s` (no external `post-fs-data.d` sync script needed).
4. **Keeps KernelSU modules enabled by default:** No longer creates `disable` files for installed modules on activation (only disables them if `$CE/disable_modules` is manually created).
5. **Minimal `SigCheck` bypass for self-signing (`classes.dex + 0x31f78`):** Patches exactly 4 bytes (`38 00 07 00` → `00 00 00 00`, `if-eqz v0, +7` → `nop; nop`) inside `df.root.SigCheck.verify()`, with strict byte-match verification before patching.
6. **Zero background bloat & SELinux hardening (new in `v7`):**
   - **Disables 15-minute periodic `AutoRootJobService` (`Job #77`, `classes.dex + 0x2d3e0`):** Patches 4 bytes (`38 00 48 00` → `29 00 48 00`, `if-eqz v0, +0x48` → `goto/16 +0x48`) inside `MainActivity.onCreate()` so the app stops waking every 15 minutes (pass `--keep-periodic-job` to `patch_dfr.py` if you rely on the 15-min cold-boot retry).
   - **Pre-detach fast-path in `rootstage_v7.sh`:** When root is already active in the current boot with matching `mgr=` and valid ELF `ksud`, returns synchronously without forking a background shell, without dropping SELinux to `Permissive`, without overwriting `/sdcard/Download/dfr-rootstage.log`, and without `force-stop`/relaunching SukiSU Nova.
   - **Removes redundant 24h `guard.sh` loop:** Verified `0` references to `guard.sh` / `guard.log` / `root_lost` across the entire APK (`classes.dex`, `classes2.dex`, assets, `.so`); cleans up legacy `guard.sh` processes & `Job #77` automatically (previously accumulated 50+ duplicate shell processes after Soft Reboots).
   - **No redundant 16.4 MB flash rewrites:** `_extract()` only extracts `ksud_suki`/`ksud_nova`/`ksu.ko` when missing, non-ELF, or older than `base.apk`, and aligns ownership to the app UID:GID to eliminate `installd` GID warnings.
   - **One-shot `launch_sukisu_nova`:** Only auto-opens SukiSU Nova right after a fresh kernel load (`DFR_POST_INSMOD=1` / `_JUST_LOADED=1`).

---

## Requirements & Important Notes

- **Tested Environment:** iQOO Z9 CN (`V2361A`), Kernel `5.15.178-g74d0068f20c8-dirty`, OriginOS 5, SukiSU Nova `v3.0.0-r1` (`uapi: 6`).
- **Mandatory Soft Reboot for Zygisk / Modules:** After a Hard Reboot and activating root via `df.r`, **you MUST perform 1 Soft Reboot inside SukiSU Nova** before Zygisk Next, HMA-OSS, LSPosed, or modules become active.
- **`busybox` Dependency:** The `shell → ksu` relay requires `/data/adb/ksu/bin/busybox` (or `/data/adb/magisk/busybox`), which SukiSU Nova creates on initial setup. On a completely wiped `/data/adb/ksu/`, the script falls back to the legacy path.
- **Future `uapi` Changes:** If a future SukiSU Nova update changes kernel UAPI (e.g. `uapi: 7`), `select_nova_ksud()` safely rejects the mismatched binary and falls back to `uapi: 6`, until a matching `ksu.ko` is updated.

---

## Self-Build Guide (Recommended — 100% Verifiable)

### Prerequisites
- Python 3.8+ (standard library only, no `pip install`)
- Android SDK `zipalign` & `apksigner` + JDK `keytool` (Linux, macOS, or Windows)
- Unmodified `淡漠临时root` (`v13.01-suki`) APK from `淡漠QWQ` on CoolApk

### Build Command
```bash
# Option A: Pass the SukiSU Nova APK directly (auto-extracts its obfuscated lib*.so as offline fallback)
python3 patch_dfr.py \
  --input /path/to/df_r_v13.01_suki_original.apk \
  --sukisu-nova-apk /path/to/SukiSU_Nova_v3.0.0-r1.apk \
  --output df_r_SukiSU_Nova_Fixed_v7.apk

# Option B: Without offline fallback (uses SukiSU Nova installed on the device at runtime)
python3 patch_dfr.py \
  --input /path/to/df_r_v13.01_suki_original.apk \
  --output df_r_SukiSU_Nova_Fixed_v7.apk

# Optional: add --keep-periodic-job to retain the upstream 15-minute Job #77
```

---

## Verification Hashes (SHA-256)

When running `patch_dfr.py` on the unmodified `v13.01-suki` APK, `classes.dex`, `assets/rootstage.sh`, and `assets/ksud_nova` will match these exact SHA-256 hashes byte-for-byte (only the outer APK signature differs because each user signs with their own keystore):

| Artifact | Size (bytes) | SHA-256 |
|---|---:|---|
| Original `淡漠临时root v13.01-suki` APK | `49658814` | `77c3d32cb7b24a104e2d8410253c6538aa249499ee375c66fc2099fd53f6d556` |
| Original `classes.dex` | `210256` | `d4b96a5fee0993114e27d94a629b6561f966bd62dd7782fc2e07171dff3dfd80` |
| Patched `classes.dex` (`0x31f78` SigCheck + `0x2d3e0` Job #77 skip) | `210256` | `39b1d27896faa4ebcf31796407b93bd4583fa95cb6087d41be4017c44d12e1d4` |
| `rootstage_v7.sh` (`assets/rootstage.sh`) | `26253` | `43e3a52a158556e555db34f6e57dcc4f48dc4e22bdbce055cf4974a06d0c5536` |
| Fallback `ksud_nova` (`manager-ci-14-ge85c7863`, `uapi: 6`) | `7049680` | `2cf244d8151f26b1ea222a0a08bfdf4e068d0e538e342a90608634031d480407` |
| Optional Prebuilt `df_r_SukiSU_Nova_Fixed_v7.apk` (v7) | `55081147` | `40663635feac9bbd349a1e27ad2e3d8ea0374c9bdbc99e82ca541e72e4866b7c` |

---

## Credits, License & Disclaimer

- See [`THIRD_PARTY.md`](THIRD_PARTY.md) for complete upstream attribution and exact GPL-3.0 source commits (`淡漠QWQ` / `danmo1857`, `SukiSU-Nova`, `KernelSU`, `DirtyFrag`, `DFRoot`).
- **License:** Distributed under **GNU GPL-3.0** ([`LICENSE`](LICENSE)) to satisfy GPL-3.0 obligations when optional prebuilt Releases include `SukiSU-Nova` / `KernelSU` binaries. Portions derived from `danmo1857/danmo-Z9-178-root` retain `Copyright (c) 2026 danmo1857` (MIT).
- **Disclaimer:** For personally owned devices and security research only. Kernel memory exploitation carries inherent risk of kernel panic or data loss — back up important data before use.
