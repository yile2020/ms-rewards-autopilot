# 在安卓模拟器的必应应用里逐篇浏览首页文章。Ctrl+C 随时停止。
# 用法:  .\android-emulator\bing-read.ps1              读 30 分钟
#        .\android-emulator\bing-read.ps1 -Minutes 10
#        .\android-emulator\bing-read.ps1 -Avd Pixel_8_API_35    指定要启动的虚拟设备
#        .\android-emulator\bing-read.ps1 -DryRun      只列出当前屏幕识别到的文章，不点击
param(
    [int]$Minutes = 30,
    [switch]$DryRun,
    [string]$Avd,         # 虚拟设备名，默认取第一个
    [switch]$CloseEmulator # 结束后关闭模拟器（仅当它是本脚本启动的）
)

$adb = if ($env:ANDROID_HOME) { Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe' } else { 'D:\AndroidSDK\platform-tools\adb.exe' }
$xmlPath = Join-Path $env:TEMP 'bing-read-ui.xml'
$package = 'com.microsoft.bing'

function Get-Screen {
    Remove-Item $xmlPath -ErrorAction SilentlyContinue
    & $adb shell rm -f /sdcard/ui.xml | Out-Null
    & $adb shell uiautomator dump /sdcard/ui.xml 2>&1 | Out-Null
    & $adb pull /sdcard/ui.xml $xmlPath 2>&1 | Out-Null
    if (-not (Test-Path $xmlPath)) { return @() }
    $xml = [xml](Get-Content $xmlPath -Raw -Encoding utf8)
    return @($xml.SelectNodes('//node'))
}

# 坐标以 1080x2400 为基准，按实际屏幕换算
$screenW = 1080; $screenH = 2400
function Get-ScaledX([int]$v) { [int]($v * $screenW / 1080) }
function Get-ScaledY([int]$v) { [int]($v * $screenH / 2400) }
function Set-ScreenSize {
    # 有 Override size 时它在最后一行，以它为准
    $m = & $adb shell wm size | Select-String '(\d+)x(\d+)' | Select-Object -Last 1
    if ($m) {
        $script:screenW = [int]$m.Matches[0].Groups[1].Value
        $script:screenH = [int]$m.Matches[0].Groups[2].Value
    }
}

# 底部"主页"按钮的中心；找不到时返回 $null
function Get-HomeButton($nodes) {
    foreach ($n in $nodes) {
        if ($n.'content-desc' -notmatch '^(主页|首页|主頁|首頁|Home)$') { continue }
        if ($n.bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { continue }
        $x = ([int]$Matches[1] + [int]$Matches[3]) / 2; $y = ([int]$Matches[2] + [int]$Matches[4]) / 2
        if ($y -gt $screenH * 0.8) { return [pscustomobject]@{ X = [int]$x; Y = [int]$y } }
    }
}

# 文章卡片的描述形如 "标题. 来源, · 6 小时"；带"广告"的跳过
function Get-Articles($nodes) {
    foreach ($n in $nodes) {
        $desc = $n.'content-desc'
        if ($desc -notmatch ', · \d+' -or $desc -match '广告|廣告|\bAd\b|Sponsored') { continue }
        if ($n.bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { continue }
        $top = [int]$Matches[2]; $bottom = [int]$Matches[4]
        $y = $bottom - (Get-ScaledY 90)   # 点卡片下部的标题，避开右上角"更多"
        if ($y -gt (Get-ScaledY 300) -and $y -lt (Get-ScaledY 2100) -and ($bottom - $top) -gt (Get-ScaledY 200)) {
            [pscustomobject]@{ Title = $desc; Key = ($desc -replace ', · .*$', ''); X = (Get-ScaledX 400); Y = $y }
        }
    }
}

function Move-Up {
    $x = Get-ScaledX 540
    & $adb shell input swipe $x (Get-ScaledY 1350) $x (Get-ScaledY 500) 300
    Start-Sleep 2
}

function Open-BingHome {
    & $adb shell monkey -p $package -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
    Start-Sleep 5
    $btn = Get-HomeButton (Get-Screen)
    if (-not $btn) { $btn = [pscustomobject]@{ X = (Get-ScaledX 233); Y = (Get-ScaledY 2262) } }
    & $adb shell input tap $btn.X $btn.Y
    Start-Sleep 3
}

function Test-BingFront {
    [bool](& $adb shell dumpsys activity activities | Select-String 'topResumedActivity' | Select-String $package)
}

# 没有设备就启动模拟器，并等它开机完成
function Start-EmulatorIfNeeded {
    # 只认模拟器，不操作通过 USB 连接的真机
    $line = (& $adb devices) -match '^emulator-\d+\t' | Select-Object -First 1
    if (-not $line) {
        $emulator = Join-Path (Split-Path (Split-Path $adb)) 'emulator\emulator.exe'
        $name = if ($Avd) { $Avd } else { & $emulator -list-avds | Where-Object { $_ -and $_ -notmatch '^(INFO|WARNING)' } | Select-Object -First 1 }
        if (-not $name) { throw '没有找到任何虚拟设备，请先在 Android Studio 里创建一个。' }
        Write-Host "正在启动模拟器 $name ..."
        Start-Process $emulator -ArgumentList '-avd', $name -WindowStyle Minimized
        $script:startedEmulator = $true
    }

    $deadline = (Get-Date).AddMinutes(4)
    while (-not $line) {
        if ((Get-Date) -gt $deadline) { throw '模拟器 4 分钟内没有连上 adb。' }
        Start-Sleep 3
        $line = (& $adb devices) -match '^emulator-\d+\t' | Select-Object -First 1
    }
    $env:ANDROID_SERIAL = ($line -split "`t")[0]   # 之后所有 adb 命令都只发给它
    if ("$(& $adb shell getprop sys.boot_completed 2>$null)".Trim() -eq '1') { return }
    while ("$(& $adb shell getprop sys.boot_completed 2>$null)".Trim() -ne '1') {
        if ((Get-Date) -gt $deadline) { throw '模拟器 4 分钟内没有开机完成。' }
        Start-Sleep 5
    }
    Start-Sleep 10   # 开机后桌面还要几秒才稳定
}

$startedEmulator = $false
Start-EmulatorIfNeeded
Set-ScreenSize

if ($DryRun) {
    Get-Articles (Get-Screen) | Format-Table Y, Title -Wrap
    return
}

& $adb shell input keyevent 224      # 点亮屏幕
& $adb shell wm dismiss-keyguard
Open-BingHome

$seen = [System.Collections.Generic.HashSet[string]]::new()
$end = (Get-Date).AddMinutes($Minutes)
$misses = 0
$reopens = 0

while ((Get-Date) -lt $end) {
    if (-not (Test-BingFront)) {
        if (++$reopens -gt 3) { Write-Warning '必应多次退到后台，停止。'; break }
        Write-Host '必应不在前台，重新打开。'
        Open-BingHome
        continue
    }

    $next = Get-Articles (Get-Screen) | Where-Object { -not $seen.Contains($_.Key) } | Select-Object -First 1
    if (-not $next) {
        if (++$misses -ge 15) { Write-Warning '连续多屏找不到新文章，停止（页面布局可能变了）。'; break }
        Move-Up
        continue
    }
    $misses = 0
    [void]$seen.Add($next.Key)
    Write-Host ('[{0:HH:mm:ss}] {1}. {2}' -f (Get-Date), $seen.Count, $next.Title)

    & $adb shell input tap $next.X $next.Y
    Start-Sleep 5
    foreach ($i in 1..6) { Move-Up; Start-Sleep 5 }   # 每篇约 45 秒
    & $adb shell input keyevent 4                     # 返回列表
    Start-Sleep 3
}

Write-Host "结束，共打开 $($seen.Count) 篇。"
if ($CloseEmulator -and $startedEmulator) { & $adb emu kill | Out-Null }
if ($seen.Count -eq 0) { throw '一篇文章都没打开。' }
