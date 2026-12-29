#!/bin/bash
# Finder 双击或从终端执行，只启动安卓模拟器。
exec /bin/bash "$(dirname "$0")/rewards.sh" emulator "$@"
