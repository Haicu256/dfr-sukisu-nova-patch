# v7 — Zero-Bloat & SELinux-Safe SukiSU Nova Fix for `淡漠临时root` (`v13.01-suki`)

## English

### What's New in v7 (on top of v6)
- **Disables 15-minute periodic `AutoRootJobService` (`Job #77`):** 4-byte patch in `MainActivity.onCreate()` (`classes.dex + 0x2d3e0`: `if-eqz v0, +0x48` → `goto/16 +0x48`), stopping repeated background wakeups (opt-out via `patch_dfr.py --keep-periodic-job`).
- **Pre-detach fast-path in `rootstage_v7.sh`:** When root is already active in the current boot, `ksu_ok` matches the selected manager, and `ksud` is valid ELF, `dsh` exits synchronously without forking a background shell, **never drops SELinux to `Permissive`**, never truncates `/sdcard/Download/dfr-rootstage.log`, and never re-launches SukiSU Nova.
- **Removes redundant 24h `guard.sh` loop:** Verified `0` readers of `guard.sh`/`guard.log`/`root_lost` across the entire APK; automatically cleans up legacy `guard.sh` processes and `Job #77` (fixes 50+ duplicate shell accumulation after Soft Reboots).
- **Eliminates redundant 16.4 MB flash rewrites:** `_extract()` only extracts `ksud_suki` / `ksud_nova` / `ksu.ko` when missing, non-ELF, or older than `base.apk`, and fixes UID:GID ownership to stop `installd` GID warnings.
- **One-shot `launch_sukisu_nova`:** Only opens SukiSU Nova immediately after a fresh kernel load (`DFR_POST_INSMOD=1` / `_JUST_LOADED=1`).
- **Cold-boot verified on `V2361A` (iQOO Z9 CN, OriginOS 5, SukiSU Nova `v3.0.0-r1`):** Full cold-boot Temp Root activation in **5s**, `SELinux=Enforcing`, `0` `guard.sh` processes, `0` `Job #77`.

### Included from v6
- Zero-toybox `shell → su (u:r:ksu:s0)` relay to survive `ksu.ko` SELinux `Enforcing` reload.
- 3-gate validated `select_nova_ksud()` (`uapi: 6` + `extension`/`manager` + live `feature get su_compat`) with `cmp -s` sync.
- Keeps existing KernelSU modules enabled by default.
- **Note:** After a Hard Reboot + activating root via `df.r`, perform **1 Soft Reboot** inside SukiSU Nova to activate Zygisk Next / HMA-OSS / LSPosed / modules.

### Verification (SHA-256)
- **Original `v13.01-suki` APK (from `淡漠QWQ` on CoolApk):** `77c3d32cb7b24a104e2d8410253c6538aa249499ee375c66fc2099fd53f6d556`
- **Patched `classes.dex` (`0x31f78` + `0x2d3e0`):** `39b1d27896faa4ebcf31796407b93bd4583fa95cb6087d41be4017c44d12e1d4`
- **`assets/rootstage.sh` (`rootstage_v7.sh`):** `43e3a52a158556e555db34f6e57dcc4f48dc4e22bdbce055cf4974a06d0c5536`
- **`assets/ksud_nova` (`manager-ci-14-ge85c7863`, `uapi: 6`):** `2cf244d8151f26b1ea222a0a08bfdf4e068d0e538e342a90608634031d480407`
- **Prebuilt `df_r_SukiSU_Nova_Fixed_v7.apk` (`55,081,147` B):** `40663635feac9bbd349a1e27ad2e3d8ea0374c9bdbc99e82ca541e72e4866b7c`

> **Notice:** Self-building from the official CoolApk APK via `patch_dfr.py` is recommended. The optional prebuilt APK is provided only for users without a PC and **will be removed immediately upon request from the original author (`淡漠QWQ`, https://www.coolapk.com/u/40384741)**.
>
> **GPL-3.0 Corresponding Source:** Bundled `ksud`/`ksu.ko` binaries originate from [SukiSU-Nova `e85c7863`](https://github.com/SukiSU-Nova/SukiSU-Nova/commit/e85c7863c22bdbb3f55b31995706c1c328f53e23), [SukiSU-Nova `ffb48375`](https://github.com/SukiSU-Nova/SukiSU-Nova/commit/ffb4837561e5a9d723b3199b130adf864da1b9d), and [KernelSU](https://github.com/tiann/KernelSU) under GNU GPL-3.0 (see `LICENSE` & `THIRD_PARTY.md`).

---

## Tiếng Việt

### Thay đổi mới ở v7 (kế thừa toàn bộ v6)
- **Tắt Job định kỳ 15 phút `AutoRootJobService` (`Job #77`):** Vá đúng 4 byte trong `MainActivity.onCreate()` (`classes.dex + 0x2d3e0`: `if-eqz v0, +0x48` → `goto/16 +0x48`), chấm dứt việc app tự thức dậy mỗi 15 phút (có cờ `--keep-periodic-job` nếu muốn giữ).
- **Fast-path trước `DFR_DETACHED` trong `rootstage_v7.sh`:** Khi root đã kích trong lần boot hiện tại, khớp `mgr=` và có `ksud` hợp lệ → thoát đồng bộ ngay, **giữ nguyên `SELinux=Enforcing`** (không hạ `Permissive`), không xóa log cold-boot `/sdcard/Download/dfr-rootstage.log`, và không tự `force-stop`/mở lại SukiSU Nova.
- **Loại bỏ vòng lặp `guard.sh` 24 giờ vô dụng:** Đã xác minh `0` nơi nào trong APK đọc `guard.sh`/`guard.log`/`root_lost`; tự động dọn sạch tiến trình `guard.sh` cũ và hủy `Job #77` (tránh phình 50+ tiến trình thừa sau nhiều lần Soft Reboot).
- **Chặn ghi lặp `16.4 MB` ra flash:** `_extract()` chỉ giải nén `ksud_suki`/`ksud_nova`/`ksu.ko` khi thiếu file, sai ELF hoặc APK mới hơn, đồng thời gán đúng chủ sở hữu UID:GID của app để hết cảnh báo `installd`.
- **Chỉ tự mở SukiSU Nova 1 lần sau khi nạp nhân:** `launch_sukisu_nova` chỉ chạy khi vừa nạp xong `ksu.ko` (`DFR_POST_INSMOD=1` / `_JUST_LOADED=1`).
- **Đã test khởi động lạnh thực tế trên `V2361A` (iQOO Z9 CN, OriginOS 5, SukiSU Nova `v3.0.0-r1`):** Kích Temp Root xong trong **5 giây**, `SELinux=Enforcing`, `0` tiến trình `guard.sh`, `0` `Job #77`.

> **Thông báo bản quyền:** Khuyến khích tự vá từ APK gốc chính chủ của `淡漠QWQ` trên CoolApk bằng `patch_dfr.py`. File APK dựng sẵn tùy chọn chỉ dành cho người không có PC và **sẽ được gỡ ngay lập tức nếu tác giả gốc (`淡漠QWQ`, https://www.coolapk.com/u/40384741) yêu cầu**.
>
> **Tuân thủ GPL-3.0:** Các binary `ksud`/`ksu.ko` đi kèm có mã nguồn tương ứng tại [SukiSU-Nova `e85c7863`](https://github.com/SukiSU-Nova/SukiSU-Nova/commit/e85c7863c22bdbb3f55b31995706c1c328f53e23), [SukiSU-Nova `ffb48375`](https://github.com/SukiSU-Nova/SukiSU-Nova/commit/ffb4837561e5a9d723b3199b130adf864da1b9d) và [KernelSU](https://github.com/tiann/KernelSU) theo giấy phép GNU GPL-3.0 (xem `LICENSE` & `THIRD_PARTY.md`).
