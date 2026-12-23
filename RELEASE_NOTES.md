# v6 — SukiSU Nova Fix for `淡漠临时root` (`v13.01-suki`)

## What's Fixed
- Fixes SELinux `Enforcing` cut-off right after `insmod ksu.ko` via a zero-toybox `shell → su (u:r:ksu:s0)` coprocess relay (~2s activation).
- Fixes `am start` SELinux fd denial (`exec </dev/null >/dev/null 2>&1`) so SukiSU Nova opens automatically once root is ready.
- Adds 3-gate validated `select_nova_ksud()` (`com.sukisu.nova` APK `lib*.so` → `/data/adb/ksud` → bundled fallback `ksud_nova`) with live `uapi: 6` + `extension`/`manager` + `feature get su_compat` verification and byte-exact `cmp -s` sync.
- Keeps existing KernelSU modules enabled by default.

## Verification (SHA-256)
- **Original `v13.01-suki` APK (from `淡漠QWQ` on CoolApk):** `77c3d32cb7b24a104e2d8410253c6538aa249499ee375c66fc2099fd53f6d556`
- **Patched `classes.dex`:** `c868a1fc2f6beae65772ff481ff81df3fd17f2aa6e2677efb874635284a9a718`
- **`assets/rootstage.sh` (`rootstage_v6.sh`):** `63686966141981a04de6ae8244f2b0d36150b3dfac1b3363458632643293476c`
- **`assets/ksud_nova` (`manager-ci-14-ge85c7863`, `uapi: 6`):** `2cf244d8151f26b1ea222a0a08bfdf4e068d0e538e342a90608634031d480407`
- **Prebuilt `df_r_SukiSU_Nova_Fixed.apk`:** `c6bfac17d678d7e303a672256c9164be1db9341baeb0e6e9415edb677a8a61ce`

> **Notice:** Self-building from the official CoolApk APK via `patch_dfr.py` is recommended. The attached prebuilt APK is provided only for convenience for users without a PC and **will be removed immediately if requested by the original author (`淡漠QWQ`, https://www.coolapk.com/u/40384741)**.
>
> **GPL-3.0 Compliance:** The attached APK bundles `ksud`/`ksu.ko` from [SukiSU-Nova](https://github.com/SukiSU-Nova/SukiSU-Nova) and [KernelSU](https://github.com/tiann/KernelSU) under GNU GPL-3.0 (see `LICENSE` and `THIRD_PARTY.md`).
