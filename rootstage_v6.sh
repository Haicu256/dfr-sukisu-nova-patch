#!/system/bin/sh
# 淡漠临时root —— root 阶段脚本（v13.01-suki：SukiSU 适配版）
#
# 语义基线 = 上游 v13.01（v8.9 实测拿到真 root 的那条链），本版只做「管理器血统」相关加固：
#   ① 管理器包名不再写死 com.sevenk.core：
#      先读 App「选择管理器」写入的 shared_prefs/dsh_mgr.xml 里的 pkg，
#      读不到再按 SukiSU Nova → 7kimisu → 官方 KernelSU → KSUNext → SukiSU Ultra → ReSukiSU 探测。
#   ② ksud 定位修复：原版 `[ -f "$CE/ksud" ]` 拿到的是**本脚本自己**（会被当成 ksud 执行，
#      递归重跑 root 阶段）。现在只认真正 ELF 的 ksud：管理器自带 libksud.so → 本工具预置的
#      $CE/files/ksud（assets/ksud 释放点）；$CE/ksud 仅作最后兜底且必须通过 ELF 头校验。
#   ③ SukiSU Nova（com.sukisu.nova）本身不带 libksud.so ⇒ 自动落到预置 ksud，
#      late-load 的 --package-name 用它，SukiSU 管理器才能把本应用/驱动认成自己的。
#   ④ 其余（驱动可见性轮询、SELinux 收口、三条件标记、只检测不重打的守护）与原版一致。
#
# 谁调它：① 内核 helper（DirtyFrag LKM 的 call_usermodehelper），会带参数，本脚本忽略；
#         ② App 的 su 通道（已有 root 时即时收口）：sh /data/user/0/df.r/dsh
# 占位符 __KMI_LIST__ 由 App 释放时替换为「本机 KMI 候选」（按优先级，空格分隔）。

PATH=/system/bin:/vendor/bin:/system/xbin:/sbin:$PATH
export PATH

MGR=com.sevenk.core
SUKI=com.sukisu.nova
NOW=$(date +%s)
BOOT=$((NOW - $(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)))
DE=/data/user_de/0/df.r
CE=/data/user/0/df.r
LOG=$CE/root.log
MARK=$CE/ksu_ok
LOST=$CE/root_lost
GUARD=$CE/guard.log
KMIS="__KMI_LIST__"
ALLMGR="com.sukisu.nova com.sevenk.core me.weishu.kernelsu com.rifsxd.ksunext com.sukisu.ultra com.resukisu.resukisu com.kernelsu.manager"

say() { echo "$@"; echo "$@" >>"$LOG" 2>/dev/null; }

# ── 关键：内核 helper 拉起的这条进程链活不长（实测启动 ksud 后整个脚本就没了），
#    所以第一步就把自己脱离父进程重新执行，由 init 收养，才能跑完整套激活流程。
if [ "${DFR_DETACHED:-0}" != "1" ]; then
  DFR_DETACHED=1
  export DFR_DETACHED
  setsid sh "$0" "$@" </dev/null >/dev/null 2>&1 &
  echo "[detach] 已转到后台执行（父进程立即退出，激活在独立会话里继续）" >>"$LOG" 2>/dev/null
  exit 0
fi

# 单实例锁：LKM 可能多次拉起本脚本，避免并发装载（双挂 hook 会重启）
# DFR_POST_INSMOD=1 表示已从 u:r:kernel:s0 切入 u:r:ksu:s0 接管收尾，允许接管并清理旧锁
_LOCK=$CE/.rootstage.lock
if [ "${DFR_POST_INSMOD:-0}" = "1" ]; then
  rm -rf "$_LOCK" 2>/dev/null
  mkdir "$_LOCK" 2>/dev/null && echo "$BOOT $$" >"$_LOCK/info" 2>/dev/null
elif mkdir "$_LOCK" 2>/dev/null; then
  echo "$BOOT $$" >"$_LOCK/info" 2>/dev/null
else
  _lb=$(cut -d' ' -f1 "$_LOCK/info" 2>/dev/null)
  if [ "$_lb" = "$BOOT" ]; then
    echo "[lock] 同一个开机内已有实例在跑（pid=$(cut -d' ' -f2 "$_LOCK/info" 2>/dev/null)）⇒ 本次退出" >>"$LOG" 2>/dev/null
    exit 0
  fi
  rm -rf "$_LOCK" 2>/dev/null
  mkdir "$_LOCK" 2>/dev/null && echo "$BOOT $$" >"$_LOCK/info" 2>/dev/null
fi
trap 'rm -rf "$_LOCK"' EXIT

# 旁路日志：直接写下载目录（应用只显示 15 行尾部，靠它才能看到完整过程）
SIDE=/sdcard/Download/dfr-rootstage.log
side() { echo "[$(date '+%H:%M:%S')] $*" >>"$SIDE" 2>/dev/null; }
: >"$SIDE" 2>/dev/null || {
  SIDE=/data/local/tmp/dfr-rootstage.log
  : >"$SIDE" 2>/dev/null
}
side "==== root 阶段启动 pid=$$ uid=$(id -u) ctx=$(cat /proc/self/attr/current 2>/dev/null | tr -d '\000') ===="

# ── 管理器包名：App 里选中的优先 ──
pref_mgr() {
  _p=""
  for f in "$CE/shared_prefs/dsh_mgr.xml" "$DE/shared_prefs/dsh_mgr.xml"; do
    [ -f "$f" ] || continue
    _p=$(sed -n 's/.*name="pkg"[^>]*>\([^<]*\)<.*/\1/p' "$f" 2>/dev/null | head -1)
    [ -n "$_p" ] && break
  done
  echo "$_p"
}

mgr_dir_ok() { ls -d /data/app/*/"$1"-* >/dev/null 2>&1; }

is_elf() {
  [ -f "$1" ] || return 1
  [ "$(head -c 4 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "7f454c46" ]
}

pick_manager() {
  _sel=$(pref_mgr)
  if [ -n "$_sel" ]; then
    if mgr_dir_ok "$_sel"; then
      MGR=$_sel
      say "管理器血统: $_sel（App 内选中的方案）"
      return 0
    fi
    say "!! App 里选的是 $_sel，但系统里没这个包 ⇒ 回退自动探测"
  fi
  for p in $ALLMGR; do
    if mgr_dir_ok "$p"; then
      MGR=$p
      say "管理器血统: $p（自动探测）"
      return 0
    fi
  done
  MGR=com.sevenk.core
  say "管理器血统: 未装任何管理器 ⇒ 暂用 $MGR（稍后请点第①步安装）"
}

# ── ksud：管理器自带 → 本工具预置 → （校验过的）历史兜底 ──
# 结果写进全局 KSUD（不要用 echo，避免 say 的日志混进命令替换）
KSUD=""
find_ksud() {
  KSUD=""
  for p in $MGR $ALLMGR; do
    _f=$(ls /data/app/*/$p-*/lib/arm64/libksud.so 2>/dev/null | head -1)
    if [ -n "$_f" ]; then
      KSUD=$_f
      say "ksud 来源: $p 自带的 libksud.so"
      return 0
    fi
  done
  if is_elf /data/adb/ksu/bin/ksud; then
    KSUD=/data/adb/ksu/bin/ksud
    say "ksud 来源: /data/adb/ksu/bin/ksud（上一次装配留下的有效副本）"
    return 0
  fi
  if is_elf /data/adb/ksud; then
    KSUD=/data/adb/ksud
    say "ksud 来源: /data/adb/ksud（上一次装配留下的有效副本）"
    return 0
  fi
  if is_elf "$CE/files/ksud"; then
    KSUD=$CE/files/ksud
    say "ksud 来源: 本工具预置的 ksud（与驱动同源，SukiSU 分支也走这份）"
    return 0
  fi
  if is_elf "$CE/ksud"; then
    KSUD=$CE/ksud
    say "ksud 来源: $CE/ksud（历史遗留，已过 ELF 校验）"
    return 0
  fi
  return 1
}

# ── 驱动存在性：只看内核可见性，不调用 su（调用 su 会等授权弹窗）──
mod_loaded() {
  grep -qiE 'kernelsu|kernelsu_|sukisu|resukisu|ksunext|kowsu|7ksu|7kimisu|kimi|kernel_su|^ksu' /proc/modules 2>/dev/null && return 0
  for m in /sys/module/*ksu* /sys/module/*kimi* /sys/module/*sukisu*; do
    [ -e "$m" ] && return 0
  done
  return 1
}

# 等驱动可见（默认 6 秒；模块 init 期间登记有先后，别只 grep 一次）
wait_driver() {
  _i=0
  while [ "$_i" -lt "${1:-6}" ]; do
    mod_loaded && return 0
    sleep 1
    _i=$((_i + 1))
  done
  mod_loaded
}

# KMI 精确推导（androidNN-M.m），与竞速版 bootstrap 同款
kmi_exact() {
  _rel=$(uname -r)
  _A=$(printf '%s' "$_rel" | grep -o 'android[0-9]*' | head -1)
  _M=$(printf '%s' "$_rel" | cut -d. -f1)
  _m=$(printf '%s' "$_rel" | cut -d. -f2)
  [ -n "$_A" ] && [ -n "$_M" ] && [ -n "$_m" ] && echo "${_A}-${_M}.${_m}" || echo ""
}

# su 探针：竞速版靠这个判定"授权已建立"，比 /proc/modules 可靠
su_probe() {
  _p=1
  for _s in /system/bin/su /data/adb/ksu/bin/su /debug_ramdisk/su; do
    [ -x "$_s" ] || continue
    _o=$(timeout 6 "$_s" -c 'id' 2>&1 | tr '\n' ' ')
    say "   su 探针($_s): $_o"
    side "su 探针 $_s -> $_o"
    case "$_o" in
      *"uid=0("*) _p=0; break ;;
    esac
  done
  return $_p
}

# 早期禁用 KSU 模块（竞速版 bootstrap 的做法；放 keep_modules 可跳过）
disable_ksu_modules() {
  if [ ! -f "$CE/disable_modules" ]; then
    say "   保留 KSU 模块（默认不禁用；如需禁用请建 disable_modules）"
    return 0
  fi
  _n=0
  for _d in /data/adb/modules/*; do
    [ -d "$_d" ] || continue
    [ -f "$_d/disable" ] || { : >"$_d/disable" 2>/dev/null && _n=$((_n+1)); }
  done
  say "   已禁用 KSU 模块: $_n 个"
}

# 调 ksud 一律带超时且不阻塞脚本：本机 ksud 在驱动装载后可能卡在内核态
krun() {
  # krun <可执行> <秒> <输出文件> <args...>
  _bin=$1
  _sec=$2
  _out=$3
  shift 3
  rm -f "$_out" "$_out.done" 2>/dev/null
  ( timeout "$_sec" "$_bin" "$@" >"$_out" 2>&1; echo $? >"$_out.done" ) &
  _i=0
  while [ "$_i" -lt "$_sec" ]; do
    [ -f "$_out.done" ] && break
    sleep 1
    _i=$((_i+1))
  done
  if [ -f "$_out.done" ]; then
    cat "$_out"
    return "$(cat "$_out.done")"
  fi
  echo "(超时未返回)"
  return 124
}

# SELinux 策略重载：KernelSU 装完驱动后需要重新 load_policy，管理器才连得上
# （参考"月虹提权助手"的 yhroot_ksu_activate.sh：setenforce 0 + load_policy 重试 10 次 + 恢复 enforcing）
policy_fixup() {
  LP=1
  echo 0 > /sys/fs/selinux/enforce 2>/dev/null
  setenforce 0 2>/dev/null
  say "-- SELinux 策略重载（setenforce 0 + load_policy）"
  _i=0
  while [ "$_i" -lt 10 ]; do
    if timeout 8 load_policy /sys/fs/selinux/policy >>"$LOG" 2>&1; then
      LP=0
      say "   load_policy ok（第 $((_i+1)) 次）"
      break
    fi
    LP=$?
    _i=$((_i+1))
    sleep 2
  done
  [ "$LP" = "0" ] || say "!! load_policy 连续 10 次失败（rc=$LP）"
  side "policy_fixup load_policy rc=$LP /proc_modules_kernelsu=$(grep -c kernelsu /proc/modules 2>/dev/null)"
  # 参考工具要求：模块必须能在 /proc/modules 里看到
  _i=0
  while [ "$_i" -lt 50 ]; do
    grep -q kernelsu /proc/modules 2>/dev/null && break
    sleep 0.1
    _i=$((_i+1))
  done
  if grep -q kernelsu /proc/modules 2>/dev/null; then
    say "   /proc/modules 已见 kernelsu ⇒ 模块驻留确认"
  else
    say "   /proc/modules 里看不到 kernelsu（本机可能隐藏或未驻留）"
  fi
  return 0
}

# SELinux 收口：默认还回 Enforcing（延迟 2 秒，避免抢在 ksud late-load 收尾之前）
restore_selinux() {
  if [ -f "$CE/keep_permissive" ]; then
    say "SELinux 保持宽容（检测到 $CE/keep_permissive）"
    return 0
  fi
  setsid sh -c 'sleep 2; setenforce 1' </dev/null >/dev/null 2>&1 &
  say "SELinux 将在 2 秒后恢复 Enforcing"
}

# 三条件明细标记：uid=0 + su/ksu 域 + CapEff 非空，才写 ksu_ok
mark_ok() {
  _uid=$(id -u 2>/dev/null)
  _ctx=$(cat /proc/self/attr/current 2>/dev/null | tr -d '\000')
  _cap=$(grep '^CapEff' /proc/self/status 2>/dev/null | awk '{print $2}')
  # 特权 helper 由 LKM 的 call_usermodehelper 拉起，域是 u:r:kernel:s0；
  # su 通道则是 su/ksu 域。三种都算“特权域”，只看内核域会永远落不了标记。
  case "$_ctx" in
    *su*|*ksu*|*kernel*) _dom=1 ;;
    *) _dom=0 ;;
  esac
  if [ "$_uid" = "0" ] && [ "$_dom" = "1" ] && [ -n "$_cap" ] && [ "$_cap" != "0000000000000000" ]; then
    printf 'uid=%s ts=%s enforce=%s via=%s ctx=%s cap=%s drv=1 mgr=%s way=%s\n' \
      "$_uid" "$(date)" "$(getenforce 2>/dev/null)" "${1:-rootstage}" "$_ctx" "$_cap" "$MGR" "${WAY:-?}" >"$MARK" 2>/dev/null
    echo ok >"$DE/ksu_ok" 2>/dev/null
    chmod 644 "$MARK" "$DE/ksu_ok" "$LOG" "$CE/ksu_loaded" 2>/dev/null
    rm -f "$LOST" 2>/dev/null
    return 0
  fi
  say "!! 三条件未过：uid=$_uid ctx=$_ctx cap=$_cap（不落成功标记）"
  side "mark_ok 失败 uid=$_uid ctx=$_ctx cap=$_cap"
  return 1
}

# 只检测不重打的守护
guard_start() {
  cat >"$CE/guard.sh" <<'GUARD'
#!/system/bin/sh
LOG=/data/user/0/df.r/guard.log
LOST=/data/user/0/df.r/root_lost
mod_loaded() {
  grep -qiE 'kernelsu|sukisu|resukisu|ksunext|kowsu' /proc/modules 2>/dev/null && return 0
  for m in /sys/module/*ksu* /sys/module/*kimi*; do [ -e "$m" ] && return 0; done
  return 1
}
echo "guard start $(date)" >>"$LOG" 2>/dev/null
i=0
while [ "$i" -lt 1440 ]; do
  if mod_loaded && [ -x /data/adb/ksu/bin/ksud ]; then
    echo "$(date) ok drv=1" >>"$LOG" 2>/dev/null
  else
    echo "$(date) LOST drv=0" >>"$LOG" 2>/dev/null
    {
      date
      echo "root 掉线（驱动不可见）。请重启手机后重新点一次「一键」，不要在同一开机内反复点。"
    } >>"$LOST" 2>/dev/null
    break
  fi
  i=$((i + 1))
  sleep 60
done
GUARD
  chmod 755 "$CE/guard.sh" 2>/dev/null
  setsid "$CE/guard.sh" </dev/null >/dev/null 2>&1 &
}

if [ "${DFR_POST_INSMOD:-0}" = "1" ]; then
  exec </dev/null >/dev/null 2>&1
else
  : >"$LOG" 2>/dev/null
fi
say "=== root 阶段 $(date) uid=$(id -u) ctx=$(cat /proc/self/attr/current 2>/dev/null) post=${DFR_POST_INSMOD:-0} ==="

# ① 前置条件：仅在 insmod 前临时 Permissive；DFR_POST_INSMOD=1 已在 u:r:ksu:s0 中，保持 Enforcing 不动
if [ "${DFR_POST_INSMOD:-0}" != "1" ]; then
  setenforce 0 2>/dev/null
  echo 0 > /proc/sys/kernel/kptr_restrict 2>/dev/null
fi
say "enforce=$(getenforce 2>/dev/null) kptr_restrict=$(cat /proc/sys/kernel/kptr_restrict 2>/dev/null) uname=$(uname -r)"

# ② 选管理器血统 + 定位 ksud
pick_manager
PKG=$MGR

# SukiSU 系：优先用包内自带的 SukiSU ksud（它内嵌 SukiSU 自己的 LKM 镜像，
# late-load 时会按 KMI 取 android13-5.15_kernelsu.ko 并自动改写 vermagic——
# 这就是官方管理器在自己机器上装驱动的方式，绕开本机 insmod 直接拒绝 .ko 的问题）
# 包内预置件：SukiSU ksud（自带内存装载器）+ SukiSU 的 kernelsu.ko
# 本机 GKI 内核没开 CONFIG_MODULES，裸 insmod 的 finit_module 必然 ENOENT；
# SukiSU ksud 的 `insmod` 子命令是"带 kallsyms 恢复的内存装载器"，不经过内核模块子系统。
_apk=""
for _a in $(ls /data/app/*/df.r-*/base.apk 2>/dev/null); do _apk=$_a; break; done
_extract() {
  # $1=资产名 $2=目标文件（总是覆盖：设备上可能残留旧版本同尺寸的文件）
  if [ -n "$_apk" ]; then
    if unzip -o -p "$_apk" "assets/$1" > "$2.tmp" 2>/dev/null && [ -s "$2.tmp" ]; then
      mv -f "$2.tmp" "$2"
      say "已从 APK 取出 $1: $2 ($(stat -c %s "$2" 2>/dev/null) B)"
    else
      say "!! 无法从 APK 取出 $1（unzip 不可用？）"
    fi
    rm -f "$2.tmp" 2>/dev/null
  fi
}
SUKI_KSUD=""
NOVA_KSUD=""
DIAG_V="?"
DIAG_ADD="?"
case "$MGR" in
  com.sukisu.nova|com.sukisu.ultra|com.resukisu.resukisu|com.rifsdx.ksunext)
    if [ "${DFR_POST_INSMOD:-0}" != "1" ]; then
      _extract ksud_suki "$CE/files/ksud_suki"
      chmod 755 "$CE/files/ksud_suki" 2>/dev/null
      _extract ksud_nova "$CE/files/ksud_nova"
      chmod 755 "$CE/files/ksud_nova" 2>/dev/null
      _extract ksu.ko "$CE/files/ksu.ko"
    fi
    is_elf "$CE/files/ksud_suki" && SUKI_KSUD=$CE/files/ksud_suki
    is_elf "$CE/files/ksud_nova" && NOVA_KSUD=$CE/files/ksud_nova || NOVA_KSUD=$SUKI_KSUD
    ;;
esac

# 校验候选 ksud（优先使用已安装 SukiSU Nova 自带的新版 ksud，避免降级覆盖；同时防 Official KSU / UAPI 错配 / 损坏文件）
_WANT_UAPI=""
probe_nova_ksud() {
  _c="$1"
  [ -n "$_c" ] && [ -r "$_c" ] && [ -x "$_c" ] && is_elf "$_c" || return 1
  _ver=$(timeout 5 "$_c" --version 2>/dev/null | head -n 1)
  case "$_ver" in
    ksud\ *) ;;
    *) return 1 ;;
  esac
  if [ -n "$_WANT_UAPI" ]; then
    case "$_ver" in
      *"$_WANT_UAPI"*) ;;
      *) say "   跳过 UAPI 不匹配的 ksud: $_c ($_ver ≠ $_WANT_UAPI)"; return 1 ;;
    esac
  fi
  timeout 5 "$_c" extension --help >/dev/null 2>&1 || return 1
  timeout 5 "$_c" manager --help >/dev/null 2>&1 || return 1
  if [ "${DFR_POST_INSMOD:-0}" = "1" ] || mod_loaded; then
    timeout 5 "$_c" feature get su_compat >/dev/null 2>&1 || {
      say "   跳过内核通信失败的 ksud: $_c"
      return 1
    }
  fi
  return 0
}

select_nova_ksud() {
  _WANT_UAPI=""
  if [ -n "$SUKI_KSUD" ] && [ -x "$SUKI_KSUD" ]; then
    _WANT_UAPI=$(timeout 5 "$SUKI_KSUD" --version 2>/dev/null | sed -n 's/.*(\(uapi: *[0-9][0-9]*\)).*/\1/p' | head -n 1)
  fi
  [ -n "$_WANT_UAPI" ] || _WANT_UAPI="uapi: 6"
  # 1) 优先取已安装 SukiSU Nova APK 内的混淆 lib*.so（>1MB），兼容更新 APK 后未先打开 App 的场景
  for _cand in /data/app/*/com.sukisu.nova-*/lib/arm64/lib*.so; do
    [ -f "$_cand" ] || continue
    _csz=$(stat -c %s "$_cand" 2>/dev/null)
    [ "${_csz:-0}" -gt 1000000 ] 2>/dev/null || continue
    if probe_nova_ksud "$_cand"; then
      NOVA_KSUD="$_cand"
      say "   选用 SukiSU Nova APK 内置 ksud: $_cand ($_WANT_UAPI)"
      return 0
    fi
  done
  # 2) 次选 /data/adb/ksud（已通过 UAPI + extension/manager + 内核通信校验）
  if [ -f /data/adb/ksud ] && [ ! -L /data/adb/ksud ]; then
    chmod 755 /data/adb/ksud 2>/dev/null
    if probe_nova_ksud /data/adb/ksud; then
      NOVA_KSUD=/data/adb/ksud
      say "   选用本机 /data/adb/ksud ($_WANT_UAPI)"
      return 0
    fi
  fi
  # 3) 安全回退：使用本工具内置的 ksud_nova（与内置 ksu.ko 同 UAPI）
  if is_elf "$CE/files/ksud_nova"; then
    chmod 755 "$CE/files/ksud_nova" 2>/dev/null
    NOVA_KSUD=$CE/files/ksud_nova
    say "   回退使用内置 ksud_nova（兜底安全副本）"
    return 0
  fi
  NOVA_KSUD=$SUKI_KSUD
}

launch_sukisu_nova() {
  am force-stop com.sukisu.nova >/dev/null 2>&1 || true
  sleep 0.3
  _act=$(cmd package resolve-activity --brief com.sukisu.nova </dev/null 2>/dev/null | tail -n 1)
  case "$_act" in
    com.sukisu.nova/*)
      _lo=$(am start --user 0 -f 0x10000000 -n "$_act" </dev/null 2>&1)
      if [ $? -eq 0 ]; then
        say "   ✓ 已自动打开 SukiSU Nova ($_act)"
        side "launch_sukisu_nova OK: $_act"
        return 0
      fi
      say "   am start 失败: $_lo"
      ;;
  esac
  monkey -p com.sukisu.nova -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 && {
    say "   ✓ 已自动打开 SukiSU Nova (monkey)"
    side "launch_sukisu_nova OK: monkey"
  } || side "launch_sukisu_nova FAIL"
}

finish_sukisu_post_insmod() {
  date > "$CE/ksu_loaded" 2>/dev/null
  chmod 644 "$CE/ksu_loaded" 2>/dev/null
  WAY="suki-insmod"
  say "   ✓ 已切入 $(cat /proc/self/attr/current 2>/dev/null | tr -d '\000') 完成后续装配"
  disable_ksu_modules
  su_probe && say "   ✓ su 授权已建立（uid=0）"
  select_nova_ksud
  _CTL="${NOVA_KSUD:-$SUKI_KSUD}"
  [ -x "$_CTL" ] || chmod 755 "$_CTL" 2>/dev/null
  _v=$(timeout 10 "$_CTL" --version 2>&1 | tr '\n' ' ')
  DIAG_V="$_v"
  say "   控制端 ksud 版本: $_v"
  timeout 10 "$_CTL" feature load >/dev/null 2>&1 || true
  timeout 10 "$_CTL" extension load >/dev/null 2>&1 || true
  _nova=$(ls /data/app/*/com.sukisu.nova-*/base.apk 2>/dev/null | head -1)
  if [ -n "$_nova" ]; then
    _sig=$(timeout 10 "$_CTL" debug get-sign "$_nova" 2>&1 | tr '\n' ' ')
    say "   管理器签名: $_sig"
    _sz=$(printf '%s' "$_sig" | sed -n 's/.*size: *\([0-9][0-9]*\).*/\1/p')
    _hs=$(printf '%s' "$_sig" | sed -n 's/.*hash: *\([0-9a-fA-F][0-9a-fA-F]*\).*/\1/p')
    if [ -z "$_sz" ] || [ -z "$_hs" ]; then
      _sz="860"
      _hs="947ae944f3de4ed4c21a7e4f7953ecf351bfa2b36239da37a34111ad29993eef"
      say "   debug get-sign 未返回，启用内置 SukiSU Nova 签名兜底"
    fi
    _extout=$(timeout 10 "$_CTL" extension set dynamic_manager 1 2>&1 | tr '\n' ' ')
    say "   extension set dynamic_manager 1 → $_extout"
    _addout=$(timeout 10 "$_CTL" manager add com.sukisu.nova "$_sz" "$_hs" 2>&1 | tr '\n' ' ')
    DIAG_ADD="size=$_sz out=$_addout"
    say "   manager add com.sukisu.nova size=$_sz → $_addout"
    _setout=$(timeout 10 "$_CTL" manager set-enabled true 2>&1 | tr '\n' ' ')
    say "   manager set-enabled true → $_setout"
    timeout 10 "$_CTL" extension save >/dev/null 2>&1 || true
    _lst=$(timeout 10 "$_CTL" manager list 2>&1 | tr '\n' ' ')
    say "   manager list: $_lst"
    side "manager list: $_lst"
  else
    say "!! 没找到 SukiSU Nova 的 base.apk，跳过管理器登记"
  fi
  side "policy+manager: version=$DIAG_V add=$DIAG_ADD"
}

find_ksud
if [ -z "$KSUD" ]; then
  say "!! 没有任何 ksud 可用：请点第①步安装管理器（SukiSU Nova / 官方 KernelSU 均可）"
else
  say "ksud=${KSUD}（$(stat -c %s "$KSUD" 2>/dev/null) B）  pkg=${PKG}"
fi

# ③ 装载驱动（只有"内核里确实没有"时才做）
if [ "${DFR_POST_INSMOD:-0}" = "1" ]; then
  say "-- 进入 u:r:ksu:s0 收尾阶段（跳过 insmod）"
  finish_sukisu_post_insmod
elif [ -f "$CE/ksu_loaded" ] && [ "$(stat -c %Y "$CE/ksu_loaded" 2>/dev/null)" -ge "$BOOT" ] 2>/dev/null; then
  say "-- 本次开机已成功 late-load 过（ksu_loaded 标记）⇒ 跳过重复装载（重复装载会双挂 hook，实测会重启）"
elif mod_loaded; then
  say "-- 内核已有 kernelsu 驱动 ⇒ 只装配用户态，不碰内核"
elif [ -n "$SUKI_KSUD" ] && [ -s "$CE/files/ksu.ko" ]; then
  say "-- SukiSU 通道：先拉起 u:r:shell:s0→su 接力守护，再执行 $SUKI_KSUD insmod"
  side "SukiSU 通道 ksud=$SUKI_KSUD ko_size=$(stat -c %s "$CE/files/ksu.ko" 2>/dev/null)"
  chmod 755 "$SUKI_KSUD" 2>/dev/null
  rm -f "$CE/insmod_rc" 2>/dev/null
  # 关键修复：ksu.ko 装入瞬间会把 SELinux 恢复为 Enforcing，导致 u:r:kernel:s0 失去 exec toybox 和写 app_data_file 权限。
  # 因此在 insmod 之前（仍为 Permissive），预先以 uid=2000 + u:r:shell:s0 启动接力进程；
  # ksu.ko 装入并开启 allow_shell=1 后，该接力进程通过 /system/bin/su 立即切入 u:r:ksu:s0 完成注册、落 ksu_ok 并打开 SukiSU Nova。
  _BB=""
  for _b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox; do
    [ -x "$_b" ] && { _BB="$_b"; break; }
  done
  if [ -n "$_BB" ] && [ -x /system/bin/runcon ]; then
    # 关键：在 call_usermodehelper 环境下 toybox(grep/sleep) 会在 uid=2000 下 SIGSEGV，
    # 因此接力循环 100% 仅用 mksh 内建(coprocess read -t 1) + 静态链接的 /system/bin/su。
    setsid "$_BB" setuidgid 2000 /system/bin/runcon u:r:shell:s0 /system/bin/sh -c '
      read _hold |&
      _cop=$!
      _w=0
      while [ "$_w" -lt 45 ]; do
        read -t 1 _z <&p
        if /system/bin/su -c true 2>/dev/null; then
          kill "$_cop" 2>/dev/null
          exec /system/bin/su -c "DFR_DETACHED=1 DFR_POST_INSMOD=1 /system/bin/sh /data/user/0/df.r/dsh"
        fi
        _w=$((_w + 1))
      done
      kill "$_cop" 2>/dev/null
    ' </dev/null >/dev/null 2>&1 &
    say "   已拉起零-toybox shell→ksu 接力进程（bb=$_BB）"
  else
    say "!! 未找到 busybox/runcon，降级为原地执行"
  fi
  "$SUKI_KSUD" insmod "$CE/files/ksu.ko" allow_shell=1 >>"$LOG" 2>&1
  RC=$?
  # 若 SELinux 已被 ksu.ko 恢复为 Enforcing，当前 u:r:kernel:s0 进程到此结束，由上面的 u:r:ksu:s0 接力进程完成后续步骤。
  if [ -n "$_BB" ] && [ -x /system/bin/runcon ]; then
    exit 0
  fi
  if [ "$RC" = "0" ] || mod_loaded || grep -q 'Loaded kernel module' "$LOG" 2>/dev/null; then
    finish_sukisu_post_insmod
  else
    say "   SukiSU 装载失败 ⇒ 回退官方 ksud late-load"
    if [ -n "$KSUD" ]; then
      chmod 755 "$KSUD" 2>/dev/null
      "$KSUD" late-load --kmi "$(printf '%s' "$KMIS" | cut -d' ' -f1)" --allow-shell --package-name "$MGR" >>"$LOG" 2>&1
      RC=$?
      say "   回退 late-load rc=$RC"
      [ "$RC" = "0" ] && policy_fixup
      [ "$RC" = "0" ] && { date > "$CE/ksu_loaded" 2>/dev/null; WAY="ksud-late-load"; }
    else
      say "!! 也没有官方 ksud 可用，无法装载驱动"
    fi
  fi
else
  if [ -z "$KSUD" ]; then
    say "!! 没有 ksud，无法 late-load：请先点第①步装管理器"
  else
    chmod 755 "$KSUD" 2>/dev/null
    _kmi1=$(kmi_exact)
    [ -n "$_kmi1" ] || _kmi1=$(printf '%s' "$KMIS" | cut -d' ' -f1)
    say "-- late-load 单次装载（精确 KMI=${_kmi1:-自动}），--allow-shell --package-name=$MGR"
    _o=$(krun "$KSUD" 120 "$CE/k_ll.txt" late-load --kmi "$_kmi1" --allow-shell --package-name "$MGR")
    RC=$?
    say "   late-load rc=$RC（${_o%%$'\n'*}）"
    if [ "$RC" != "0" ]; then
      say "   回退：不带 --kmi 自动探测一次"
      _o=$(krun "$KSUD" 120 "$CE/k_ll2.txt" late-load --allow-shell --package-name "$MGR")
      RC=$?
      say "   自动探测 late-load rc=$RC"
    fi
    # rc=0 = 驱动已进内核。即使应用侧看不到 /proc/modules，也要留证据，
    # 否则同一开机内会被当成“没成功”而重复打链（重复写页缓存会 panic → 自动重启）
    [ "$RC" = "0" ] && { date > "$CE/ksu_loaded" 2>/dev/null; WAY="ksud-late-load"; policy_fixup; }
    wait_driver 6 && say "   驱动已可见（自动探测）"
    if [ -f "$CE/ksu_loaded" ]; then
      say "   自动探测已成功（ksu_loaded）⇒ 不再逐个 KMI 重试，避免二次装载"
    elif ! mod_loaded; then
      for k in $KMIS; do
        mod_loaded && break
        say "   late-load --kmi $k"
        "$KSUD" late-load --kmi "$k" --package-name "$MGR" >>"$LOG" 2>&1
        RC=$?
        if [ $RC -ne 0 ]; then
          "$KSUD" late-load --kmi "$k" >>"$LOG" 2>&1
          RC=$?
          say "      rc=$RC（不带 --package-name 复试）"
          [ "$RC" = "0" ] && date > "$CE/ksu_loaded" 2>/dev/null
        else
          say "      rc=$RC"
          [ "$RC" = "0" ] && date > "$CE/ksu_loaded" 2>/dev/null
        fi
        wait_driver 6 && say "   驱动已可见（--kmi $k）"
      done
    fi
  fi
fi

# ③-收尾：驱动在（或 late-load rc=0）就立刻落标记 + 清 /dev/df 互斥
if mod_loaded || { [ -f "$CE/ksu_loaded" ] && [ "$(stat -c %Y "$CE/ksu_loaded" 2>/dev/null)" -ge "$BOOT" ] 2>/dev/null; }; then
  mark_ok rootstage-early
  rm -f /dev/df /dev/dfm0 /dev/dfm1 2>/dev/null
  say "标记已落（$MARK）+ /dev/df 已清"
fi

# ③-修复：历史遗留的软链互指（/data/adb/ksud ↔ /data/adb/ksu/bin/ksud）
if [ -L /data/adb/ksud ] && [ "$(readlink /data/adb/ksud 2>/dev/null)" = "/data/adb/ksu/bin/ksud" ]; then
  rm -f /data/adb/ksud 2>/dev/null
  say "已修：/data/adb/ksud 软链互指（删除旧链）"
fi
if [ -L /data/adb/ksu/bin/ksud ] && [ "$(readlink /data/adb/ksu/bin/ksud 2>/dev/null)" = "/data/adb/ksud" ]; then
  rm -f /data/adb/ksu/bin/ksud 2>/dev/null
  say "已修：/data/adb/ksu/bin/ksud 软链互指（删除旧链）"
fi

# ④ 装配用户态：/data/adb/ksu/bin/{ksud,su} + /data/adb/ksud（优先使用校验通过的 Nova 新版 ksud，安全回退内置副本）
case "$MGR" in
  com.sukisu.nova|com.sukisu.ultra|com.resukisu.resukisu|com.rifsdx.ksunext)
    if [ "${DFR_POST_INSMOD:-0}" != "1" ] && mod_loaded; then
      select_nova_ksud
    fi
    ;;
esac
if [ -n "$NOVA_KSUD" ] && is_elf "$NOVA_KSUD"; then
  KSUD="$NOVA_KSUD"
fi
if [ -n "$KSUD" ]; then
  mkdir -p /data/adb/ksu/bin /data/adb/ksu/lib /data/adb/ksu/log 2>/dev/null
  SZ2=$(stat -c %s "$KSUD" 2>/dev/null)

  [ -L /data/adb/ksud ] && rm -f /data/adb/ksud 2>/dev/null
  if [ "$KSUD" != "/data/adb/ksud" ] && ! cmp -s "$KSUD" /data/adb/ksud 2>/dev/null; then
    cp -f "$KSUD" /data/adb/ksud 2>/dev/null
  fi
  chmod 755 /data/adb/ksud 2>/dev/null
  chown 0:0 /data/adb/ksud 2>/dev/null

  [ -L /data/adb/ksu/bin/ksud ] && rm -f /data/adb/ksu/bin/ksud 2>/dev/null
  if [ "$KSUD" != "/data/adb/ksu/bin/ksud" ] && ! cmp -s "$KSUD" /data/adb/ksu/bin/ksud 2>/dev/null; then
    cp -f "$KSUD" /data/adb/ksu/bin/ksud 2>/dev/null && say "   用户态 ksud 已同步（$SZ2 B）"
  fi
  chmod 755 /data/adb/ksu/bin/ksud 2>/dev/null
  chown 0:0 /data/adb/ksu/bin/ksud 2>/dev/null
  ln -sf /data/adb/ksud /data/adb/ksu/bin/su 2>/dev/null
fi

# ⑤ 结论（本机 /proc/modules 里看不到 ksu，ksu_loaded 由 rc=0 落盘，同样算成功）
if mod_loaded || { [ -f "$CE/ksu_loaded" ] && [ "$(stat -c %Y "$CE/ksu_loaded" 2>/dev/null)" -ge "$BOOT" ] 2>/dev/null; }; then
  mark_ok rootstage
  rm -f /dev/df /dev/dfm0 /dev/dfm1 2>/dev/null
  say "OK root 就绪（驱动=已检测到 管理器=$MGR）"
  side "结论: OK way=$WAY 驱动版本=${DIAG_V} 登记=${DIAG_ADD} /proc_modules=$(grep -c kernelsu /proc/modules 2>/dev/null)"
  case "$MGR" in
    com.sukisu.nova|com.sukisu.ultra|com.resukisu.resukisu|com.rifsdx.ksunext)
      say "SukiSU 提示：本次驱动由包内的 SukiSU ksud 装载（它内嵌 SukiSU 的 LKM 镜像）。"
      say "  请打开 SukiSU Nova 首页确认是否显示「工作中」；"
      say "  若仍显示「未安装」，就是该模块内嵌的签名门限不认你这份管理器 APK，"
      say "  这时请把「选择管理器」切回官方 KernelSU 再点第②步（会改回官方驱动，原路径不变）。"
      ;;
  esac
  say "== 小结 way=$WAY 驱动版本=${DIAG_V} 管理器登记=${DIAG_ADD} =="
  guard_start
  setenforce 1 2>/dev/null || true
  if [ "$MGR" = "com.sukisu.nova" ]; then
    launch_sukisu_nova
  fi
  exit 0
fi

say "FAILED root 未就绪（看上面各条 rc：late-load 失败通常是 KMI 不匹配或管理器未安装）"
side "结论: FAILED way=${WAY:-?} 驱动版本=${DIAG_V} 登记=${DIAG_ADD} /proc_modules=$(grep -c kernelsu /proc/modules 2>/dev/null)"
restore_selinux
exit 1
