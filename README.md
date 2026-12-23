# dfr-sukisu-nova-patch

Community patch (`v6`) for **`淡漠临时root` (`v13.01-suki`)** to fix temporary root activation with **SukiSU Nova** on **iQOO Z9 CN (`V2361A`, Kernel `5.15.178`, OriginOS 5)**.

> [!IMPORTANT]
> **Original Author & DMCA Notice / Thông báo bản quyền**
> - This repository is an **unofficial community patch** based on `淡漠临时root` (`v13.01-suki`) by **`淡漠QWQ`** (CoolApk: https://www.coolapk.com/u/40384741 · GitHub: https://github.com/danmo1857/danmo-Z9-178-root).
> - The Git repository contains **100% open-source scripts and docs only** — no closed-source APK or compiled binary is committed to Git.
> - Users are strongly encouraged to download the official original APK from `淡漠QWQ` on CoolApk and self-patch it with `patch_dfr.py`.
> - If an optional prebuilt APK is attached under **GitHub Releases** for users without a PC, **it will be removed immediately upon request from the original author (`淡漠QWQ`)**.

---

## Problems Fixed (So với `v13.01-suki` gốc)

1. **SELinux Enforcing cắt ngang sau `insmod ksu.ko`:**
   - Ngay khi `ksu.ko` nạp vào nhân, `kernelsu_init()` bật lại `SELinux=Enforcing`, khiến tiến trình `u:r:kernel:s0` mất quyền thực thi và không ghi được `ksu_ok` (app treo không nhận ra đã root).
   - **Fix:** Khởi chạy cầu tiếp sức **zero-toybox** (`mksh` coprocess `read -t 1` + `setuidgid 2000` + `runcon u:r:shell:s0` → `/system/bin/su`) trước `insmod` để chuyển sang `u:r:ksu:s0` hoàn tất đăng ký và ghi `ksu_ok` (mất ~2 giây).
2. **Tự động mở SukiSU Nova sau khi root xong:**
   - Trong `u:r:ksu:s0`, fd `0/1/2` kế thừa nhãn `u:r:kernel:s0` khiến `am start` bị `system_server` từ chối (`avc: denied { use }`).
   - **Fix:** Thêm `exec </dev/null >/dev/null 2>&1` ngay đầu nhánh `DFR_POST_INSMOD=1` và gọi `am start --user 0 -f 0x10000000`.
3. **Chọn `ksud` thông minh (3 cổng kiểm tra, tránh đè ngược khi update SukiSU Nova):**
   - `select_nova_ksud()` ưu tiên: `(1) /data/app/*/com.sukisu.nova-*/lib/arm64/lib*.so` (>1 MB) → `(2) /data/adb/ksud` → `(3) fallback assets/ksud_nova`.
   - Mọi ứng viên trên máy đều phải qua đủ 3 cổng: ELF hợp lệ khớp đúng `uapi` của nhân (`uapi: 6`), có lệnh `extension` + `manager`, và gọi `feature get su_compat` vào nhân thành công (`rc=0`).
   - Đồng bộ `/data/adb/ksud` và `/data/adb/ksu/bin/ksud` bằng `cmp -s` (chính xác từng byte), không cần script `post-fs-data.d` rời.
4. **Giữ nguyên các module KernelSU đang bật:** Không tự động tạo file `disable` cho các module sau mỗi lần kích root (chỉ tắt nếu người dùng chủ động tạo `$CE/disable_modules`).
5. **Bỏ chặn chữ ký để tự ký lại APK (`classes.dex` + `0x31f78`):** Vá đúng 4 byte `38 00 07 00` (`if-eqz v0, +7`) → `00 00 00 00` (`nop; nop`) trong `df.root.SigCheck.verify()`.

---

## Self-Build Guide (Khuyên dùng — 100% tự kiểm chứng)

### Requirements
- Python 3.8+ (no `pip install` required)
- Android SDK `zipalign` & `apksigner` + JDK `keytool` (for signing)
- Unmodified `淡漠临时root` (`v13.01-suki`) APK from `淡漠QWQ` on CoolApk

### Build Command
```bash
python3 patch_dfr.py \
  --input /path/to/df_r_v13.01_suki_original.apk \
  --ksud-nova /path/to/ksud_nova \
  --output df_r_SukiSU_Nova_Fixed.apk
```

> `--ksud-nova` is optional (used only as an offline fallback if neither SukiSU Nova's installed APK nor `/data/adb/ksud` passes the 3-gate probe).

---

## Verification Hashes (SHA-256)

Anyone running `patch_dfr.py` on the unmodified `v13.01-suki` APK can verify that `classes.dex` and `assets/rootstage.sh` match byte-for-byte with the optional prebuilt APK in Releases (only the signing certificate in `META-INF/` / APK Signature Block differs):

| Artifact | Size (bytes) | SHA-256 |
|---|---:|---|
| Original `淡漠临时root v13.01-suki` APK | `49658814` | `77c3d32cb7b24a104e2d8410253c6538aa249499ee375c66fc2099fd53f6d556` |
| Original `classes.dex` | `210256` | `d4b96a5fee0993114e27d94a629b6561f966bd62dd7782fc2e07171dff3dfd80` |
| Patched `classes.dex` (`0x31f78` 4-byte patch) | `210256` | `c868a1fc2f6beae65772ff481ff81df3fd17f2aa6e2677efb874635284a9a718` |
| `rootstage_v6.sh` (`assets/rootstage.sh`) | `28496` | `63686966141981a04de6ae8244f2b0d36150b3dfac1b3363458632643293476c` |
| Fallback `ksud_nova` (`manager-ci-14-ge85c7863`, `uapi: 6`) | `7049680` | `2cf244d8151f26b1ea222a0a08bfdf4e068d0e538e342a90608634031d480407` |
| Optional Prebuilt `df_r_SukiSU_Nova_Fixed.apk` (v6) | `55015611` | `c6bfac17d678d7e303a672256c9164be1db9341baeb0e6e9415edb677a8a61ce` |

---

## Credits, Licenses & Disclaimer

- See [`THIRD_PARTY.md`](THIRD_PARTY.md) for full upstream attribution (`淡漠QWQ` / `danmo1857`, `SukiSU-Nova`, `KernelSU`, `DirtyFrag`, `DFRoot`).
- **License:** Distributed under **GNU GPL-3.0** ([`LICENSE`](LICENSE)) to satisfy GPL-3.0 requirements when optional prebuilt Releases include `SukiSU-Nova` / `KernelSU` binaries. Portions derived from `danmo1857/danmo-Z9-178-root` remain `Copyright (c) 2026 danmo1857` (MIT).
- **Disclaimer:** For personal owned devices and security research only. Kernel memory exploitation carries inherent risks (kernel panic / data loss). Back up important data before use.
