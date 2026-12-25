# Third-Party Components, Credits & Licenses
# Thành phần bên thứ ba, Ghi công & Giấy phép

> **EN:** This Git repository contains **only open-source patch scripts and documentation** (`rootstage_v7.sh`, `patch_dfr.py`, `README.md`, `README.vi.md`). No closed-source APK or compiled binary is committed to Git. If an optional prebuilt APK is attached in GitHub Releases, all third-party components and corresponding upstream sources are listed below.
>
> **VI:** Repo Git này **chỉ chứa mã nguồn mở (script vá và tài liệu)**, không lưu file APK đóng nguồn hay binary biên dịch sẵn trong Git. Nếu có file APK dựng sẵn tùy chọn trong GitHub Releases, toàn bộ thành phần bên thứ ba và đúng nguồn gốc tương ứng được liệt kê dưới đây.

---

## 1. Original Application & Research / Ứng dụng gốc & Nghiên cứu

- **`淡漠临时root` (`v13.01-suki` / `df.r`)**
  - **Author / Tác giả:** `淡漠QWQ` (`danmo1857`)
  - **Official CoolApk Profile / Trang CoolApk chính chủ:** https://www.coolapk.com/u/40384741
  - **GitHub Research Repository / Kho nghiên cứu GitHub:** https://github.com/danmo1857/danmo-Z9-178-root
  - **License / Giấy phép:**
    - Research notes & base `rootstage.sh`: **MIT License** (`Copyright (c) 2026 danmo1857`).
    - Android App APK (`classes.dex`, resources, UI): Closed-source freeware published by `淡漠QWQ` on CoolApk (APK đóng nguồn miễn phí, không có giấy phép mã nguồn mở).
  - **Takedown Notice / Cam kết gỡ bỏ:** Any optional prebuilt APK in GitHub Releases is an unofficial community fix and **will be removed immediately upon request from `淡漠QWQ`** (*sẽ gỡ file APK ngay lập tức nếu tác giả gốc yêu cầu*).

---

## 2. SukiSU Nova & KernelSU (GNU GPL-3.0)

Corresponding Source links for binaries present in the optional prebuilt APK (Liên kết mã nguồn tương ứng theo GPL-3.0 cho các binary có trong APK dựng sẵn tùy chọn):

- **SukiSU Nova (`SukiSU-Nova/SukiSU-Nova`)**
  - **Repository:** https://github.com/SukiSU-Nova/SukiSU-Nova
  - **Exact commit for bundled fallback `ksud_nova` (`manager-ci-14-ge85c7863`, `uapi: 6`):**
    https://github.com/SukiSU-Nova/SukiSU-Nova/commit/e85c7863c22bdbb3f55b31995706c1c328f53e23
  - **Exact commit for `ksud_suki` / `ksu.ko` (`4.3.0-r2-34-gffb48375`, `uapi: 6`):**
    https://github.com/SukiSU-Nova/SukiSU-Nova/commit/ffb4837561e5a9d723b3199b130adf864da1b9d
  - **License:** **GNU General Public License v3.0 (GPL-3.0)** — see [`LICENSE`](LICENSE).
- **KernelSU (`tiann/KernelSU`)**
  - **Repository:** https://github.com/tiann/KernelSU
  - **License:** **GNU General Public License v3.0 (GPL-3.0)** — see [`LICENSE`](LICENSE).

---

## 3. Upstream Exploit & Loader Research / Chuỗi khai thác thượng nguồn

- **DirtyFrag (`CVE-2026-43284`):**
  - https://github.com/V4bel/dirtyfrag
  - https://github.com/mitschud/DirtyFrag
  - https://github.com/DONGDERS/DirtyFalg-vr
- **DFRoot (UMH-based root staging):**
  - https://github.com/diabl0w/DFRoot
