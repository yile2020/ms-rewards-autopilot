# 运行 Microsoft Rewards 每日任务脚本（需要 ego-browser 已安装并已登录微软账号）
$log = Join-Path $PSScriptRoot ("logs\" + (Get-Date -Format "yyyyMMdd-HHmm") + ".log")
New-Item -ItemType Directory -Force (Join-Path $PSScriptRoot "logs") | Out-Null
ego-browser nodejs -e "await import('file:///D:/CODE/ms-rewards-autopilot/ego-script/rewards-auto.mjs')" *>&1 | Tee-Object -FilePath $log
