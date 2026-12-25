# dfr-sukisu-nova-patch

**Ngôn ngữ / Language:** [English](README.md) | **Tiếng Việt**

Bản vá cộng đồng (`v7`) cho **`淡漠临时root` (`v13.01-suki`)** nhằm sửa triệt để lỗi kích root tạm với **SukiSU Nova** và dọn sạch tác vụ nền thừa trên **iQOO Z9 CN (`V2361A`, Kernel `5.15.178`, OriginOS 5)**.

> [!IMPORTANT]
> **Thông báo bản quyền & Tác giả gốc**
> - Đây là **bản vá không chính thức từ cộng đồng** dựa trên `淡漠临时root` (`v13.01-suki`) của tác giả **`淡漠QWQ`** (CoolApk: https://www.coolapk.com/u/40384741 · GitHub: https://github.com/danmo1857/danmo-Z9-178-root).
> - Repo Git này **chỉ chứa 100% mã nguồn mở (script vá + tài liệu)** — không lưu bất kỳ file APK đóng nguồn hay binary biên dịch sẵn nào trong Git.
> - Khuyến khích tải APK gốc chính chủ từ `淡漠QWQ` trên CoolApk rồi tự vá bằng `patch_dfr.py`.
> - Nếu có file APK dựng sẵn tùy chọn trong **GitHub Releases** (dành cho người không có máy tính), **file APK sẽ được gỡ bỏ ngay lập tức khi tác giả gốc (`淡漠QWQ`) yêu cầu**.

---

## Các lỗi đã sửa (so với `v13.01-suki` gốc)

1. **SELinux `Enforcing` cắt ngang ngay sau `insmod ksu.ko`:**
   - Khi `ksu.ko` nạp vào nhân, `kernelsu_init()` bật lại `SELinux=Enforcing`, làm tiến trình `u:r:kernel:s0` mất quyền thực thi và không ghi được `ksu_ok` (app treo, không nhận ra đã root).
   - **Khắc phục:** Dựng cầu tiếp sức **zero-toybox** trước `insmod` (`setsid busybox setuidgid 2000 /system/bin/runcon u:r:shell:s0 /system/bin/sh` dùng thuần `mksh` coprocess `read -t 1` + `/system/bin/su` liên kết tĩnh) để chuyển sang `u:r:ksu:s0` hoàn tất đăng ký và ghi `ksu_ok` (~2 giây).
2. **Tự động mở SukiSU Nova sau khi kích root xong:**
   - Bộ mô tả file chuẩn (`0/1/2`) kế thừa nhãn `u:r:kernel:s0` khiến `system_server` từ chối lệnh `am start` (`avc: denied { use }`).
   - **Khắc phục:** Mở mới fd thuộc ngữ cảnh `u:r:ksu:s0` bằng `exec </dev/null >/dev/null 2>&1` ngay đầu nhánh `DFR_POST_INSMOD=1`, sau đó mở SukiSU Nova bằng `am start --user 0 -f 0x10000000`.
3. **Chọn `ksud` thông minh qua 3 cổng kiểm tra (`select_nova_ksud`) — không đè ngược khi nâng cấp SukiSU Nova:**
   - Thứ tự ưu tiên: `(1) /data/app/*/com.sukisu.nova-*/lib/arm64/lib*.so` (>1 MB) → `(2) /data/adb/ksud` → `(3) fallback assets/ksud_nova`.
   - Mọi ứng viên trên máy đều phải vượt đủ 3 cổng sống: ELF hợp lệ khớp đúng `uapi` của nhân (`uapi: 6`), hỗ trợ lệnh `extension` + `manager`, và gọi `feature get su_compat` vào nhân thành công (`rc=0`).
   - Đồng bộ `/data/adb/ksud` và `/data/adb/ksu/bin/ksud` chính xác từng byte bằng `cmp -s` (không cần script `post-fs-data.d` rời).
4. **Giữ nguyên module KernelSU đang bật:** Không tự động tạo file `disable` vô hiệu hóa các module sau khi kích root (chỉ tắt nếu người dùng chủ động tạo `$CE/disable_modules`).
5. **Vá tối giản `SigCheck` để tự ký lại APK (`classes.dex + 0x31f78`):** Chỉ sửa đúng 4 byte (`38 00 07 00` → `00 00 00 00`, `if-eqz v0, +7` → `nop; nop`) trong `df.root.SigCheck.verify()`, kèm kiểm tra khớp chính xác 8 byte gốc trước khi vá.
6. **Chống hao pin/RAM/flash & giữ cứng SELinux `Enforcing` (mới ở `v7`):**
   - **Tắt Job định kỳ 15 phút `AutoRootJobService` (`Job #77`, `classes.dex + 0x2d3e0`):** Vá đúng 4 byte (`38 00 48 00` → `29 00 48 00`, `if-eqz v0, +0x48` → `goto/16 +0x48`) trong `MainActivity.onCreate()` để app không tự đánh thức mỗi 15 phút (có cờ `--keep-periodic-job` trong `patch_dfr.py` nếu cần giữ).
   - **Fast-path trước `DFR_DETACHED` trong `rootstage_v7.sh`:** Khi root đã sẵn sàng trong lần boot hiện tại, khớp `mgr=` và có `ksud` hợp lệ → thoát đồng bộ ngay, không fork shell nền, không hạ SELinux sang `Permissive`, không xóa log cold-boot `/sdcard/Download/dfr-rootstage.log`, và không tự `force-stop`/mở lại SukiSU Nova.
   - **Loại bỏ vòng lặp `guard.sh` 24 giờ vô dụng:** Đã kiểm tra toàn bộ APK (`classes.dex`, `classes2.dex`, assets, `.so`) có `0` nơi đọc `guard.sh`/`guard.log`/`root_lost`; tự dọn sạch tiến trình `guard.sh` cũ & `Job #77` (tránh tích lũy 50+ tiến trình trùng sau các lần Soft Reboot).
   - **Chặn giải nén lặp `16.4 MB` ra flash:** `_extract()` chỉ giải nén `ksud_suki`/`ksud_nova`/`ksu.ko` khi thiếu file, không phải ELF hoặc APK mới hơn, đồng thời chỉnh chủ sở hữu về UID:GID của app để hết cảnh báo `installd`.
   - **Chỉ mở SukiSU Nova đúng 1 lần sau khi nạp nhân:** `launch_sukisu_nova` chỉ chạy khi vừa nạp xong `ksu.ko` (`DFR_POST_INSMOD=1` / `_JUST_LOADED=1`).

---

## Điều kiện hoạt động & Lưu ý bắt buộc

- **Môi trường đã kiểm chứng:** iQOO Z9 CN (`V2361A`), Kernel `5.15.178-g74d0068f20c8-dirty`, OriginOS 5, SukiSU Nova `v3.0.0-r1` (`uapi: 6`).
- **Bắt buộc Soft Reboot để chạy Zygisk / Module:** Sau khi Hard Reboot và kích root bằng `df.r`, bạn **phải bấm Soft Reboot 1 lần** trong SukiSU Nova để `Zygisk Next`, `HMA-OSS`, `LSPosed` và các module hoạt động.
- **Phụ thuộc `busybox`:** Cầu tiếp sức `shell → ksu` cần có `/data/adb/ksu/bin/busybox` (hoặc `/data/adb/magisk/busybox`) do SukiSU Nova tạo sẵn. Nếu xóa trắng hoàn toàn `/data/adb/ksu/`, script sẽ lùi về nhánh cũ.
- **Khi SukiSU Nova đổi `uapi` trong tương lai:** Nếu bản SukiSU Nova mới nâng lên `uapi: 7`, `select_nova_ksud()` sẽ tự từ chối binary lệch UAPI và lùi an toàn về bản `uapi: 6` cho tới khi có `ksu.ko` tương ứng.

---

## Hướng dẫn tự vá APK (Khuyên dùng — Tự kiểm chứng 100%)

### Yêu cầu
- Python 3.8+ (chỉ dùng thư viện chuẩn, không cần `pip install`)
- Android SDK `zipalign` & `apksigner` + JDK `keytool` (hỗ trợ Linux, macOS, Windows)
- File APK gốc `淡漠临时root` (`v13.01-suki`) chưa chỉnh sửa tải từ `淡漠QWQ` trên CoolApk

### Lệnh tạo APK
```bash
# Cách A: Truyền thẳng file APK SukiSU Nova (script tự rút file lib*.so >1MB làm bản dự phòng)
python3 patch_dfr.py \
  --input /duong/dan/df_r_v13.01_suki_original.apk \
  --sukisu-nova-apk /duong/dan/SukiSU_Nova_v3.0.0-r1.apk \
  --output df_r_SukiSU_Nova_Fixed_v7.apk

# Cách B: Không nhúng bản dự phòng (dùng trực tiếp ksud từ SukiSU Nova đã cài trên máy)
python3 patch_dfr.py \
  --input /duong/dan/df_r_v13.01_suki_original.apk \
  --output df_r_SukiSU_Nova_Fixed_v7.apk

# Tuỳ chọn: thêm --keep-periodic-job nếu muốn giữ lại Job định kỳ 15 phút (#77) của bản gốc
```

---

## Bảng mã SHA-256 đối chiếu

Khi chạy `patch_dfr.py` trên APK gốc `v13.01-suki`, các file `classes.dex`, `assets/rootstage.sh` và `assets/ksud_nova` bên trong sẽ khớp **từng byte** với bảng dưới (chỉ khác chữ ký keystore bên ngoài):

| Thành phần | Dung lượng (bytes) | SHA-256 |
|---|---:|---|
| APK gốc `淡漠临时root v13.01-suki` | `49658814` | `77c3d32cb7b24a104e2d8410253c6538aa249499ee375c66fc2099fd53f6d556` |
| `classes.dex` gốc | `210256` | `d4b96a5fee0993114e27d94a629b6561f966bd62dd7782fc2e07171dff3dfd80` |
| `classes.dex` sau khi vá (`0x31f78` SigCheck + `0x2d3e0` bỏ Job #77) | `210256` | `39b1d27896faa4ebcf31796407b93bd4583fa95cb6087d41be4017c44d12e1d4` |
| `rootstage_v7.sh` (`assets/rootstage.sh`) | `26253` | `43e3a52a158556e555db34f6e57dcc4f48dc4e22bdbce055cf4974a06d0c5536` |
| `ksud_nova` dự phòng (`manager-ci-14-ge85c7863`, `uapi: 6`) | `7049680` | `2cf244d8151f26b1ea222a0a08bfdf4e068d0e538e342a90608634031d480407` |
| APK dựng sẵn tùy chọn `df_r_SukiSU_Nova_Fixed_v7.apk` (v7) | `55081147` | `40663635feac9bbd349a1e27ad2e3d8ea0374c9bdbc99e82ca541e72e4866b7c` |

---

## Ghi công, Giấy phép & Miễn trừ trách nhiệm

- Xem [`THIRD_PARTY.md`](THIRD_PARTY.md) để biết đầy đủ nguồn thượng nguồn và đúng link commit GPL-3.0 (`淡漠QWQ` / `danmo1857`, `SukiSU-Nova`, `KernelSU`, `DirtyFrag`, `DFRoot`).
- **Giấy phép:** Phát hành theo **GNU GPL-3.0** ([`LICENSE`](LICENSE)) nhằm đáp ứng nghĩa vụ GPL-3.0 nếu bản Releases tùy chọn đính kèm binary `SukiSU-Nova` / `KernelSU`. Phần kế thừa từ `danmo1857/danmo-Z9-178-root` giữ nguyên `Copyright (c) 2026 danmo1857` (MIT).
- **Miễn trừ trách nhiệm:** Chỉ dành cho thiết bị cá nhân của chính bạn và mục đích nghiên cứu bảo mật. Khai thác bộ nhớ nhân luôn tiềm ẩn rủi ro treo/khởi động lại hoặc mất dữ liệu — hãy sao lưu dữ liệu quan trọng trước khi dùng.
