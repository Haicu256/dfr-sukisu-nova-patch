#!/system/bin/sh
# 淡漠临时root —— root 阶段脚本（v13.01-suki-v7：SukiSU 适配 + 零后台冗余加固版）
#
# 相比 v6 新增修复：
#   ① Fast-path 快速校验（位于 DFR_DETACHED 之前）：若本次开机已完成装载、ksu_ok 有效、
#      mgr 与当前配置一致且 /data/adb/ksu/bin/ksud & /data/adb/ksud 为有效 ELF，
#      直接保持 SELinux Enforcing、不 fork 后台 shell、不解压、不覆写日志、不重启管理器，
#      < 50ms 同步返回。
#   ② 彻底移除无用的 24h guard.sh 轮询守护（APK Java/native 均不读取 guard.log/root_lost），
#      并顺手清理历史残留 guard.sh/guard.log 与 Job #77。
#   ③ _extract 仅在目标缺失、非 ELF 或 APK 更新后才解压（杜绝重复写入 16.4 MB 闪存），
#      并同步应用目录 UID:GID 避免 installd GID 告警。
#   ④ launch_sukisu_nova 仅在本次刚完成内核装载（DFR_POST_INSMOD=1 或刚装载驱动）时触发，
#      自检/重入时绝不 force-stop 或抢占前台。
#   ⑤ DFR_POST_INSMOD=1 阶段改为追加写 dfr-rootstage.log，保留完整冷启动日志。

PATH=/system/bin:/vendor/bin:/system/xbin:/sbin:$PATH
export PATH

MGR=com.sevenk.core
SUKI=com.sukisu.nova
NOW=$(date +%s)
BOOT=$((NOW - $(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)))
BOOT_MIN=$((BOOT - 15))
DE=/data/user_de/0/df.r
CE=/data/user/0/df.r
LOG=$CE/root.log
MARK=$CE/ksu_ok
LOST=$CE/root_lost
GUARD=$CE/guard.log
KMIS="__KMI_LIST__"
ALLMGR="com.sukisu.nova com.sevenk.core me.weishu.kernelsu com.rifsxd.ksunext com.sukisu.ultra com.resukisu.resukisu com.kernelsu.manager"

say() { echo "$@"; echo "$@" >>"$LOG" 2>/dev/null; }

pref_mgr() {
  _p=""
  for f in "$CE/shared_prefs/dsh_mgr.xml" "$DE/shared_prefs/dsh_mgr.xml"; do
    [ -f "$f" ] || continue
    _p=$(sed -n 's/.*name="pkg"[^>]*>\([^<]*\)<.*/\1/p' "$f" 2>/dev/null | head -1)
    [ -n "$_p" ] && break
  done
  echo "$_p"
}

is_elf() {
  [ -f "$1" ] || return 1
  [ "$(head -c 4 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "7f454c46" ]
}

mod_loaded() {
  grep -qiE 'kernelsu|kernelsu_|sukisu|resukisu|ksunext|kowsu|7ksu|7kimisu|kimi|kernel_su|^ksu' /proc/modules 2>/dev/null && return 0
  for m in /sys/module/*ksu* /sys/module/*kimi* /sys/module/*sukisu*; do
    [ -e "$m" ] && return 0
  done
  return 1
}

cleanup_legacy_guard() {
  rm -f "$CE/guard.sh" "$CE/guard.log" "$CE/root_lost" 2>/dev/null
  cmd jobscheduler cancel df.r 77 </dev/null >/dev/null 2>&1 || true
  for _pid in $(ps -Ao pid,args 2>/dev/null | awk '($2=="/data/user/0/df.r/guard.sh" || (($2=="sh" || $2=="/system/bin/sh") && $3=="/data/user/0/df.r/guard.sh")) {print $1}'); do
    [ "$_pid" != "$$" ] && [ "$_pid" != "$PPID" ] && kill -9 "$_pid" 2>/dev/null || true
  done
}

# ── Fast-path：本开机已完成 root 收口且配置未变更 ⇒ 同步快速返回，不降 SELinux、不解压、不 fork ──
if [ "${DFR_POST_INSMOD:-0}" != "1" ] && [ "${DFR_FORCE_FULL:-0}" != "1" ]; then
  _drv_ok=0
  if mod_loaded; then
    _drv_ok=1
  elif [ -f "$CE/ksu_loaded" ] && [ "$(stat -c %Y "$CE/ksu_loaded" 2>/dev/null || echo 0)" -ge "$BOOT_MIN" ] 2>/dev/null; then
    _drv_ok=1
  fi
  if [ "$_drv_ok" = "1" ] \
    && [ -f "$MARK" ] \
    && [ "$(stat -c %Y "$MARK" 2>/dev/null || echo 0)" -ge "$BOOT_MIN" ] 2>/dev/null \
    && is_elf /data/adb/ksu/bin/ksud \
    && is_elf /data/adb/ksud; then
    _cur_mgr=$(pref_mgr)
    _ok_mgr=$(sed -n 's/.*mgr=\([^ ]*\).*/\1/p' "$MARK" 2>/dev/null | head -1)
    _mgr_match=0
    if [ -n "$_cur_mgr" ]; then
      [ "$_cur_mgr" = "$_ok_mgr" ] && _mgr_match=1
    elif [ -n "$_ok_mgr" ]; then
      _mgr_match=1
    fi
    if [ "$_mgr_match" = "1" ]; then
      cleanup_legacy_guard
      echo "OK root 就绪（快速校验通过，保持 Enforcing，mgr=$_ok_mgr）"
      exit 0
    fi
  fi
fi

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

# 旁路日志：直接写下载目录（DFR_POST_INSMOD=1 改为追加，不覆盖前段冷启动日志）
SIDE=/sdcard/Download/dfr-rootstage.log
side() { echo "[$(date '+%H:%M:%S')] $*" >>"$SIDE" 2>/dev/null; }
if [ "${DFR_POST_INSMOD:-0}" != "1" ]; then
  : >"$SIDE" 2>/dev/null || {
    SIDE=/data/local/tmp/dfr-rootstage.log
    : >"$SIDE" 2>/dev/null
  }
elif [ ! -w "$SIDE" ] && [ -w /data/local/tmp/dfr-rootstage.log ]; then
  SIDE=/data/local/tmp/dfr-rootstage.log
fi
side "==== root 阶段启动 pid=$$ uid=$(id -u) ctx=$(cat /proc/self/attr/current 2>/dev/null | tr -d '\000') post=${DFR_POST_INSMOD:-0} ===="

mgr_dir_ok() { ls -d /data/app/*/"$1"-* >/dev/null 2>&1; }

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

wait_driver() {
  _i=0
  while [ "$_i" -lt "${1:-6}" ]; do
    mod_loaded && return 0
    sleep 1
    _i=$((_i + 1))
  done
  mod_loaded
}

kmi_exact() {
  _rel=$(uname -r)
  _A=$(printf '%s' "$_rel" | grep -o 'android[0-9]*' | head -1)
  _M=$(printf '%s' "$_rel" | cut -d. -f1)
  _m=$(printf '%s' "$_rel" | cut -d. -f2)
  [ -n "$_A" ] && [ -n "$_M" ] && [ -n "$_m" ] && echo "${_A}-${_M}.${_m}" || echo ""
}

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

krun() {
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

restore_selinux() {
  if [ -f "$CE/keep_permissive" ]; then
    say "SELinux 保持宽容（检测到 $CE/keep_permissive）"
    return 0
  fi
  setsid sh -c 'sleep 2; setenforce 1' </dev/null >/dev/null 2>&1 &
  say "SELinux 将在 2 秒后恢复 Enforcing"
}

CE_OWNER=$(stat -c '%u:%g' "$CE" 2>/dev/null)
fix_ce_owner() {
  [ -n "$CE_OWNER" ] && chown "$CE_OWNER" "$@" 2>/dev/null || true
}

mark_ok() {
  _uid=$(id -u 2>/dev/null)
  _ctx=$(cat /proc/self/attr/current 2>/dev/null | tr -d '\000')
  _cap=$(grep '^CapEff' /proc/self/status 2>/dev/null | awk '{print $2}')
  case "$_ctx" in
    *su*|*ksu*|*kernel*) _dom=1 ;;
    *) _dom=0 ;;
  esac
  if [ "$_uid" = "0" ] && [ "$_dom" = "1" ] && [ -n "$_cap" ] && [ "$_cap" != "0000000000000000" ]; then
    printf 'uid=%s ts=%s enforce=%s via=%s ctx=%s cap=%s drv=1 mgr=%s way=%s\n' \
      "$_uid" "$(date)" "$(getenforce 2>/dev/null)" "${1:-rootstage}" "$_ctx" "$_cap" "$MGR" "${WAY:-?}" >"$MARK" 2>/dev/null
    echo ok >"$DE/ksu_ok" 2>/dev/null
    chmod 644 "$MARK" "$DE/ksu_ok" "$LOG" "$CE/ksu_loaded" 2>/dev/null
    fix_ce_owner "$MARK" "$DE/ksu_ok" "$LOG" "$CE/ksu_loaded"
    rm -f "$LOST" 2>/dev/null
    return 0
  fi
  say "!! 三条件未过：uid=$_uid ctx=$_ctx cap=$_cap（不落成功标记）"
  side "mark_ok 失败 uid=$_uid ctx=$_ctx cap=$_cap"
  return 1
}

# v7: 取消无用的 24h guard.sh 轮询，仅清理旧残留与 Job #77
guard_start() {
  cleanup_legacy_guard
}

if [ "${DFR_POST_INSMOD:-0}" = "1" ]; then
  exec </dev/null >/dev/null 2>&1
else
  : >"$LOG" 2>/dev/null
fi
say "=== root 阶段 $(date) uid=$(id -u) ctx=$(cat /proc/self/attr/current 2>/dev/null) post=${DFR_POST_INSMOD:-0} ==="

# ① 前置条件：仅在真正需要装载内核驱动时临时 Permissive；驱动已就绪时保持 Enforcing 不动
if [ "${DFR_POST_INSMOD:-0}" != "1" ] && ! mod_loaded; then
  if [ ! -f "$CE/ksu_loaded" ] || [ "$(stat -c %Y "$CE/ksu_loaded" 2>/dev/null || echo 0)" -lt "$BOOT_MIN" ] 2>/dev/null; then
    setenforce 0 2>/dev/null
    echo 0 > /proc/sys/kernel/kptr_restrict 2>/dev/null
  fi
fi
say "enforce=$(getenforce 2>/dev/null) kptr_restrict=$(cat /proc/sys/kernel/kptr_restrict 2>/dev/null) uname=$(uname -r)"

# ② 选管理器血统 + 定位 ksud
pick_manager
PKG=$MGR

_apk=""
for _a in $(ls /data/app/*/df.r-*/base.apk 2>/dev/null); do _apk=$_a; break; done
_extract() {
  # $1=资产名 $2=目标文件 $3=是否要求 ELF (1/0)
  _need=0
  if [ ! -s "$2" ]; then
    _need=1
  elif [ -n "$_apk" ] && [ "$_apk" -nt "$2" ]; then
    _need=1
  elif [ "${3:-0}" = "1" ] && ! is_elf "$2"; then
    _need=1
  fi
  [ "$_need" = "1" ] || return 0
  if [ -n "$_apk" ]; then
    if unzip -o -p "$_apk" "assets/$1" > "$2.tmp" 2>/dev/null && [ -s "$2.tmp" ]; then
      mv -f "$2.tmp" "$2"
      fix_ce_owner "$2"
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
_JUST_LOADED=0
case "$MGR" in
  com.sukisu.nova|com.sukisu.ultra|com.resukisu.resukisu|com.rifsdx.ksunext)
    if [ "${DFR_POST_INSMOD:-0}" != "1" ]; then
      _extract ksud_suki "$CE/files/ksud_suki" 1
      chmod 755 "$CE/files/ksud_suki" 2>/dev/null
      _extract ksud_nova "$CE/files/ksud_nova" 1
      chmod 755 "$CE/files/ksud_nova" 2>/dev/null
      _extract ksu.ko "$CE/files/ksu.ko" 0
    fi
    is_elf "$CE/files/ksud_suki" && SUKI_KSUD=$CE/files/ksud_suki
    is_elf "$CE/files/ksud_nova" && NOVA_KSUD=$CE/files/ksud_nova || NOVA_KSUD=$SUKI_KSUD
    ;;
esac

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
  if [ -f /data/adb/ksud ] && [ ! -L /data/adb/ksud ]; then
    chmod 755 /data/adb/ksud 2>/dev/null
    if probe_nova_ksud /data/adb/ksud; then
      NOVA_KSUD=/data/adb/ksud
      say "   选用本机 /data/adb/ksud ($_WANT_UAPI)"
      return 0
    fi
  fi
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
  _JUST_LOADED=1
  date > "$CE/ksu_loaded" 2>/dev/null
  chmod 644 "$CE/ksu_loaded" 2>/dev/null
  fix_ce_owner "$CE/ksu_loaded"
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
elif [ -f "$CE/ksu_loaded" ] && [ "$(stat -c %Y "$CE/ksu_loaded" 2>/dev/null || echo 0)" -ge "$BOOT_MIN" ] 2>/dev/null; then
  say "-- 本次开机已成功 late-load 过（ksu_loaded 标记）⇒ 跳过重复装载（重复装载会双挂 hook，实测会重启）"
elif mod_loaded; then
  say "-- 内核已有 kernelsu 驱动 ⇒ 只装配用户态，不碰内核"
elif [ -n "$SUKI_KSUD" ] && [ -s "$CE/files/ksu.ko" ]; then
  say "-- SukiSU 通道：先拉起 u:r:shell:s0→su 接力守护，再执行 $SUKI_KSUD insmod"
  side "SukiSU 通道 ksud=$SUKI_KSUD ko_size=$(stat -c %s "$CE/files/ksu.ko" 2>/dev/null)"
  chmod 755 "$SUKI_KSUD" 2>/dev/null
  rm -f "$CE/insmod_rc" 2>/dev/null
  _BB=""
  for _b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox; do
    [ -x "$_b" ] && { _BB="$_b"; break; }
  done
  if [ -n "$_BB" ] && [ -x /system/bin/runcon ]; then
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
      [ "$RC" = "0" ] && { date > "$CE/ksu_loaded" 2>/dev/null; WAY="ksud-late-load"; _JUST_LOADED=1; }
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
    [ "$RC" = "0" ] && { date > "$CE/ksu_loaded" 2>/dev/null; WAY="ksud-late-load"; _JUST_LOADED=1; policy_fixup; }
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
          [ "$RC" = "0" ] && { date > "$CE/ksu_loaded" 2>/dev/null; _JUST_LOADED=1; }
        else
          say "      rc=$RC"
          [ "$RC" = "0" ] && { date > "$CE/ksu_loaded" 2>/dev/null; _JUST_LOADED=1; }
        fi
        wait_driver 6 && say "   驱动已可见（--kmi $k）"
      done
    fi
  fi
fi

# ③-收尾：驱动在（或 late-load rc=0）就立刻落标记 + 清 /dev/df 互斥
if mod_loaded || { [ -f "$CE/ksu_loaded" ] && [ "$(stat -c %Y "$CE/ksu_loaded" 2>/dev/null || echo 0)" -ge "$BOOT_MIN" ] 2>/dev/null; }; then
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

# ④ 装配用户态：/data/adb/ksu/bin/{ksud,su} + /data/adb/ksud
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

# ⑤ 结论
if mod_loaded || { [ -f "$CE/ksu_loaded" ] && [ "$(stat -c %Y "$CE/ksu_loaded" 2>/dev/null || echo 0)" -ge "$BOOT_MIN" ] 2>/dev/null; }; then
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
  if [ "$MGR" = "com.sukisu.nova" ] && [ "$_JUST_LOADED" = "1" ]; then
    launch_sukisu_nova
  fi
  exit 0
fi

say "FAILED root 未就绪（看上面各条 rc：late-load 失败通常是 KMI 不匹配或管理器未安装）"
side "结论: FAILED way=${WAY:-?} 驱动版本=${DIAG_V} 登记=${DIAG_ADD} /proc_modules=$(grep -c kernelsu /proc/modules 2>/dev/null)"
restore_selinux
exit 1
