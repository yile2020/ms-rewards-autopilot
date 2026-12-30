#!/usr/bin/env bash
# ms-rewards-autopilot：Windows（Git Bash）和 macOS 通用的入口脚本
#
#   bash rewards.sh check            只读检查网页，不点击任务，不启动模拟器
#   bash rewards.sh run              跑一次：Windows 默认只做 App 签到和阅读，macOS 默认只做网页任务
#   bash rewards.sh emulator [设备名] 仅启动安卓模拟器并保持打开（macOS）
#   bash rewards.sh phone [分钟]     只跑手机阅读（默认 15 分钟，macOS 可传 --dry-run）
#   bash rewards.sh checkin          只做必应 App 签到（Windows）
#   bash rewards.sh install [HH:MM]  注册每天定时运行，默认 09:00
#                                    Windows：任务计划程序（每天定时 + 登录后 10 分钟；错过会补跑）
#                                    macOS  ：launchd（每天定时；睡眠错过会在唤醒后补跑）
#   bash rewards.sh uninstall        删除定时任务
#   bash rewards.sh status           查看定时任务状态和最近一次自检结果
#
# 网页任务需要安装 ego lite（ego-browser 命令），并在 ego 浏览器里登录 rewards.bing.com
set -u
# 从计划任务 / launchd 启动时 PATH 很短：确保 uname、sed、tee 等基础命令可用
PATH="/usr/bin:/bin:${PATH:-}"

# 在 Windows 的 PowerShell 里敲 bash，打开的常常是 WSL 而不是 Git Bash。
# ego-browser 是 Windows 程序，这里检测到 WSL 就转交给 Git Bash 执行。
if [ "$(uname -s)" = Linux ] && grep -qi microsoft /proc/version 2>/dev/null; then
  self_win="$(wslpath -w "$(readlink -f "${BASH_SOURCE[0]}")")"
  for gb in "/mnt/c/Program Files/Git/bin/bash.exe" "/mnt/c/Program Files (x86)/Git/bin/bash.exe"; do
    if [ -x "$gb" ]; then
      cd /mnt/c 2>/dev/null || true   # 避免 Windows 程序继承一个 WSL 路径作为工作目录
      exec "$gb" "$self_win" "$@"
    fi
  done
  echo "错误：检测到 WSL，但找不到 Git for Windows（C:\\Program Files\\Git）。请安装 Git for Windows，或在 Git Bash 里运行。" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE="$ROOT/ego-script/rewards-auto.mjs"
LOG_DIR="$ROOT/ego-script/logs"
TASK_NAME="MS Rewards Autopilot"      # Windows 计划任务名
LABEL="com.ms-rewards-autopilot"      # macOS launchd 标签

case "$(uname -s)" in
  Darwin) OS=mac ;;
  MINGW* | MSYS* | CYGWIN*) OS=win ;;
  Linux) OS=linux ;;
  *) OS=other ;;
esac

die() { echo "错误：$*" >&2; exit 1; }

find_ego() {
  if [ -n "${EGO_BROWSER:-}" ] && [ -x "$EGO_BROWSER" ]; then echo "$EGO_BROWSER"; return; fi
  local p
  p="$(command -v ego-browser 2>/dev/null || true)"
  if [ -n "$p" ]; then echo "$p"; return; fi
  # 定时任务里的 PATH 可能很短，再试常见安装位置
  for p in "$HOME/.local/bin/ego-browser" \
           "$HOME/.local/share/ego/active_version_dir/Helpers/ego-browser" \
           "$HOME/.local/share/ego/active_version_dir/ego-browser" \
           "$HOME/.local/share/ego/active_version_dir/ego-browser.exe" \
           /usr/local/bin/ego-browser /opt/homebrew/bin/ego-browser; do
    if [ -x "$p" ]; then echo "$p"; return; fi
  done
}

# 生成嵌入 JS 单引号字符串的 file URL，避免目录名中的 #、? 或引号被当成语法。
file_url() {
  local p="$1"
  if [ "$OS" = win ]; then p="/$(cygpath -m "$p")"; fi
  p="${p//%/%25}"
  p="${p//\'/%27}"
  p="${p//\\/%5C}"
  p="${p//\#/%23}"
  p="${p//\?/%3F}"
  printf 'file://%s' "${p// /%20}"
}

xml_escape() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }

parse_time() {
  local at="${1:-09:00}"
  [[ "$at" =~ ^([0-9]{1,2}):([0-9]{2})$ ]] || die "时间格式应为 HH:MM，例如 09:00"
  HOUR=$((10#${BASH_REMATCH[1]})); MINUTE=$((10#${BASH_REMATCH[2]}))
  [ "$HOUR" -le 23 ] && [ "$MINUTE" -le 59 ] || die "时间超出范围：$at"
}

# ---------------- run ----------------
cmd_check() {
  local ego
  ego="$(find_ego)"
  [ -n "$ego" ] || die "找不到 ego-browser 命令，请先安装 ego lite 并完成首次引导"
  "$ego" nodejs -e "await import('$(file_url "$CORE")?check')"
}

non_negative() {
  [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 0 ] 2>/dev/null
}

validate_retry() {
  non_negative "${RETRY_TIMES:-3}" && [ "${RETRY_TIMES:-3}" -gt 0 ] || die "RETRY_TIMES 应为正整数"
  non_negative "${RETRY_WAIT:-300}" || die "RETRY_WAIT 应为非负整数秒"
}

# 跑网页任务；断网等原因失败时隔几分钟重试。已完成的任务会被跳过，重跑不会重复点。
web_run() {   # $1=ego-browser $2=日志
  local tries="${RETRY_TIMES:-3}" wait="${RETRY_WAIT:-300}" n=1 out rc
  out="$(mktemp)" || die "无法创建临时日志"
  while :; do
    "$1" nodejs -e "await import('$(file_url "$CORE")')" 2>&1 | tee "$out" | tee -a "$2"
    rc="${PIPESTATUS[0]}"
    # 没输出自检说明中途退出了，不管退出码是多少都算失败
    grep -q '===== 自检 =====' "$out" || [ "$rc" -ne 0 ] || rc=1
    [ "$rc" -ne 0 ] || break
    if grep -q '未登录 Rewards' "$out"; then
      echo "⚠️ 需要先登录，不重试" | tee -a "$2"; break
    fi
    if [ "$n" -ge "$tries" ]; then
      echo "⚠️ 网页任务失败，已尝试 $n 次" | tee -a "$2"; break
    fi
    n=$((n + 1))
    echo "$(date +%H:%M:%S) 网页任务失败，$wait 秒后进行第 $n/$tries 次尝试" | tee -a "$2"
    sleep "$wait"
  done
  rm -f "$out"
  return "$rc"
}

cmd_run() {
  validate_retry
  mkdir -p "$LOG_DIR" || die "无法创建日志目录：$LOG_DIR"
  find "$LOG_DIR" -name '*.log' -mtime +30 -delete 2>/dev/null || true
  local log="$LOG_DIR/$(date +%Y%m%d-%H%M).log" ego rc
  # Windows 上网页任务默认交给浏览器插件，WEB_TASKS=1 可重新打开
  local web="${WEB_TASKS:-1}"
  [ "$OS" = win ] && web="${WEB_TASKS:-0}"
  ego="$(find_ego)"
  if [ "$web" != 1 ]; then
    rc=0
  elif [ -z "$ego" ]; then
    echo "$(date +%H:%M:%S) 找不到 ego-browser 命令，请先安装 ego lite 并完成首次引导" | tee -a "$log"
    rc=1
  else
    web_run "$ego" "$log"
    rc=$?
  fi
  # 网页部分失败也照样跑手机部分，两边互不影响
  phone_daily "$log" || rc=1
  echo "日志：$log"
  return "$rc"
}

# ---------------- 手机阅读（安卓模拟器）----------------
PHONE_SCRIPT="$ROOT/android-emulator/bing-read.ps1"
PHONE_MARK="$LOG_DIR/phone-last-run"      # 记录最近一次成功的日期

mac_android() {
  local python
  for python in /opt/homebrew/bin/python3 /usr/local/bin/python3 "$(command -v python3 || true)"; do
    if [ -x "$python" ]; then
      "$python" -u "$ROOT/android-emulator/bing_read.py" "$1"
      return $?
    fi
  done
  echo "安卓模拟器命令需要 Python 3，请先安装 Python 3" >&2
  return 1
}

cmd_emulator() {
  [ "$OS" = mac ] || die "emulator 命令目前仅支持 macOS"
  [ "$#" -le 1 ] || die "用法：bash rewards.sh emulator [设备名]"
  local saved="$LOG_DIR/emulator-avd" name="${1:-${PHONE_AVD:-}}"
  if [ -z "$name" ] && [ -s "$saved" ]; then
    IFS= read -r name < "$saved"
  fi
  PHONE_AVD="$name" mac_android --start-only || return 1
  # 只记住手动指定且成功启动的设备，不影响 phone、run 或定时任务。
  if [ -n "${1:-}" ]; then
    mkdir -p "$LOG_DIR" && printf '%s\n' "$1" > "$saved" || echo "无法保存默认设备名" >&2
  fi
}

phone_read() {   # $1=分钟 $2=日志
  local sdk rc
  if [ "$OS" = mac ]; then
    mac_android "$1" 2>&1 | tee -a "$2"
    rc="${PIPESTATUS[0]}"
  else
    sdk="${ANDROID_HOME:-D:/AndroidSDK}"
    if [ ! -f "$(cygpath -u "$sdk")/platform-tools/adb.exe" ]; then
      echo "手机阅读: 跳过（没有找到 Android SDK）" | tee -a "$2"
      return 0
    fi
    echo "===== 手机阅读（$1 分钟）=====" | tee -a "$2"
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \
      "[Console]::OutputEncoding = [Text.Encoding]::UTF8; & '$(cygpath -w "$PHONE_SCRIPT")' -Minutes $1 -CloseEmulator -ShotDir '$(cygpath -w "$LOG_DIR")'" \
      2>&1 | tee -a "$2"
    rc="${PIPESTATUS[0]}"
  fi
  [ "$rc" -eq 0 ] || { echo "⚠️ 手机阅读失败" | tee -a "$2"; return 1; }
  date +%Y%m%d > "$PHONE_MARK"
}

# run 里每天只读一次：计划任务有"定时"和"登录后"两个触发器，避免重复阅读
phone_daily() {
  local minutes
  case "$OS" in
    win) minutes="${PHONE_MINUTES:-15}" ;;
    mac) minutes="${PHONE_MINUTES:-0}" ;;   # 不改变已安装的网页定时任务
    *) return 0 ;;
  esac
  non_negative "$minutes" || { echo "PHONE_MINUTES 应为非负整数" | tee -a "$1"; return 1; }
  [ "$minutes" -gt 0 ] || return 0
  if [ "$(cat "$PHONE_MARK" 2>/dev/null)" = "$(date +%Y%m%d)" ]; then
    echo "手机阅读: 今天已跑过，跳过（想再跑：bash rewards.sh phone）" | tee -a "$1"
    return 0
  fi
  phone_read "$minutes" "$1"
}

cmd_phone() {
  local minutes="${1:-15}"
  [ "$OS" = win ] || [ "$OS" = mac ] || die "手机阅读目前只支持 Windows 和 macOS"
  [ "$#" -le 1 ] || die "用法：bash rewards.sh phone [分钟]（macOS 也可用 phone --dry-run）"
  if [ "$OS" = mac ] && [ "$minutes" = --dry-run ]; then
    mac_android --dry-run
    return $?
  fi
  non_negative "$minutes" && [ "$minutes" -gt 0 ] || die "分钟数应为正整数，例如 bash rewards.sh phone 15"
  mkdir -p "$LOG_DIR" || die "无法创建日志目录：$LOG_DIR"
  phone_read "$minutes" "$LOG_DIR/phone-$(date +%Y%m%d-%H%M).log"
}

cmd_checkin() {
  [ "$OS" = win ] || die "checkin 命令目前仅支持 Windows"
  mkdir -p "$LOG_DIR" || die "无法创建日志目录：$LOG_DIR"
  local log="$LOG_DIR/checkin-$(date +%Y%m%d-%H%M).log"
  powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \
    "[Console]::OutputEncoding = [Text.Encoding]::UTF8; & '$(cygpath -w "$PHONE_SCRIPT")' -CheckInOnly -CloseEmulator -ShotDir '$(cygpath -w "$LOG_DIR")'" \
    2>&1 | tee -a "$log"
  return "${PIPESTATUS[0]}"
}

# ---------------- Windows ----------------
win_install() {
  local bash_exe script user xml start
  # 优先用 Git\bin\bash.exe（Git 官方入口，会自动配好 PATH）；usr\bin\bash.exe 在计划任务里缺少基础命令
  bash_exe="$(cygpath -w /)bin\\bash.exe"
  [ -f "$(cygpath -u "$bash_exe")" ] || bash_exe="$(cygpath -w "$(command -v bash)")"
  script="$(cygpath -m "$ROOT/rewards.sh")"
  user="${USERDOMAIN:-$COMPUTERNAME}\\$USERNAME"
  start="$(date +%Y-%m-%d)T$(printf '%02d:%02d' "$HOUR" "$MINUTE"):00"
  xml="$(mktemp)"
  # 用隐藏窗口的 PowerShell 启动 bash，避免定时运行时弹出黑色控制台窗口
  cat > "$xml" <<EOF
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>每天自动完成 Microsoft Rewards 网页任务（ego-browser）。github.com/yile2020/ms-rewards-autopilot</Description>
  </RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>$start</StartBoundary>
      <Enabled>true</Enabled>
      <ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay>
    </CalendarTrigger>
    <LogonTrigger>
      <Enabled>true</Enabled>
      <UserId>$(xml_escape "$user")</UserId>
      <Delay>PT10M</Delay>
    </LogonTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$(xml_escape "$user")</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <ExecutionTimeLimit>PT1H30M</ExecutionTimeLimit>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>$(xml_escape "-NoProfile -WindowStyle Hidden -Command \"& '$bash_exe' '$script' run\"")</Arguments>
    </Exec>
  </Actions>
</Task>
EOF
  powershell.exe -NoProfile -Command \
    "Register-ScheduledTask -TaskName '$TASK_NAME' -Xml (Get-Content -Raw -Encoding UTF8 '$(cygpath -w "$xml")') -Force | Out-Null" \
    || { rm -f "$xml"; die "注册计划任务失败"; }
  rm -f "$xml"
  printf '已注册计划任务 "%s"：每天 %02d:%02d 运行，登录后 10 分钟也会运行一次；错过时间会在开机后补跑。\n' "$TASK_NAME" "$HOUR" "$MINUTE"
  echo "立即试跑：bash rewards.sh run"
}
win_uninstall() {
  powershell.exe -NoProfile -Command "Unregister-ScheduledTask -TaskName '$TASK_NAME' -Confirm:\$false -ErrorAction SilentlyContinue"
  echo "已删除计划任务 \"$TASK_NAME\""
}
win_status() {
  powershell.exe -NoProfile -Command \
    "[Console]::OutputEncoding = [Text.Encoding]::UTF8; \$t = Get-ScheduledTask -TaskName '$TASK_NAME' -ErrorAction SilentlyContinue; if (-not \$t) { '未注册定时任务' } else { \$i = \$t | Get-ScheduledTaskInfo; '定时任务: ' + \$t.State + '  上次运行: ' + \$i.LastRunTime + '  结果: ' + \$i.LastTaskResult + '  下次运行: ' + \$i.NextRunTime }"
}

# ---------------- macOS ----------------
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
mac_install() {
  local ego domain="gui/$(id -u)"
  validate_retry
  non_negative "${PHONE_MINUTES:-0}" || die "PHONE_MINUTES 应为非负整数"
  ego="$(find_ego)"
  [ -n "$ego" ] || die "找不到 ego-browser 命令，请先安装 ego lite 并完成首次引导（通常装在 ~/.local/bin）"
  chmod +x "$ROOT/rewards.sh" 2>/dev/null || true
  mkdir -p "$HOME/Library/LaunchAgents" "$LOG_DIR"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$(xml_escape "$ROOT/rewards.sh")</string>
    <string>run</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>EGO_BROWSER</key><string>$(xml_escape "$ego")</string>
    <key>PATH</key><string>$(xml_escape "$(dirname "$ego")"):/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>LANG</key><string>en_US.UTF-8</string>
    <key>RETRY_TIMES</key><string>${RETRY_TIMES:-3}</string>
    <key>RETRY_WAIT</key><string>${RETRY_WAIT:-300}</string>
    <key>PHONE_MINUTES</key><string>${PHONE_MINUTES:-0}</string>
    <key>ANDROID_HOME</key><string>$(xml_escape "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}")</string>
    <key>PHONE_AVD</key><string>$(xml_escape "${PHONE_AVD:-}")</string>
  </dict>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key><integer>$HOUR</integer>
    <key>Minute</key><integer>$MINUTE</integer>
  </dict>
  <key>StandardOutPath</key><string>$(xml_escape "$LOG_DIR/launchd.out.log")</string>
  <key>StandardErrorPath</key><string>$(xml_escape "$LOG_DIR/launchd.err.log")</string>
</dict>
</plist>
EOF
  plutil -lint "$PLIST" >/dev/null || die "生成的 plist 无效：$PLIST"
  launchctl bootout "$domain/$LABEL" 2>/dev/null || true
  launchctl bootstrap "$domain" "$PLIST" || die "launchctl 注册失败"
  printf '已注册定时任务 %s：每天 %02d:%02d 运行（睡眠错过会在唤醒后补跑）\n' "$LABEL" "$HOUR" "$MINUTE"
  echo "立即试跑：bash rewards.sh run"
}
mac_uninstall() {
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "已删除定时任务 $LABEL"
}
mac_status() {
  if [ -f "$PLIST" ] && launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
    echo "定时任务: 已注册 ($PLIST)"
    launchctl print "gui/$(id -u)/$LABEL" 2>/dev/null | awk '/^\t(state|last exit code) =/ {sub(/^\t/, "  "); print}'
  else
    echo "未注册定时任务"
  fi
}

# ---------------- status：最近一次自检 ----------------
last_check() {
  local last
  last="$(ls -t "$LOG_DIR"/2*.log 2>/dev/null | head -1)"
  [ -n "$last" ] || { echo "还没有运行日志"; return; }
  echo "最近一次日志：$last"
  if grep -q '===== 自检 =====' "$last"; then
    sed -n '/===== 自检 =====/,$p' "$last"
  elif grep -q '手机阅读' "$last"; then
    cat "$last"
  else
    echo "未完成自检，最近的运行信息："
    grep -vE '^[[:space:]]+at |^\[ego-browser:notice\]' "$last" | tail -5
  fi
}

cmd="${1:-help}"
case "$cmd" in
  check) cmd_check ;;
  run) cmd_run ;;
  emulator) cmd_emulator "${@:2}" ;;
  phone) cmd_phone "${@:2}" ;;
  checkin) cmd_checkin ;;
  install)
    parse_time "${2:-09:00}"
    case "$OS" in win) win_install ;; mac) mac_install ;; *) die "定时任务目前只支持 Windows 和 macOS；Linux 可用 cron 定时执行：bash $ROOT/rewards.sh run" ;; esac ;;
  uninstall)
    case "$OS" in win) win_uninstall ;; mac) mac_uninstall ;; *) die "当前系统不支持" ;; esac ;;
  status)
    case "$OS" in win) win_status ;; mac) mac_status ;; *) echo "当前系统没有内置定时任务" ;; esac
    last_check ;;
  *)
    sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' ;;
esac
