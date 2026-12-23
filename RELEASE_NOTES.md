# v6 — SukiSU Nova Fix for `淡漠临时root` (`v13.01-suki`)

## English

### What's Fixed
- Fixes SELinux `Enforcing` cut-off right after `insmod ksu.ko` via a zero-toybox `shell → su (u:r:ksu:s0)` coprocess relay (~2s activation).
- Fixes `am start` SELinux fd denial (`exec </dev/null >/dev/null 2>&1`) so SukiSU Nova opens automatically once root is ready.
- Adds 3-gate validated `select_nova_ksud()` (`com.sukisu.nova` APK `lib*.so` → `/data/adb/ksud` → bundled fallback `ksud_nova`) with live `uapi: 6` + `extension`/`manager` + `feature get su_compat` verification and byte-exact `cmp -s` sync.
- Keeps existing KernelSU modules enabled by default.
- **Note:** After a Hard Reboot + activating root via `df.r`, perform **1 Soft Reboot** inside SukiSU Nova to activate Zygisk Next / HMA-OSS / LSPosed / modules.

### Verification (SHA-256)
- **Original `v13.01-suki` APK (from `淡漠QWQ` on CoolApk):** `77c3d32cb7b24a104e2d8410253c6538aa249499ee375c66fc2099fd53f6d556`
- **Patched `classes.dex`:** `c868a1fc2f6beae65772ff481ff81df3fd17f2aa6e2677efb874635284a9a718`
- **`assets/rootstage.sh` (`rootstage_v6.sh`):** `63686966141981a04de6ae8244f2b0d36150b3dfac1b3363458632643293476c`
- **`assets/ksud_nova` (`manager-ci-14-ge85c7863`, `uapi: 6`):** `2cf244d8151f26b1ea222a0a08bfdf4e068d0e538e342a90608634031d480407`
- **Prebuilt `df_r_SukiSU_Nova_Fixed.apk`:** `c6bfac17d678d7e303a672256c9164be1db9341baeb0e6e9415edb677a8a61ce`

> **Notice:** Self-building from the official CoolApk APK via `patch_dfr.py` is recommended. The optional prebuilt APK is provided only for users without a PC and **will be removed immediately upon request from the original author (`淡漠QWQ`, https://www.coolapk.com/u/40384741)**.
>
> **GPL-3.0 Corresponding Source:** Bundled `ksud`/`ksu.ko` binaries originate from [SukiSU-Nova `e85c7863`](https://github.com/SukiSU-Nova/SukiSU-Nova/commit/e85c7863c22bdbb3f55b31995706c1c328f53e23), [SukiSU-Nova `ffb48375`](https://github.com/SukiSU-Nova/SukiSU-Nova/commit/ffb4837561e5a9d723b3199b130adf864da1b9d), and [KernelSU](https://github.com/tiann/KernelSU) under GNU GPL-3.0 (see `LICENSE` & `THIRD_PARTY.md`).

---

## Tiếng Việt

### Thay đổi chính
- Sửa lỗi SELinux `Enforcing` cắt ngang ngay sau `insmod ksu.ko` bằng cầu tiếp sức zero-toybox `shell → su (u:r:ksu:s0)` (kích root xong trong ~2 giây).
- Sửa lỗi SELinux chặn `am start` (`exec </dev/null >/dev/null 2>&1`) giúp tự động mở SukiSU Nova ngay khi root sẵn sàng.
- Thêm `select_nova_ksud()` kiểm tra sống qua 3 cổng (`lib*.so` trong APK SukiSU Nova → `/data/adb/ksud` → `ksud_nova` dự phòng), tự khớp `uapi: 6` + `extension`/`manager` + `feature get su_compat` và đồng bộ từng byte bằng `cmp -s`.
- Giữ nguyên trạng thái bật của các module KernelSU mặc định.
- **Lưu ý:** Sau khi Hard Reboot và kích root bằng `df.r`, cần bấm **Soft Reboot 1 lần** trong SukiSU Nova để kích hoạt Zygisk Next / HMA-OSS / LSPosed / module.

> **Thông báo bản quyền:** Khuyến khích tự vá từ APK gốc chính chủ của `淡漠QWQ` trên CoolApk bằng `patch_dfr.py`. File APK dựng sẵn tùy chọn chỉ dành cho người không có PC và **sẽ được gỡ ngay lập tức nếu tác giả gốc (`淡漠QWQ`, https://www.coolapk.com/u/40384741) yêu cầu**.
>
> **Tuân thủ GPL-3.0:** Các binary `ksud`/`ksu.ko` đi kèm có mã nguồn tương ứng tại [SukiSU-Nova `e85c7863`](https://github.com/SukiSU-Nova/SukiSU-Nova/commit/e85c7863c22bdbb3f55b31995706c1c328f53e23), [SukiSU-Nova `ffb48375`](https://github.com/SukiSU-Nova/SukiSU-Nova/commit/ffb4837561e5a9d723b3199b130adf864da1b9d) và [KernelSU](https://github.com/tiann/KernelSU) theo giấy phép GNU GPL-3.0 (xem `LICENSE` & `THIRD_PARTY.md`).
