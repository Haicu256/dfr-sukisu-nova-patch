# Third-Party Components, Credits & Licenses

This repository contains **only open-source patch scripts and documentation** (`rootstage_v6.sh`, `patch_dfr.py`, `README.md`). It does **not** store any closed-source APK or compiled binary in the Git history.

If an optional prebuilt APK is attached in GitHub Releases, that APK contains third-party components whose licenses and upstream sources are listed below.

## 1. Original Application & Research

- **淡漠临时root (`v13.01-suki` / `df.r`)**
  - **Author:** `淡漠QWQ` (`danmo1857`)
  - **Official CoolApk Profile:** https://www.coolapk.com/u/40384741
  - **GitHub Research Repository:** https://github.com/danmo1857/danmo-Z9-178-root
  - **License:**
    - Research notes & `rootstage.sh` base script: **MIT License** (`Copyright (c) 2026 danmo1857`)
    - Android App APK (`classes.dex`, resources, UI): Closed-source freeware published by `淡漠QWQ` on CoolApk (no open-source license granted).
  - **Takedown Notice:** Any optional prebuilt APK in GitHub Releases is provided solely as an unofficial community fix and **will be removed immediately upon request from the original author (`淡漠QWQ`)**.

## 2. KernelSU & SukiSU Nova (GPL-3.0)

- **SukiSU Nova** (bundled `ksud` fallback `manager-ci-14-ge85c7863 (uapi: 6)` & `ksu.ko` / `ksud_suki` `4.3.0-r2-34-gffb48375 (uapi: 6)`)
  - **Source Repository:** https://github.com/SukiSU-Nova/SukiSU-Nova
  - **License:** **GNU General Public License v3.0 (GPL-3.0)** — see [`LICENSE`](LICENSE).
- **KernelSU**
  - **Source Repository:** https://github.com/tiann/KernelSU
  - **License:** **GNU General Public License v3.0 (GPL-3.0)** — see [`LICENSE`](LICENSE).

## 3. Upstream Exploit & Loader Research

- **DirtyFrag (`CVE-2026-43284`):**
  - https://github.com/V4bel/dirtyfrag
  - https://github.com/mitschud/DirtyFrag
  - https://github.com/DONGDERS/DirtyFalg-vr
- **DFRoot (UMH-based root staging):**
  - https://github.com/diabl0w/DFRoot
