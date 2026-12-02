# 在本地 Edge 里"浏览"指定时长，用于 Microsoft Rewards 的 Edge 瀏覽連續達標（每天 30 分钟）
# 前提：Edge 已登录领 Rewards 的同一个微软账号，并且已在 Rewards 页面点过"啟動連續達標"。
# 用法：powershell -ExecutionPolicy Bypass -File D:\CODE\ms-rewards-autopilot\edge-browse\edge-browse.ps1 [-Minutes 35]
# 运行期间会把 Edge 切到前台并定时滚动，尽量不要同时操作电脑。
param(
  [int]$Minutes = 35,          # 多留 5 分钟余量
  [int]$ScrollEverySec = 60,   # 每隔多久滚动一次
  [int]$SwitchEveryMin = 5     # 每隔多久换一个网站
)

$edge = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
$urls = @(
  'https://www.bing.com/news',
  'https://www.msn.com/zh-tw',
  'https://learn.microsoft.com/zh-tw/',
  'https://www.bing.com/search?q=%E4%BB%8A%E6%97%A5%E5%A4%A9%E6%B0%A3',
  'https://zh.wikipedia.org/wiki/Special:Random',
  'https://www.bing.com/search?q=%E7%A7%91%E6%8A%80%E6%96%B0%E8%81%9E',
  'https://news.microsoft.com/source/',
  'https://zh.wikipedia.org/wiki/Special:Random'
)

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class U32 {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, int d, UIntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
}
"@

function Get-EdgeWindow {
  Get-Process msedge -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
}
function Focus-Edge {
  $p = Get-EdgeWindow
  if (-not $p) { return $false }
  [U32]::ShowWindow($p.MainWindowHandle, 9) | Out-Null   # SW_RESTORE
  [U32]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
  $r = New-Object U32+RECT
  [U32]::GetWindowRect($p.MainWindowHandle, [ref]$r) | Out-Null
  [U32]::SetCursorPos([int](($r.L + $r.R) / 2), [int](($r.T + $r.B) / 2 + 100)) | Out-Null
  return $true
}
function Scroll-Edge([int]$delta) {
  if (Focus-Edge) { [U32]::mouse_event(0x0800, 0, 0, $delta, [UIntPtr]::Zero) }  # MOUSEEVENTF_WHEEL
}

$end = (Get-Date).AddMinutes($Minutes)
$i = 0
Write-Host "Edge 浏览开始，预计结束时间 $($end.ToString('HH:mm:ss'))"
while ((Get-Date) -lt $end) {
  $url = $urls[$i % $urls.Count]; $i++
  Write-Host "$(Get-Date -Format HH:mm:ss) 打开 $url"
  Start-Process $edge -ArgumentList $url
  Start-Sleep 5
  $switchAt = (Get-Date).AddMinutes($SwitchEveryMin)
  $dir = -1
  while ((Get-Date) -lt $switchAt -and (Get-Date) -lt $end) {
    Start-Sleep $ScrollEverySec
    Scroll-Edge (240 * $dir)   # 向下/向上交替滚动两格
    $dir = -$dir
  }
}
Write-Host "$(Get-Date -Format HH:mm:ss) 完成，共浏览 $Minutes 分钟"
