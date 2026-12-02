param([int]$X, [int]$Y, [string]$Out = "")
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class C { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, int d, UIntPtr e);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }
"@
[C]::SetProcessDPIAware() | Out-Null
[C]::SetCursorPos($X, $Y) | Out-Null; Start-Sleep -Milliseconds 200
[C]::mouse_event(0x02, 0, 0, 0, [UIntPtr]::Zero); [C]::mouse_event(0x04, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep 3
if ($Out) { & "$PSScriptRoot\screenshot.ps1" -Out $Out }
