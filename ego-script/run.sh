#!/usr/bin/env bash
# macOS / Linux：运行 Microsoft Rewards 每日任务脚本（需要 ego-browser 已安装并已登录 Rewards）
# 用法：./ego-script/run.sh
# 日志写到 ego-script/logs/，保留 30 天
set -u

DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_DIR="$DIR/logs"
mkdir -p "$LOG_DIR"
find "$LOG_DIR" -name '*.log' -mtime +30 -delete 2>/dev/null || true
LOG="$LOG_DIR/$(date +%Y%m%d-%H%M).log"

# 定时任务（launchd）里的 PATH 很短，找不到时依次尝试常见安装位置
EGO="${EGO_BROWSER:-$(command -v ego-browser 2>/dev/null || true)}"
if [ -z "$EGO" ]; then
  for p in "$HOME/.local/bin/ego-browser" /usr/local/bin/ego-browser /opt/homebrew/bin/ego-browser; do
    if [ -x "$p" ]; then EGO="$p"; break; fi
  done
fi
if [ -z "$EGO" ]; then
  echo "$(date +%H:%M:%S) 找不到 ego-browser 命令，请先安装 ego lite 并完成首次引导" | tee -a "$LOG"
  exit 1
fi

# 文件 URL 里的空格要转义
SCRIPT_URL="file://$(printf '%s' "$DIR/rewards-auto.mjs" | sed 's/ /%20/g')"
"$EGO" nodejs -e "await import('$SCRIPT_URL')" 2>&1 | tee -a "$LOG"
exit "${PIPESTATUS[0]}"
