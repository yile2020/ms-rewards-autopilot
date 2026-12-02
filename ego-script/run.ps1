# 运行 Microsoft Rewards 每日任务脚本（需要 ego-browser 已安装并已登录微软账号）
# 日志写到 logs\（UTF-8），保留 30 天
[Console]::OutputEncoding = [Text.Encoding]::UTF8   # ego 输出 UTF-8，避免中文乱码
$logDir = Join-Path $PSScriptRoot "logs"
New-Item -ItemType Directory -Force $logDir | Out-Null
Get-ChildItem $logDir -Filter *.log | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } | Remove-Item -ErrorAction SilentlyContinue
$log = Join-Path $logDir ((Get-Date -Format "yyyyMMdd-HHmm") + ".log")

$script = (Join-Path $PSScriptRoot "rewards-auto.mjs") -replace '\\', '/'
$entry = "await import('file:///$script')"
# 2>&1 后转成纯文本，避免 PowerShell 5.1 把 stderr 行包装成 NativeCommandError
& ego-browser nodejs -e $entry 2>&1 | ForEach-Object {
  $line = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { "$_" }
  if ($line -eq "System.Management.Automation.RemoteException" -or -not $line.Trim()) { return }
  Add-Content -Path $log -Value $line -Encoding UTF8
  $line
}