# 注册 Windows 计划任务：每天定时运行 run.ps1（只在你登录时运行，因为需要 ego-browser 窗口）
# 用法：powershell -ExecutionPolicy Bypass -File .\ego-script\install-schedule.ps1 [-At 09:00]
# 卸载：powershell -ExecutionPolicy Bypass -File .\ego-script\install-schedule.ps1 -Uninstall
param(
  [string]$At = "09:00",
  [switch]$Uninstall
)
$name = "MS Rewards Autopilot"

if ($Uninstall) {
  Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
  Write-Host "已删除计划任务 '$name'"
  return
}

if (-not (Get-Command ego-browser -ErrorAction SilentlyContinue)) {
  Write-Warning "找不到 ego-browser 命令，请先安装 ego lite"
  return
}

$run = Join-Path $PSScriptRoot "run.ps1"
$action = New-ScheduledTaskAction -Execute "powershell.exe" `
  -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$run`"" `
  -WorkingDirectory $PSScriptRoot
# 每天定时；另外登录后 10 分钟也触发一次（脚本当天重复运行没有坏处，已完成的任务会被跳过）
$daily = New-ScheduledTaskTrigger -Daily -At $At
$logon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$logon.Delay = "PT10M"
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
  -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $name -Action $action -Trigger $daily, $logon -Settings $settings -Principal $principal `
  -Description "每天自动完成 Microsoft Rewards 网页任务（ego-browser）。仓库：github.com/yile2020/ms-rewards-autopilot" -Force | Out-Null
Write-Host "已注册计划任务 '$name'：每天 $At 运行，登录后 10 分钟也会运行一次；错过时间会在开机后补跑。"
Write-Host "立即试运行：Start-ScheduledTask -TaskName '$name'"
