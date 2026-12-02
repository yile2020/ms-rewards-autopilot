#!/usr/bin/env bash
# macOS：注册 launchd 定时任务，每天定时运行 run.sh（只在你登录时运行，因为需要 ego 浏览器窗口）
# 用法：./ego-script/install-schedule-mac.sh [HH:MM]      默认 09:00
# 卸载：./ego-script/install-schedule-mac.sh --uninstall
# 立即试跑：launchctl kickstart "gui/$(id -u)/com.ms-rewards-autopilot"
set -eu

LABEL="com.ms-rewards-autopilot"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"

if [ "${1:-}" = "--uninstall" ]; then
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "已删除定时任务 $LABEL"
  exit 0
fi

AT="${1:-09:00}"
HOUR=$((10#${AT%%:*}))
MINUTE=$((10#${AT##*:}))

DIR="$(cd "$(dirname "$0")" && pwd)"
RUN="$DIR/run.sh"
chmod +x "$RUN"

# launchd 的 PATH 很短：安装时就把 ego-browser 的完整路径写进任务
EGO="$(command -v ego-browser 2>/dev/null || true)"
[ -z "$EGO" ] && [ -x "$HOME/.local/bin/ego-browser" ] && EGO="$HOME/.local/bin/ego-browser"
if [ -z "$EGO" ]; then
  echo "找不到 ego-browser 命令，请先安装 ego lite 并完成首次引导（通常装在 ~/.local/bin）" >&2
  exit 1
fi

xml_escape() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

mkdir -p "$HOME/Library/LaunchAgents" "$DIR/logs"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$(xml_escape "$RUN")</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>EGO_BROWSER</key><string>$(xml_escape "$EGO")</string>
    <key>PATH</key><string>$(xml_escape "$(dirname "$EGO")"):/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>LANG</key><string>en_US.UTF-8</string>
  </dict>
  <!-- 每天定时；电脑睡眠错过时间的话，唤醒后 launchd 会补跑一次 -->
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key><integer>$HOUR</integer>
    <key>Minute</key><integer>$MINUTE</integer>
  </dict>
  <key>StandardOutPath</key><string>$(xml_escape "$DIR/logs/launchd.out.log")</string>
  <key>StandardErrorPath</key><string>$(xml_escape "$DIR/logs/launchd.err.log")</string>
</dict>
</plist>
EOF

plutil -lint "$PLIST" >/dev/null
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
printf '已注册定时任务 %s：每天 %02d:%02d 运行（睡眠错过会在唤醒后补跑）\n' "$LABEL" "$HOUR" "$MINUTE"
echo "立即试跑：launchctl kickstart \"$DOMAIN/$LABEL\""
echo "日志目录：$DIR/logs"
